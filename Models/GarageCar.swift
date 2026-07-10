import Foundation
import Combine

/// Matches the `car_type` enum in `cars` — one table holds both a user's
/// own cars and their dream/favorite cars, distinguished by this field.
enum CarCategory: String, Codable, Sendable {
    case owned
    case dream
}

/// A row in `cars`. Column names match the schema exactly (snake_case),
/// mapped to Swift camelCase via CodingKeys.
///
/// `notes` requires the additive `garage_spotting_migration.sql` column;
/// it's declared Optional so decoding degrades gracefully to `nil` on
/// projects that haven't run that migration yet.
struct GarageCar: Codable, Identifiable, Sendable, Equatable {
    let id: UUID
    let ownerID: UUID
    var carType: CarCategory
    var make: String
    var model: String
    var year: Int?
    var color: String?
    var nickname: String?
    var notes: String?
    var imageURL: String?
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case ownerID   = "owner_id"
        case carType   = "car_type"
        case make, model, year, color, nickname, notes
        case imageURL  = "image_url"
        case createdAt = "created_at"
    }

    /// "2019 Mazda MX-5" — falls back gracefully when year is unknown.
    var displayTitle: String {
        if let year {
            return "\(year) \(make) \(model)"
        }
        return "\(make) \(model)"
    }
}
