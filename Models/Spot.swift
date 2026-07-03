import Foundation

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

    enum CodingKeys: String, CodingKey {
        case id
        case spotterID = "spotter_id"
        case make, model, year, color, trim
        case imageURL  = "image_url"
        case latitude, longitude
        case locationLabel = "location_label"
        case note
        case spottedAt = "spotted_at"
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
