import Foundation
import Supabase

/// Reads/writes the minimal real `groups`/`group_members` tables added
/// for game invites. Deliberately small — v1 has no invite/accept flow
/// for groups themselves (only the creator can add members); see the
/// TODO on the `group_members: creator inserts` RLS policy in the games
/// migration. Distinct from the Crew tab's `CrewGroup`, which is still
/// static mock data.
struct GroupService {

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    /// Groups the current user created or belongs to. No explicit
    /// creator/member filter here — RLS ("groups: select own or member")
    /// already restricts rows to exactly that set.
    func fetchMyGroups() async throws -> [PlayerGroup] {
        try await supabase
            .from("groups")
            .select()
            .order("created_at", ascending: false)
            .execute()
            .value
    }

    /// Member profiles for a group (does not include the creator unless
    /// they were also inserted as a member — see `createGroup`).
    func fetchMembers(groupID: UUID) async throws -> [Profile] {
        struct MemberRow: Decodable { let userID: UUID
            enum CodingKeys: String, CodingKey { case userID = "user_id" }
        }
        let rows: [MemberRow] = try await supabase
            .from("group_members")
            .select("user_id")
            .eq("group_id", value: groupID)
            .execute()
            .value
        let ids = rows.map(\.userID)
        guard !ids.isEmpty else { return [] }
        return try await supabase
            .from("profiles")
            .select()
            .in("id", values: ids)
            .execute()
            .value
    }

    /// Creates a group and adds the creator plus `memberUserIDs` as
    /// members in one go.
    @discardableResult
    func createGroup(name: String, memberUserIDs: [UUID]) async throws -> PlayerGroup {
        let userID = try await requireUserID()

        struct NewGroup: Encodable {
            let name: String
            let creator_id: UUID
        }
        let group: PlayerGroup = try await supabase
            .from("groups")
            .insert(NewGroup(name: name, creator_id: userID))
            .select()
            .single()
            .execute()
            .value

        struct NewMember: Encodable {
            let group_id: UUID
            let user_id: UUID
        }
        let allMemberIDs = Set(memberUserIDs + [userID])
        let payloads = allMemberIDs.map { NewMember(group_id: group.id, user_id: $0) }
        try await supabase.from("group_members").insert(payloads).execute()

        return group
    }
}
