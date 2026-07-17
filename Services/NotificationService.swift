import Foundation
import Supabase
import Combine

/// Writes rows into the per-user `notifications` inbox — distinct from
/// `ActivityService`, which writes the public `activities` feed content
/// (car_spotted/game_won posts that Home/Crew Map render). A single
/// `activities` post can fan out into many `notifications` rows (e.g. one
/// friend's spot notifies every other accepted friend), which is why
/// `dispatch` takes a recipient list rather than a single user.
///
/// All 11 notification types funnel through `dispatch`, which builds one
/// bulk INSERT per call rather than looping single-row inserts — see the
/// fan-out methods below for how each type's `metadata` payload is shaped.
struct NotificationService {

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    // MARK: - Feed (Home notification center)

    /// This user's notifications, newest first, with the actor's profile
    /// joined inline. Unlike `activities` (where `actor_id` is the only FK
    /// to `profiles`, so `ActivityFeedEntry`'s plain `actor:profiles(...)`
    /// is unambiguous), `notifications` also FKs `user_id` → `profiles` —
    /// PostgREST can't infer which relationship `actor:profiles(...)` means
    /// and errors on the ambiguity, so the join must be pinned to the
    /// `actor_id` constraint with the `!actor_id` hint.
    /// Rows per page (newest first) — the notification center is a
    /// recent-activity view, not an archive, so it loads 10 at a time via
    /// `.range` rather than fetching a user's entire lifetime notification
    /// history up front. `NotificationCenterViewModel` drives `page` and
    /// stops paging once a page comes back short.
    static let pageSize = 10

    func fetchNotifications(page: Int) async throws -> [NotificationFeedEntry] {
        let userID = try await requireUserID()
        // Inclusive PostgREST range. Page 0 → rows 0...9 (exactly 10 rows),
        // page 1 → 10...19, and so on — `.range` sends offset + limit so each
        // page pulls at most `pageSize` rows, never the whole table.
        let from = page * Self.pageSize
        let to = from + Self.pageSize - 1
        return try await supabase
            .from("notifications")
            .select("""
                id, actor_id, type, metadata, is_read, created_at,
                actor:profiles!actor_id(display_name, username, avatar_url)
                """)
            .eq("user_id", value: userID)
            .order("created_at", ascending: false)
            .range(from: from, to: to)
            .execute()
            .value
    }

    /// Head-only count query for the Home bell badge — avoids pulling every
    /// row (and their joined actor profiles) just to display a number, same
    /// `head: true, count: .exact` pattern as `UserService.isUsernameAvailable`.
    func fetchUnreadCount() async throws -> Int {
        let userID = try await requireUserID()
        let response = try await supabase
            .from("notifications")
            .select("id", head: true, count: .exact)
            .eq("user_id", value: userID)
            .eq("is_read", value: false)
            .execute()
        return response.count ?? 0
    }

    /// Single bulk UPDATE for "mark all as read" rather than one write per
    /// row — `is_read = false` is indexed (`notifications_user_unread_idx`),
    /// so this only touches the rows that actually need it.
    func markAllAsRead() async throws {
        struct ReadUpdate: Encodable { let is_read: Bool }
        let userID = try await requireUserID()
        try await supabase
            .from("notifications")
            .update(ReadUpdate(is_read: true))
            .eq("user_id", value: userID)
            .eq("is_read", value: false)
            .execute()
    }

    func markAsRead(id: UUID) async throws {
        struct ReadUpdate: Encodable { let is_read: Bool }
        try await supabase
            .from("notifications")
            .update(ReadUpdate(is_read: true))
            .eq("id", value: id)
            .execute()
    }

    /// Single-row DELETE for swipe-to-delete on one notification.
    func deleteNotification(id: UUID) async throws {
        try await supabase
            .from("notifications")
            .delete()
            .eq("id", value: id)
            .execute()
    }

