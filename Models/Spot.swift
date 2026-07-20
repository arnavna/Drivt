import Foundation
import Combine

/// A row in `car_spots` — created by the camera spotting flow. Read-only
/// from the Garage's perspective; it's the source for the "spotted cars"
/// catalog section.
///
/// `latitude`/`longitude` are intentionally coarsened before insert (see
/// `LocationService`) — never store exact street-level coordinates.
/// `locationLabel` requires the additive migration; decodes to `nil` until
/// that column exists, and the UI falls back to "Unknown area".
/// `color`/`trim` require `car_spot_details_migration.sql`; decode to `nil`
/// until that migration has been run.
/// `verificationStatus`/`aiConfidence`/`countsForPoints` require
/// `car_spot_verification_migration.sql`; decode to `nil` until that
/// migration has been run — treat a `nil` `countsForPoints` the same as
/// `false`. `countsForPoints` is the materialized "does this spot earn
/// game points" flag — leaderboard/challenge queries should filter on it
/// directly rather than re-deriving the rule from `verificationStatus` +
/// `aiConfidence` each time.
///
/// `carDefinitionID`/`ai*`/`*PointsAwarded`/`awardedPoints` require the
/// `car_rarity_database` migration; decode to `nil` until it's been run.
/// `ai*` fields are the raw AI guess (audit trail — may differ from the
/// user-confirmed `make`/`model`/`year`/`trim` above); `basePointsAwarded`/
/// `bonusPointsAwarded`/`awardedPoints` are always `0` when
/// `countsForPoints` is `false` — see `CameraSpottingViewModel`.
struct Spot: Codable, Identifiable, Sendable, Equatable {
    let id: UUID
    let spotterID: UUID
    var make: String
    var model: String
    var year: Int?
    var color: String?
    var trim: String?
    var imageURL: String?
    var latitude: Double?
    var longitude: Double?
    var locationLabel: String?
    var note: String?
    let spottedAt: Date
    var verificationStatus: SpotVerificationStatus?
    var aiConfidence: Double?
    var countsForPoints: Bool?
    var carDefinitionID: UUID?
    var aiMake: String?
    var aiModel: String?
    var aiEstimatedYearStart: Int?
    var aiEstimatedYearEnd: Int?
    var aiBodyStyle: String?
    var aiImageQualityScore: Double?
    var basePointsAwarded: Int?
    var bonusPointsAwarded: Int?
    var awardedPoints: Int?
    /// Rarity/year/top-speed for this spot's matched catalog entry —
    /// joined in by `car_definition_id` wherever a query asks for it (see
    /// `ActivityService.fetchHomeFeed`/`GarageService.fetchSpots`). `nil`
    /// whenever `carDefinitionID` is nil (unmatched spot) or a query
    /// didn't request the join — see `SpotStatsView`, which treats both
    /// cases identically (hides the stats block rather than showing
    /// partial data).
    var carDefinition: SpotCarDefinitionSummary?

    enum CodingKeys: String, CodingKey {
        case id
        case spotterID = "spotter_id"
        case make, model, year, color, trim
        case imageURL  = "image_url"
        case latitude, longitude
        case locationLabel = "location_label"
        case note
        case spottedAt = "spotted_at"
        case verificationStatus = "verification_status"
        case aiConfidence = "ai_confidence"
        case countsForPoints = "counts_for_points"
        case carDefinitionID = "car_definition_id"
        case aiMake = "ai_make"
        case aiModel = "ai_model"
        case aiEstimatedYearStart = "ai_estimated_year_start"
        case aiEstimatedYearEnd = "ai_estimated_year_end"
        case aiBodyStyle = "ai_body_style"
        case aiImageQualityScore = "ai_image_quality_score"
        case basePointsAwarded = "base_points_awarded"
        case bonusPointsAwarded = "bonus_points_awarded"
        case awardedPoints = "awarded_points"
        case carDefinition = "car_definition"
    }

    var displayTitle: String {
        if let year {
            return "\(year) \(make) \(model)"
        }
        return "\(make) \(model)"
    }

    var displayLocation: String {
        locationLabel ?? "Unknown area"
    }
}

/// The slice of a matched `CarDefinition` a spot's stats display needs —
/// deliberately lighter than the full `CarDefinition` (no tags/asset keys/
/// etc.), same pattern as `ActivityFeedEntry.CarSummary` elsewhere: a
/// purpose-built join projection, not a reuse of the full model.
struct SpotCarDefinitionSummary: Codable, Sendable, Equatable {
    let rarityTier: RarityTier
    let productionStartYear: Int?
    let topSpeedMph: Int?
    let countryOfOrigin: String?

    enum CodingKeys: String, CodingKey {
        case rarityTier = "rarity_tier"
        case productionStartYear = "production_start_year"
        case topSpeedMph = "top_speed_mph"
        case countryOfOrigin = "country_of_origin"
    }
}
