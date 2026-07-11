import Foundation
import Combine
import SwiftUI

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

    /// Best-effort `Color` for this car's free-text `color` (e.g. "Soul Red",
    /// "Nardo Grey") via keyword matching — the schema has no paint hex, just
    /// what the owner typed. `nil` when there's no color or no recognizable
    /// keyword, so callers can fall back to their own default accent.
    var mappedColor: Color? {
        guard let name = color?.lowercased() else { return nil }
        let keywordMap: [(keyword: String, color: Color)] = [
            ("red", .red), ("crimson", .red), ("maroon", .red),
            ("blue", .blue), ("navy", .blue),
            ("green", .green), ("racing green", .green),
            ("yellow", .yellow),
            ("orange", .orange),
            ("purple", .purple), ("violet", .purple),
            ("black", GAC.textFaint),
            ("white", .white), ("pearl", .white),
            ("silver", .gray), ("gray", .gray), ("grey", .gray),
            ("gold", GAC.amber), ("bronze", GAC.amber), ("amber", GAC.amber),
        ]
        return keywordMap.first { name.contains($0.keyword) }?.color
    }
}
