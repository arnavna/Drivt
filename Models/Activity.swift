import Foundation
import Combine

/// Matches the `activity_type` enum in `activities`. `activities` is the
/// Home feed / Crew Map content table and is scoped to exactly these two
/// live post types — legacy values (car_added, drive_logged,
/// friend_accepted, game_progress, modification_added) were write-only
/// dead rows (never read by any query) and have been retired; the
/// per-user "you should know about this" cases now live in `notifications`
/// (see `AppNotification`), not here.
enum ActivityType: String, Codable, Sendable {
    case carSpotted = "car_spotted"
    case gameWon    = "game_won"
}

/// A row in `activities` — a normalized pointer, not stored copy. Exactly
/// one of `carSpotID` / `gameID` is set, matching `type`. The Home feed (a
/// different feature) is responsible for joining this against
/// `profiles`/`cars`/`car_spots` to build display copy like
/// "Ronald spotted a 2021 Subaru Crosstrek near Philadelphia, PA."
///
/// This feature only ever *writes* rows here (via ActivityService) when a
/// car is spotted or a game is won — it does not read/render the feed.
struct Activity: Codable, Identifiable, Sendable {
    let id: UUID
    let actorID: UUID
    var type: ActivityType
    var carSpotID: UUID?
    var gameID: UUID?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case actorID   = "actor_id"
        case type
        case carSpotID = "car_spot_id"
        case gameID    = "game_id"
        case createdAt = "created_at"
    }
}
