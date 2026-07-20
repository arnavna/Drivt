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
///
/// `sortOrder` requires the `20260713010000_cars_sort_order` migration;
/// it's decoded with a default of 0 so older rows still decode cleanly.
struct GarageCar: Identifiable, Sendable, Equatable {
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
    var usesSilhouette: Bool = false
    let createdAt: Date
    var sortOrder: Int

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
        guard let raw = color else { return nil }
        if raw.hasPrefix("#") { return Color(hexString: raw) }
        let name = raw.lowercased()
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
            ?? CarCatalog.colorSwatchMap.first { $0.name.lowercased() == name }?.color
    }
}

// MARK: - Codable
// Kept in an extension so Swift still synthesises the memberwise init
// (used in previews and tests). The custom decoder adds graceful fallback
// for sort_order, which may be absent on rows from before the migration.

extension GarageCar: Codable {
    enum CodingKeys: String, CodingKey {
        case id
        case ownerID   = "owner_id"
        case carType   = "car_type"
        case make, model, year, color, nickname, notes
        case imageURL       = "image_url"
        case usesSilhouette = "use_silhouette"
        case createdAt      = "created_at"
        case sortOrder      = "sort_order"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id        = try c.decode(UUID.self,         forKey: .id)
        ownerID   = try c.decode(UUID.self,         forKey: .ownerID)
        carType   = try c.decode(CarCategory.self,  forKey: .carType)
        make      = try c.decode(String.self,       forKey: .make)
        model     = try c.decode(String.self,       forKey: .model)
        year      = try c.decodeIfPresent(Int.self,    forKey: .year)
        color     = try c.decodeIfPresent(String.self, forKey: .color)
        nickname  = try c.decodeIfPresent(String.self, forKey: .nickname)
        notes     = try c.decodeIfPresent(String.self, forKey: .notes)
        imageURL       = try c.decodeIfPresent(String.self, forKey: .imageURL)
        usesSilhouette = (try? c.decodeIfPresent(Bool.self, forKey: .usesSilhouette)) ?? false
        createdAt      = try c.decode(Date.self,            forKey: .createdAt)
        sortOrder      = (try? c.decodeIfPresent(Int.self,  forKey: .sortOrder)) ?? 0
    }
}
