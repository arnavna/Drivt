import Foundation
import Supabase
import PostgREST

enum GroupServiceError: LocalizedError {
    case groupLimitReached

    var errorDescription: String? {
        "You can only be in up to \(GroupService.maxGroupsPerUser) groups at a time. Leave or delete a group before creating or joining another."
    }
}

final class GroupService {
    /// Total groups a user can belong to at once, owned + joined combined
    /// — enforced in `createGroup` and `acceptGroupInvite`, the only two
    /// places a `group_members` row for the current user gets inserted.
    static let maxGroupsPerUser = 3

    private let notificationService = NotificationService()

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    /// Every `group_members` row is a group the user counts against the
    /// cap — the owner's own row (inserted by `createGroup`) and a joined
    /// member's row (inserted by `acceptGroupInvite`) look identical here,
    /// which is exactly "owned + joined together" per the cap's definition.
    private func requireUnderGroupLimit() async throws {
        let userID = try await requireUserID()
        struct MemberRow: Decodable { let id: UUID }
        let rows: [MemberRow] = try await supabase
            .from("group_members")
            .select("id")
            .eq("user_id", value: userID)
            .execute()
            .value
        guard rows.count < Self.maxGroupsPerUser else {
            throw GroupServiceError.groupLimitReached
        }
    }

    // MARK: - Create

    func createGroup(name: String) async throws -> Group {
        try await requireUnderGroupLimit()
        let userID = try await requireUserID()

        struct NewGroup: Encodable { let name: String; let owner_id: UUID }
        let group: Group = try await supabase
            .from("groups")
            .insert(NewGroup(name: name, owner_id: userID))
            .select()
            .single()
            .execute()
            .value

        struct NewMember: Encodable { let group_id: UUID; let user_id: UUID; let role: String }
        try await supabase
            .from("group_members")
            .insert(NewMember(group_id: group.id, user_id: userID, role: GroupMemberRole.owner.rawValue))
            .execute()

        return group
    }

    // MARK: - Delete

    /// Only the owner's RLS policy (`group_owner_delete`) allows this to
    /// succeed — `group_members`/`group_invites` cascade-delete off
    /// `groups(id)`, so no follow-up cleanup is needed here.
    func deleteGroup(groupID: UUID) async throws {
        try await supabase
            .from("groups")
            .delete()
            .eq("id", value: groupID)
            .execute()
    }

    // MARK: - Fetch user's groups

    func fetchMyGroups() async throws -> [(group: Group, memberCount: Int, role: GroupMemberRole)] {
        let userID = try await requireUserID()

        struct MemberRow: Decodable {
            let groupID: UUID
            let role: GroupMemberRole
            let group: Group
            enum CodingKeys: String, CodingKey {
                case role, group
                case groupID = "group_id"
            }
        }

        let rows: [MemberRow] = try await supabase
            .from("group_members")
            .select("group_id, role, group:groups(id, name, owner_id, created_at)")
            .eq("user_id", value: userID)
            .execute()
            .value

        guard !rows.isEmpty else { return [] }

        let groupIDs = rows.map { $0.group.id.uuidString.lowercased() }

        struct CountRow: Decodable {
            let groupID: UUID
            enum CodingKeys: String, CodingKey { case groupID = "group_id" }
        }

        let allMembers: [CountRow] = try await supabase
            .from("group_members")
            .select("group_id")
            .in("group_id", values: groupIDs)
            .execute()
            .value

        var countByID: [UUID: Int] = [:]
        for m in allMembers { countByID[m.groupID, default: 0] += 1 }

        return rows.map { (group: $0.group, memberCount: countByID[$0.group.id] ?? 1, role: $0.role) }
    }

    // MARK: - Members

    func fetchGroupMembers(groupID: UUID) async throws -> [GroupMember] {
        try await supabase
            .from("group_members")
            .select("id, group_id, user_id, role, joined_at, profile:profiles(display_name, username, avatar_url)")
            .eq("group_id", value: groupID)
            .order("joined_at", ascending: true)
            .execute()
            .value
    }

    // MARK: - Invites (outgoing)

    func inviteFriend(groupID: UUID, userID: UUID) async throws {
        let myID = try await requireUserID()
        struct NewInvite: Encodable { let group_id: UUID; let inviter_id: UUID; let invitee_id: UUID }
        try await supabase
            .from("group_invites")
            .insert(NewInvite(group_id: groupID, inviter_id: myID, invitee_id: userID))
            .execute()

        try? await notificationService.notifyGroupInvite(to: userID, groupID: groupID)
    }

    // MARK: - Invites (incoming)