    /// Day-scoped "Clear" bulk DELETE — one query for every row of this
    /// user's inside `range` (`[start, end)`, e.g. one calendar day),
    /// rather than a delete per row.
    func deleteNotifications(inDateRange range: Range<Date>) async throws {
        let userID = try await requireUserID()
        try await supabase
            .from("notifications")
            .delete()
            .eq("user_id", value: userID)
            .gte("created_at", value: range.lowerBound)
            .lt("created_at", value: range.upperBound)
            .execute()
    }

    // MARK: - Dispatch (shared by every notification type)

    /// Cap on recipients per INSERT — `notifyFriendsOfSpot` fans out to
    /// every accepted friend with no cap on friend count, so a single spot
    /// from a user with thousands of friends could otherwise build one
    /// INSERT large enough to risk a statement timeout. Splitting into
    /// batches keeps every single INSERT small regardless of fan-out size,
    /// at the cost of a few extra round trips for the rare oversized case.
    private static let maxBatchSize = 500

    private func dispatch(
        type: AppNotificationType,
        recipientIDs: [UUID],
        actorID: UUID?,
        metadata: JSONObject = [:]
    ) async throws {
        guard !recipientIDs.isEmpty else { return }
        let filteredIDs = await filterRecipients(recipientIDs, for: type)
        guard !filteredIDs.isEmpty else { return }

        struct NewNotification: Encodable {
            let user_id: UUID
            let actor_id: UUID?
            let type: String
            let metadata: JSONObject
        }

        var start = filteredIDs.startIndex
        while start < filteredIDs.endIndex {
            let end = filteredIDs.index(start, offsetBy: Self.maxBatchSize, limitedBy: filteredIDs.endIndex) ?? filteredIDs.endIndex
            let payloads = filteredIDs[start..<end].map {
                NewNotification(user_id: $0, actor_id: actorID, type: type.rawValue, metadata: metadata)
            }
            try await supabase.from("notifications").insert(payloads).execute()
            start = end
        }
    }

    // MARK: - Spotting / games

    /// "Your friend makes a spot" — bulk-inserted to every accepted friend.
    /// `carName` is denormalized into `metadata` at dispatch time (see
    /// `AppNotification.carName`'s doc comment) — pass the spot's
    /// `"\(make) \(model)"` from the call site, where it's already in scope.
    func notifyFriendsOfSpot(carSpotID: UUID, carName: String) async throws {
        let userID = try await requireUserID()
        let friendIDs = try await acceptedFriendIDs(of: userID)
        try await dispatch(
            type: .carSpotted, recipientIDs: friendIDs, actorID: userID,
            metadata: ["car_spot_id": .string(carSpotID.uuidString), "car_name": .string(carName)]
        )
    }

    /// "Your friend wins a game" — bulk-inserted to every other participant.
    /// `otherParticipantNames` (winner excluded) is denormalized into
    /// `metadata` at dispatch time — see `AppNotification.otherParticipantNames`.
    func notifyParticipantsOfGameWin(gameID: UUID, winnerID: UUID, otherParticipantIDs: [UUID], otherParticipantNames: [String]) async throws {
        try await dispatch(
            type: .gameWon, recipientIDs: otherParticipantIDs, actorID: winnerID,
            metadata: [
                "game_id": .string(gameID.uuidString),
                "other_participant_names": .array(otherParticipantNames.map { .string($0) }),
            ]
        )
    }

