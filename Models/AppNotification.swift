import Foundation
import Combine

/// Matches the `notification_type` enum added by
/// `garage_spotting_migration.sql`. Only one case for now.
enum AppNotificationType: String, Codable, Sendable {
    case carSpotted = "car_spotted"
}

/// A row in `notifications` (from the additive migration — see
/// `garage_spotting_migration.sql`). Same normalized-pointer style as
/// `Activity`: no stored title/body, just enough to build copy at read
/// time by joining `actor_id` + `car_spot_id`.
///
/// Named `AppNotification` (not `Notification`) to avoid colliding with
/// Foundation's `Notification` type.
struct AppNotification: Codable, Identifiable, Sendable {
    let id: UUID
    let userID: UUID
    var actorID: UUID?
    var type: AppNotificationType
    var carSpotID: UUID?
    var isRead: Bool
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case userID    = "user_id"
        case actorID   = "actor_id"
        case type
        case carSpotID = "car_spot_id"
        case isRead    = "is_read"
        case createdAt = "created_at"
    }
}
