import Foundation
import Combine

/// A row in `car_definitions` — the catalog entry a spotted car maps to.
/// Decoded from the `car_definitions_with_points` view (not the bare
/// table), which joins in `basePoints` from `rarity_tiers` — see
/// `CarDefinitionService`.
///
/// This is a foundation/seed-stage catalog (~30 hand-picked cars) meant to
/// grow to thousands of rows via CSV/external-data import later — nothing
/// here assumes a small catalog size.
struct CarDefinition: Codable, Sendable, Equatable, Identifiable {
    let id: UUID
    var make: String
    var model: String
    /// Nullable — the AI may only recognize make/model, and most seed
    /// rows don't specify a trim at all.
    var trim: String?
    /// Nullable — not populated in the starter seed data; reserved for
    /// later, more granular entries (e.g. "992" for a 911 generation).
    var generationName: String?
    /// Intentionally broad — the AI only ever returns a rough year range,
    /// never an exact year, so these bounds are meant to catch a wide
    /// span of a model's real production run rather than one generation.
    var yearStart: Int
    var yearEnd: Int
    var bodyStyle: String?
    /// Garage silhouette category (e.g. "compact_suv_crossover") — the
    /// exact name of the Xcode asset to render for an owned/dream car
    /// matched to this definition. Nullable: not every row has one, and
    /// the app must never invent a value when it's missing (renders a
    /// neutral placeholder icon instead — see `CarSilhouetteView`).
    var silhouetteType: String?
    var rarityTier: RarityTier
    /// From `rarity_tiers.base_points`, joined in by
    /// `car_definitions_with_points` — not stored on `car_definitions`
    /// itself, so this is always current with the tier's live value.
    var basePoints: Int
    /// Approximate top speed in mph, from the catalog CSV. Nullable — not
    /// every row (e.g. a hand-seeded row the CSV import never touched) has
    /// one.
    var topSpeedMph: Int?
    /// The model's real-world nameplate launch year, from the catalog CSV
    /// — a display fact, distinct from `yearStart`/`yearEnd` above (which
    /// are a broad AI-matching range, not a launch date). Nullable for the
    /// same reason as `topSpeedMph`.
    var productionStartYear: Int?
    /// The nameplate's country of origin (e.g. "Japan", "United States"),
    /// from the catalog CSV — display-only, used to show a flag next to
    /// `productionStartYear`. Nullable for the same reason as `topSpeedMph`.
    var countryOfOrigin: String?
    /// Restricted at the database level (see the migration's check
    /// constraint) to a fixed vocabulary — jdm, muscle, exotic, etc.
    var tags: [String]
    var region: String
    var isActive: Bool
    /// Reserved for the future 3D-model system — unused for now.
    var assetKey: String?
    var fallbackAssetKey: String?
    let createdAt: Date
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id, make, model, trim
        case generationName = "generation_name"
        case yearStart = "year_start"
        case yearEnd = "year_end"
        case bodyStyle = "body_style"
        case silhouetteType = "silhouette_type"
        case rarityTier = "rarity_tier"
        case basePoints = "base_points"
        case topSpeedMph = "top_speed_mph"
        case productionStartYear = "production_start_year"
        case countryOfOrigin = "country_of_origin"
        case tags, region
        case isActive = "is_active"
        case assetKey = "asset_key"
        case fallbackAssetKey = "fallback_asset_key"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    /// Whether an exact year falls inside this definition's range —
    /// used once a user has confirmed a specific year.
    func contains(year: Int) -> Bool {
        (yearStart...yearEnd).contains(year)
    }

    /// Whether an AI-estimated year *range* overlaps this definition's
    /// range at all. Looser than `contains(year:)` since the input here
    /// is itself a range, not a single year — used during matching,
    /// before the user has confirmed anything.
    func overlaps(estimatedYearStart: Int?, estimatedYearEnd: Int?) -> Bool {
        guard let estimatedYearStart, let estimatedYearEnd else { return true }
        return yearStart <= estimatedYearEnd && estimatedYearStart <= yearEnd
    }
}