    // TODO(notifications): friend_position_change — NOT WIRED YET.
    //
    // Deferred: unlike the other 10 types, this one has no natural call
    // site. Rank isn't stored anywhere — GameService.fetchGameLeaderboard
    // returns `game_leaderboard` sorted by total_points, and
    // ActiveGameView derives rank purely from array position at render
    // time. There is no "previous rank" to diff against, and one player's
    // new spot can silently bump every other participant down a rank
    // without them scoring at all — so this can't be triggered from a
    // single Swift call site the way spot_liked/game_won etc. are.
    //
    // Planned design: a Postgres trigger (or wrapping RPC) on
    // `game_spot_entries` that recomputes `game_leaderboard` rank for the
    // affected game before/after the insert and dispatches this
    // notification server-side for every participant whose rank moved —
    // not just the submitter. Keep `notifyLeaderboardPositionChange` below
    // as the Swift-side shape the trigger's payload should match if it
    // ever needs to call back into the app layer; otherwise the trigger
    // can insert into `notifications` directly and this method goes away.
    //
    /// "Change to your position in leaderboard" — single recipient.
    func notifyLeaderboardPositionChange(userID: UUID, gameID: UUID, newPosition: Int) async throws {
        try await dispatch(
            type: .friendPositionChange, recipientIDs: [userID], actorID: nil,
            metadata: ["game_id": .string(gameID.uuidString), "new_position": .integer(newPosition)]
        )
    }

    // MARK: - Friends

    /// "You got a friend request".
    func notifyFriendRequest(to recipientID: UUID) async throws {
        let userID = try await requireUserID()
        try await dispatch(type: .friendRequest, recipientIDs: [recipientID], actorID: userID)
    }

    /// "Someone accepted your friend request".
    func notifyFriendRequestAccepted(to recipientID: UUID) async throws {
        let userID = try await requireUserID()
        try await dispatch(type: .friendRequestAccepted, recipientIDs: [recipientID], actorID: userID)
    }

    // MARK: - Groups

    /// "Someone invited you to a group".
    func notifyGroupInvite(to recipientID: UUID, groupID: UUID) async throws {
        let userID = try await requireUserID()
        try await dispatch(
            type: .groupInvite, recipientIDs: [recipientID], actorID: userID,
            metadata: ["group_id": .string(groupID.uuidString)]
        )
    }

    /// "Someone accepted your group request".
    func notifyGroupRequestAccepted(to recipientID: UUID, groupID: UUID) async throws {
        let userID = try await requireUserID()
        try await dispatch(
            type: .groupRequestAccepted, recipientIDs: [recipientID], actorID: userID,
            metadata: ["group_id": .string(groupID.uuidString)]
        )
    }

    // MARK: - Games

    /// "Someone invited you to a game".
    func notifyGameInvite(to recipientID: UUID, gameID: UUID) async throws {
        let userID = try await requireUserID()
        try await dispatch(
            type: .gameInvite, recipientIDs: [recipientID], actorID: userID,
            metadata: ["game_id": .string(gameID.uuidString)]
        )
    }

    /// "Someone accepted your game invite".
    func notifyGameInviteAccepted(to recipientID: UUID, gameID: UUID) async throws {
        let userID = try await requireUserID()
        try await dispatch(
            type: .gameInviteAccepted, recipientIDs: [recipientID], actorID: userID,
            metadata: ["game_id": .string(gameID.uuidString)]
        )
    }

    // MARK: - Spot engagement

    /// "Someone likes your spot". No-ops on self-like, and on a repeat like
    /// from the same liker on the same spot within `duplicateSuppressionWindow`
    /// — otherwise a like → unlike → like cycle (or a mis-tap loop) pages the
    /// owner's device once per tap. Keyed on `car_spot_id`, not a per-like id
    /// (`spot_likes` has none stable across the delete/reinsert unlike does),
    /// so the cycle collapses to a single notification per rolling window.
    /// `carName` is denormalized into `metadata` at dispatch time — see
    /// `AppNotification.carName`. Caller resolves it (a `car_spots` lookup by
    /// `carSpotID`, e.g. `SpotLikeService.notifySpotOwner`'s `make, model` select).
    func notifySpotLiked(spotOwnerID: UUID, carSpotID: UUID, likerID: UUID, carName: String) async throws {
        guard spotOwnerID != likerID else { return }
        guard await !recentDuplicateExists(
            type: .spotLiked, recipientID: spotOwnerID, actorID: likerID,
            metadataKey: "car_spot_id", metadataValue: carSpotID.uuidString
        ) else { return }
        try await dispatch(
            type: .spotLiked, recipientIDs: [spotOwnerID], actorID: likerID,
            metadata: ["car_spot_id": .string(carSpotID.uuidString), "car_name": .string(carName)]
        )
    }