    func fetchIncomingGroupInvites() async throws -> [GroupInvite] {
        let userID = try await requireUserID()
        return try await supabase
            .from("group_invites")
            .select("""
                id, group_id, inviter_id, invitee_id, status, created_at,
                group:groups(name),
                inviter:profiles!inviter_id(display_name, username)
            """)
            .eq("invitee_id", value: userID)
            .eq("status", value: GroupInviteStatus.pending.rawValue)
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    func acceptGroupInvite(_ invite: GroupInvite) async throws {
        // Checked before the invite is marked accepted, not after — a
        // failure post-accept would leave the invite stuck "accepted" with
        // no matching group_members row, a broken state neither Accept nor
        // Decline could recover from cleanly.
        try await requireUnderGroupLimit()
        let userID = try await requireUserID()

        struct StatusUpdate: Encodable { let status: String }
        try await supabase
            .from("group_invites")
            .update(StatusUpdate(status: GroupInviteStatus.accepted.rawValue))
            .eq("id", value: invite.id)
            .execute()

        struct NewMember: Encodable { let group_id: UUID; let user_id: UUID; let role: String }
        try await supabase
            .from("group_members")
            .insert(NewMember(group_id: invite.groupID, user_id: userID, role: GroupMemberRole.member.rawValue))
            .execute()

        try? await notificationService.notifyGroupRequestAccepted(to: invite.inviterID, groupID: invite.groupID)
    }

    func declineGroupInvite(_ invite: GroupInvite) async throws {
        struct StatusUpdate: Encodable { let status: String }
        try await supabase
            .from("group_invites")
            .update(StatusUpdate(status: GroupInviteStatus.declined.rawValue))
            .eq("id", value: invite.id)
            .execute()
    }

    // MARK: - Group activity (all member activities)

    func fetchGroupActivities(groupID: UUID) async throws -> [ActivityFeedEntry] {
        let members = try await fetchGroupMembers(groupID: groupID)
        guard !members.isEmpty else { return [] }
        let memberIDs = members.map { $0.userID.uuidString.lowercased() }

        // Must match ActivityService.fetchHomeFeed's select shape exactly —
        // ActivityFeedEntry.CarSummary has non-optional `id`/`carType`
        // fields and ActorSummary has non-optional `activityLocationEnabled`,
        // and this query used to omit several of them (plus the whole
        // `modification` join), so decoding any car_added/
        // modification_added activity here threw and surfaced as "The
        // data couldn't be read because it is missing."
        return try await supabase
            .from("activities")
            .select("""
                id, actor_id, type, created_at,
                actor:profiles(display_name, username, avatar_url, settings:user_settings(activity_location_enabled)),
                car:cars(id, make, model, year, color, nickname, image_url, car_type),
                spot:car_spots(make, model, location_label),
                drive:drives(distance_miles),
                modification:car_modifications(type, car:cars(id, make, model, year, color, nickname, image_url, car_type))
            """)
            .in("actor_id", values: memberIDs)
            .order("created_at", ascending: false)
            .limit(30)
            .execute()
            .value
    }

    // MARK: - Group challenges

    func fetchGroupChallenges(groupID: UUID) async throws -> [Challenge] {
        try await supabase
            .from("challenges")
            .select()
            .eq("group_id", value: groupID)
            .order("starts_at", ascending: false)
            .execute()
            .value
    }

    // MARK: - Friends

    func fetchMyFriends() async throws -> [Profile] {
        let userID = try await requireUserID()

        async let sentRows: [Friendship] = supabase
            .from("friendships")
            .select()
            .eq("requester_id", value: userID)
            .eq("status", value: FriendshipStatus.accepted.rawValue)
            .execute()
            .value

        async let receivedRows: [Friendship] = supabase
            .from("friendships")
            .select()
            .eq("addressee_id", value: userID)
            .eq("status", value: FriendshipStatus.accepted.rawValue)
            .execute()
            .value

        let (sent, received) = try await (sentRows, receivedRows)
        let friendIDs = sent.map(\.addresseeID) + received.map(\.requesterID)
        guard !friendIDs.isEmpty else { return [] }

        return try await supabase
            .from("profiles")
            .select()
            .in("id", values: friendIDs.map { $0.uuidString.lowercased() })
            .execute()
            .value
    }

    func fetchFriendsNotInGroup(groupID: UUID) async throws -> [Profile] {
        async let friendsTask = fetchMyFriends()
        async let membersTask = fetchGroupMembers(groupID: groupID)
        let (friends, members) = try await (friendsTask, membersTask)
        let memberIDs = Set(members.map(\.userID))

        struct InviteRow: Decodable {
            let inviteeID: UUID
            enum CodingKeys: String, CodingKey { case inviteeID = "invitee_id" }
        }
        let pendingInvites: [InviteRow] = (try? await supabase
            .from("group_invites")
            .select("invitee_id")
            .eq("group_id", value: groupID)
            .eq("status", value: GroupInviteStatus.pending.rawValue)
            .execute()
            .value) ?? []
        let invitedIDs = Set(pendingInvites.map(\.inviteeID))

        return friends.filter { !memberIDs.contains($0.id) && !invitedIDs.contains($0.id) }
    }
}
