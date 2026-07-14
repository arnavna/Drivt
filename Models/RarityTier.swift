import Foundation
import Combine

/// The six real-world-rarity tiers a `CarDefinition` can belong to.
/// Mirrors the `rarity_tiers.tier` values in Postgres. This enum only
/// fixes the known set of tier names for exhaustive Swift `switch`es —
/// `rarity_tiers.base_points` (see `RarityTierInfo`) stays the single
/// source of truth for point *values*, so tuning them never requires an
/// app release.
enum RarityTier: String, Codable, Sendable, CaseIterable, Equatable {
    case common
    case uncommon
    case enthusiast
    case rare
    case veryRare = "very_rare"
    case ultraRare = "ultra_rare"

    /// Minimum AI `confidence` a spot matched to this tier must clear to be
    /// scored as verified (and earn points) rather than needing manual
    /// review. Higher tiers demand higher confidence — a false-positive
    /// exotic ID is worth cheating for, a false-positive Camry isn't.
    ///
    /// Replaces the old hardcoded `rareMakes` set that used to live on
    /// `CarRecognitionResult` — this is the single, tunable, data-adjacent
    /// place that gate now lives. See
    /// `CameraSpottingViewModel.effectiveVerificationStatus`.
    var requiredConfidence: Double {
        switch self {
        case .common:     return 0.60
        case .uncommon:   return 0.65
        case .enthusiast: return 0.75
        case .rare:       return 0.80
        case .veryRare:   return 0.85
        case .ultraRare:  return 0.90
        }
    }

    /// Tiers rare enough that a spot claiming one is worth a closer look —
    /// e.g. escalating to a second, higher-detail recognition pass before
    /// trusting it. See `RecognitionConfig.highRarityTiers`.
    static let highRarityTiers: Set<RarityTier> = [.enthusiast, .rare, .veryRare, .ultraRare]

    var isHighRarity: Bool { Self.highRarityTiers.contains(self) }

    /// User-facing label — matches the wording product wants shown in the
    /// app (e.g. "Rarity: Common"), independent of the Swift case name.
    var displayName: String {
        switch self {
        case .common:     return "Common"
        case .uncommon:   return "Uncommon"
        case .enthusiast: return "Enthusiast"
        case .rare:       return "Rare"
        case .veryRare:   return "Very Rare"
        case .ultraRare:  return "Ultra Rare"
        }
    }
}

/// Ordering for "or higher" comparisons (e.g. a `first_to_rarity` game
/// targeting "legendary or higher" — a unicorn spot should count too).
/// The single source of truth for tier order is this enum's declaration
/// order above, which is deliberately kept identical to `rarity_tiers.
/// sort_order` in Postgres (daily=1 ... unicorn=6) — never hardcode the
/// order a second time elsewhere.
extension RarityTier: Comparable {
    private var sortOrder: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    static func < (lhs: RarityTier, rhs: RarityTier) -> Bool {
        lhs.sortOrder < rhs.sortOrder
    }
}

/// A row from `rarity_tiers` — a tier name paired with its current base
/// point value and display order.
struct RarityTierInfo: Codable, Sendable, Equatable, Identifiable {
    var tier: RarityTier
    var basePoints: Int
    var sortOrder: Int

    var id: RarityTier { tier }

    enum CodingKeys: String, CodingKey {
        case tier
        case basePoints = "base_points"
        case sortOrder = "sort_order"
    }
}
