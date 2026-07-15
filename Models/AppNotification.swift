import Foundation
import Combine
import Supabase

/// Matches the `notification_type` Postgres enum on `notifications`
/// (extended by `20260715000000_notification_type_enum_values.sql`).
enum AppNotificationType: String, Codable, Sendable {
    case carSpotted            = "car_spotted"
    case gameWon                = "game_won"
    case friendPositionChange   = "friend_position_change"
    case friendRequest          = "friend_request"
    case friendRequestAccepted  = "friend_request_accepted"
    case groupInvite            = "group_invite"
    case groupRequestAccepted   = "group_request_accepted"
    case gameInvite              = "game_invite"
    case gameInviteAccepted      = "game_invite_accepted"
    case spotLiked               = "spot_liked"
    case spotCommented           = "spot_commented"
}

/// A row in `notifications` — the per-user inbox, distinct from
/// `activities` (the public Home feed / Crew Map content table; see
/// `Activity`). No stored title/body: `metadata` carries just enough
/// (entity ids) to build copy and navigate at read time by joining
/// `actor_id` + whatever `metadata` points at for this row's `type`.
///
/// Named `AppNotification` (not `Notification`) to avoid colliding with
/// Foundation's `Notification` type.
struct AppNotification: Codable, Identifiable, Sendable {
    let id: UUID
    let userID: UUID
    var actorID: UUID?
    var type: AppNotificationType
    var metadata: JSONObject
    var isRead: Bool
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, type, metadata
        case userID    = "user_id"
        case actorID   = "actor_id"
        case isRead    = "is_read"
        case createdAt = "created_at"
    }
}

// MARK: - Metadata accessors

/// Typed reads into `metadata` per notification type. `metadata` is
/// intentionally untyped storage (JSONB) — this extension is the one
/// place that knows which keys each `type` populates, so call sites don't
/// each need to remember the string keys from `NotificationService`.
extension AppNotification {
    private func uuid(_ key: String) -> UUID? {
        metadata[key]?.stringValue.flatMap(UUID.init(uuidString:))
    }

    var carSpotID: UUID?          { uuid("car_spot_id") }
    var gameID: UUID?             { uuid("game_id") }
    var groupID: UUID?            { uuid("group_id") }
    var commentID: UUID?          { uuid("comment_id") }
    var newPosition: Int?         { metadata["new_position"]?.intValue }

    /// `car_spots.make`/`.model` joined at dispatch time — carSpotted/spotLiked
    /// only. Denormalized rather than resolved via `car_spot_id` at read time
    /// so the feed's copy never costs an extra join per row (see NotificationService docs).
    var carName: String?           { metadata["car_name"]?.stringValue }

    /// gameWon only — every other participant's display name, winner excluded,
    /// resolved once at dispatch time from `GameService.fetchParticipants`.
    var otherParticipantNames: [String]? {
        metadata["other_participant_names"]?.arrayValue?.compactMap(\.stringValue)
    }
}
