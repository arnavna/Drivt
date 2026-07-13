import Foundation
import Supabase
import Combine

/// Base/bonus/total point breakdown for a single spot — mirrors
/// `car_spots.base_points_awarded`/`bonus_points_awarded`/`awarded_points`.
struct SpotPointBreakdown: Equatable, Sendable {
    let basePoints: Int
    let bonusPoints: Int
    let totalPoints: Int
}

/// Calculates spot points and checks for first-time-spot status. Kept as
/// a single, clean scoring function rather than scattered across
/// view/view-model code, per the "don't over-reward uncertain
/// recognition" rule: this is the one place that rule gets enforced.
///
/// TODO(product, 2026-07-13): every spot still computes and persists a
/// real point value here — `GameProgressService.recordSpotAgainstActiveGames`
/// depends on `car_spots.awarded_points > 0` for game eligibility, so this
/// can't just return zero. But per current product direction, points are
/// only meant to *matter* to the user within an active game — normal,
/// non-game spotting is meant to read as chill rarity-based car
/// collecting, not a points game. This computation intentionally hasn't
/// changed yet; what still needs doing is hiding/reframing points in the
/// solo-spotting UI (e.g. `SpotPointsBanner`) so they don't surface
/// outside a game context. Revisit if that framing changes again.
struct SpotScoringService {
    /// Bonus sizes, expressed as fractions of a spot's base points (from
    /// its matched `CarDefinition`'s rarity tier). Centralized here so
    /// they're tunable in one place rather than hardcoded per call site.
    enum Bonus {
        static let firstTimeSpot: Double = 0.50
        static let highConfidenceExactModel: Double = 0.20
        /// Applied as `maxPhotoQuality * imageQualityScore` — a partial
        /// score gets a partial bonus, not all-or-nothing.
        static let maxPhotoQuality: Double = 0.25
    }

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    private struct ExistingSpotRow: Decodable {
        let id: UUID
    }

    /// Whether the signed-in user has never before logged a spot matched
    /// to this `car_definitions` row. Duplicates are never blocked (see
    /// `calculateSpotPoints`) — this only decides first-time-bonus
    /// eligibility.
    func isFirstTimeSpot(carDefinitionID: UUID) async throws -> Bool {
        let userID = try await requireUserID()
        let existing: [ExistingSpotRow] = try await supabase
            .from("car_spots")
            .select("id")
            .eq("spotter_id", value: userID)
            .eq("car_definition_id", value: carDefinitionID)
            .limit(1)
            .execute()
            .value
        return existing.isEmpty
    }

    /// Computes the point breakdown for a single spot.
    ///
    /// Pure and synchronous by design: callers resolve `isFirstTime` (a DB
    /// lookup — see `isFirstTimeSpot`) and `isHighConfidenceExactModel`
    /// beforehand, so this function has no I/O and is trivially testable
    /// — see `SpotScoringExamples`.
    ///
    /// `isHighConfidenceExactModel` should be true only when the AI's
    /// result was `.verified`, its `confidence` cleared
    /// `CarRecognitionResult.highConfidenceThreshold`, and the catalog
    /// match quality was `.exactWithTrim` or `.makeModelYear` (i.e. not a
    /// generic body-style fallback) — deliberately conservative, per the
    /// "don't over-reward uncertain recognition" rule. A user-supplied
    /// trim/year the AI never confirmed does not, by itself, qualify.
    ///
    /// All bonuses are percentages of `basePoints`, summed once and
    /// applied to the base in a single step — never compounded bonus-on-
    /// bonus — then rounded once at the end.
    static func calculateSpotPoints(
        basePoints: Int,
        isFirstTime: Bool,
        isHighConfidenceExactModel: Bool,
        imageQualityScore: Double?,
        streakBonusFraction: Double = streakBonus(currentStreakLength: 0)
    ) -> SpotPointBreakdown {
        var bonusFraction = 0.0

        if isFirstTime {
            bonusFraction += Bonus.firstTimeSpot
        }
        if isHighConfidenceExactModel {
            bonusFraction += Bonus.highConfidenceExactModel
        }
        if let imageQualityScore {
            bonusFraction += Bonus.maxPhotoQuality * min(1, max(0, imageQualityScore))
        }
        bonusFraction += max(0, streakBonusFraction)

        let base = Double(basePoints)
        let bonus = base * bonusFraction
        let bonusPoints = Int(bonus.rounded())
        let totalPoints = Int((base + bonus).rounded())

        return SpotPointBreakdown(basePoints: basePoints, bonusPoints: bonusPoints, totalPoints: totalPoints)
    }

    /// Placeholder — streaks aren't implemented yet (no streak-tracking
    /// data exists). Always returns 0 until there's a real signal to
    /// compute from; kept as its own function so wiring in a real streak
    /// bonus later is a one-line change at the call site, not a new
    /// parameter threaded through every caller.
    static func streakBonus(currentStreakLength: Int) -> Double {
        0
    }
}
