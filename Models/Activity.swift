import Foundation
import Combine

/// Matches the `activity_type` enum in `activities`.
/// New values (friend_accepted, game_won, game_progress) require
/// social_activity_migration.sql to be applied first. `modification_added`
/// requires car_modification_activity_migration.sql.
enum ActivityType: String, Codable, Sendable {
    case carSpotted       = "car_spotted"
    case carAdded         = "car_added"
    case driveLogged      = "drive_logged"
    case friendAccepted   = "friend_accepted"
    case gameWon          = "game_won"
    case gameProgress     = "game_progress"
    case modificationAdded = "modification_added"
}

/// A row in `activities` — a normalized pointer, not stored copy. Exactly
/// one of `carID` / `carSpotID` / `driveID` is set, matching `type`. The
/// Home feed (a different feature) is responsible for joining this against
/// `profiles`/`cars`/`car_spots` to build display copy like
/// "Ronald spotted a 2021 Subaru Crosstrek near Philadelphia, PA."
///
/// This feature only ever *writes* rows here (via ActivityService) when a
/// car is spotted or added — it does not read/render the feed.
struct Activity: Codable, Identifiable, Sendable {
    let id: UUID
    let actorID: UUID
    var type: ActivityType
    var carID: UUID?
    var carSpotID: UUID?
    var driveID: UUID?
    var carModificationID: UUID?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case actorID           = "actor_id"
        case type
        case carID             = "car_id"
        case carSpotID         = "car_spot_id"
        case driveID           = "drive_id"
        case carModificationID = "car_modification_id"
        case createdAt         = "created_at"
    }
}