    /// "Someone commented on your spot". No-ops on self-comment. Keyed on
    /// `car_spot_id` (the target being flooded), not `comment_id` (unique
    /// per comment, so keying on it would never suppress anything) — a
    /// flood-commenting burst from the same commenter on the same spot
    /// collapses to one notification per rolling window; the triggering
    /// comment's own id is still carried in `metadata` for deep-linking.
    func notifySpotCommented(spotOwnerID: UUID, carSpotID: UUID, commentID: UUID, commenterID: UUID) async throws {
        guard spotOwnerID != commenterID else { return }
        guard await !recentDuplicateExists(
            type: .spotCommented, recipientID: spotOwnerID, actorID: commenterID,
            metadataKey: "car_spot_id", metadataValue: carSpotID.uuidString
        ) else { return }
        try await dispatch(
            type: .spotCommented, recipientIDs: [spotOwnerID], actorID: commenterID,
            metadata: ["car_spot_id": .string(carSpotID.uuidString), "comment_id": .string(commentID.uuidString)]
        )
    }

    // MARK: - Private

    /// One rolling suppression window shared by every notification type
    /// with a spam vector — see `recentDuplicateExists`.
    private static let duplicateSuppressionWindow: TimeInterval = 24 * 3600

    /// True if `recipientID` already has a `type` notification from `actorID`
    /// targeting the same resource (`metadataKey`/`metadataValue`) within
    /// the last 24 hours — used to collapse a rapid-fire like/unlike/like or
    /// flood-comment burst into a single notification instead of one per
    /// action. Fails open (returns false, i.e. "not a duplicate") on a
    /// lookup error, same rationale as `filterRecipients`: a transient read
    /// failure shouldn't silently eat a real notification.
    private func recentDuplicateExists(
        type: AppNotificationType,
        recipientID: UUID,
        actorID: UUID,
        metadataKey: String,
        metadataValue: String
    ) async -> Bool {
        let cutoff = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-Self.duplicateSuppressionWindow))
        struct ExistingRow: Decodable { let id: UUID }
        let rows: [ExistingRow] = (try? await supabase
            .from("notifications")
            .select("id")
            .eq("user_id", value: recipientID)
            .eq("actor_id", value: actorID)
            .eq("type", value: type.rawValue)
            .eq("metadata->>\(metadataKey)", value: metadataValue)
            .gte("created_at", value: cutoff)
            .limit(1)
            .execute()
            .value) ?? []
        return !rows.isEmpty
    }

    /// Drops recipients who've turned off the category `type` falls under
    /// (see `user_settings` — `20260717000000_user_settings` migration).
    /// car_spotted/group_invite/group_request_accepted aren't gated by any
    /// toggle today and pass through untouched. Fails open: if the
    /// `user_settings` lookup itself fails, every recipient still gets
    /// notified rather than a transient read error silently swallowing
    /// notifications no one actually opted out of.
    private func filterRecipients(_ recipientIDs: [UUID], for type: AppNotificationType) async -> [UUID] {
        struct SettingsRow: Decodable {
            let userID: UUID
            let gameNotificationsEnabled: Bool
            let friendNotificationsEnabled: Bool
            let spotEngagementNotificationsEnabled: Bool
            enum CodingKeys: String, CodingKey {
                case userID = "user_id"
                case gameNotificationsEnabled           = "game_notifications_enabled"
                case friendNotificationsEnabled         = "friend_notifications_enabled"
                case spotEngagementNotificationsEnabled = "spot_engagement_notifications_enabled"
            }
        }

        let isEnabled: (SettingsRow) -> Bool
        switch type {
        case .gameInvite, .gameInviteAccepted, .gameWon, .friendPositionChange:
            isEnabled = { $0.gameNotificationsEnabled }
        case .friendRequest, .friendRequestAccepted:
            isEnabled = { $0.friendNotificationsEnabled }
        case .spotLiked, .spotCommented:
            isEnabled = { $0.spotEngagementNotificationsEnabled }
        case .carSpotted, .groupInvite, .groupRequestAccepted:
            return recipientIDs
        }

        guard let rows: [SettingsRow] = try? await supabase
            .from("user_settings")
            .select("user_id, game_notifications_enabled, friend_notifications_enabled, spot_engagement_notifications_enabled")
            .in("user_id", values: recipientIDs.map { $0.uuidString.lowercased() })
            .execute()
            .value
        else { return recipientIDs }

        // A recipient absent from `rows` has no user_settings row yet,
        // which reads as every toggle's DEFAULT (true / enabled) — so
        // only rows that came back AND are explicitly disabled get dropped.
        let disabledIDs = Set(rows.filter { !isEnabled($0) }.map(\.userID))
        return recipientIDs.filter { !disabledIDs.contains($0) }
    }

    private func acceptedFriendIDs(of userID: UUID) async throws -> [UUID] {
        struct FriendshipRow: Decodable {
            let requesterID: UUID
            let addresseeID: UUID
            enum CodingKeys: String, CodingKey {
                case requesterID = "requester_id"
                case addresseeID = "addressee_id"
            }
        }
        let rows: [FriendshipRow] = try await supabase
            .from("friendships")
            .select("requester_id, addressee_id")
            .eq("status", value: "accepted")
            .or("requester_id.eq.\(userID),addressee_id.eq.\(userID)")
            .execute()
            .value

        return rows.map { $0.requesterID == userID ? $0.addresseeID : $0.requesterID }
    }
}

// MARK: - Feed entry (read model, Home notification center)

/// Decoded result of `fetchNotifications(page:)`: a `notifications` row with the
/// actor's profile joined inline by PostgREST. Distinct from `AppNotification`
/// (the plain table row used when writing), the same way `ActivityFeedEntry`
/// sits alongside `Activity` in `ActivityService`.
struct NotificationFeedEntry: Codable, Identifiable, Sendable {
    let id: UUID
    let actorID: UUID?
    let type: AppNotificationType
    let metadata: JSONObject
    var isRead: Bool
    let createdAt: Date
    let actor: ActorSummary?

    enum CodingKeys: String, CodingKey {
        case id, type, metadata, actor
        case actorID   = "actor_id"
        case isRead    = "is_read"
        case createdAt = "created_at"
    }

    struct ActorSummary: Codable, Sendable {
        let displayName: String?
        let username: String?
        let avatarURL: String?
        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case username
            case avatarURL   = "avatar_url"
        }
        var label: String { displayName ?? username ?? "Someone" }
    }
}

extension NotificationFeedEntry {
    private func uuid(_ key: String) -> UUID? {
        metadata[key]?.stringValue.flatMap(UUID.init(uuidString:))
    }

    var carSpotID: UUID?   { uuid("car_spot_id") }
    var gameID: UUID?      { uuid("game_id") }
    var groupID: UUID?     { uuid("group_id") }
    var commentID: UUID?   { uuid("comment_id") }
    var newPosition: Int?  { metadata["new_position"]?.intValue }

    /// Mirrors `AppNotification.carName` — see its doc comment.
    var carName: String? { metadata["car_name"]?.stringValue }

    /// Mirrors `AppNotification.otherParticipantNames` — see its doc comment.
    var otherParticipantNames: [String]? {
        metadata["other_participant_names"]?.arrayValue?.compactMap(\.stringValue)
    }
}
