import Foundation
import Combine

/// A single alternate guess, returned when the top identification is uncertain.
struct CarRecognitionAlternative: Codable, Sendable, Equatable {
    var make: String
    var model: String
    var color: String
    var confidence: Double
}

/// Whether a spot's fields should be trusted for game points. Mirrors the
/// `recognize-car` Edge Function's `verificationStatus`, plus `.manual` —
/// applied client-side only, never returned by the AI — for spots whose
/// fields were hand-edited away from a confident AI guess. Persisted on
/// `Spot.verificationStatus`.
enum SpotVerificationStatus: String, Codable, Sendable, Equatable {
    case verified
    case uncertain
    case toyOrModel = "toy_or_model"
    case notCar = "not_car"
    case manual
}

/// What the AI recognition step returns from the `recognize-car` Edge
/// Function. Client-side only — never persisted as-is; only the
/// user-confirmed fields end up on the `Spot`.
///
/// This only identifies the car (make/model/color, optionally year/trim)
/// and classifies whether the photo shows a real, full-size car — no
/// specs, history, fun facts, or other car info, that's out of scope by
/// design, both here and server-side.
struct CarRecognitionResult: Codable, Sendable, Equatable {
    var make: String
    var model: String
    var color: String
    var makeConfidence: Double
    var modelConfidence: Double
    var colorConfidence: Double
    /// Broad year estimate, not a single guessed year — the vision model
    /// is kept low-token and is never asked to commit to an exact year.
    /// `nil` means the AI didn't venture even a range. See
    /// `isPlausibleUserYear` for validating a user-entered exact year
    /// against this range.
    var estimatedYearStart: Int?
    var estimatedYearEnd: Int?
    /// Best-effort, e.g. "sedan"/"coupe"/"suv" — free text, not an enum,
    /// since the vision model's vocabulary here isn't fixed. Used as a
    /// last-resort fallback in `CarDefinitionService` matching.
    var bodyStyle: String?
    /// 0...1, best-effort read on the photo itself (blur/framing/lighting)
    /// rather than the identification — feeds the photo-quality bonus in
    /// `SpotScoringService`. `nil` means the AI didn't report one.
    var imageQualityScore: Double?
    /// Only ever a hint — "do not rely on this" per product spec. Never
    /// used to unlock trim-specific points on its own; see
    /// `SpotVerificationStatus.manual` for what happens when a user types
    /// a trim the AI never suggested.
    var trim: String?
    var trimConfidence: Double?
    /// Overall confidence in the top guess. Drives the conflict-block rule
    /// and (together with `verificationStatus`) the points-eligibility rule.
    var confidence: Double
    /// Anti-cheat classification — see `SpotVerificationStatus`.
    var verificationStatus: SpotVerificationStatus
    var isRealFullSizeCar: Bool
    var isToyOrModel: Bool
    var vehicleScaleConfidence: Double
    var needsRetake: Bool
    var alternatives: [CarRecognitionAlternative] = []

    /// Above this, a manual edit that clearly doesn't match the AI guess
    /// blocks the spot from being posted at all until fixed or retaken
    /// (see `CarRecognitionService.requiredRetakeReason`).
    static let highConfidenceThreshold = 0.85

    /// Trim only prefills the form when its confidence clears this —
    /// otherwise it's left blank for the user to fill in themselves.
    static let optionalFieldConfidenceThreshold = 0.6

    /// Whether a user-supplied exact year is plausible given the AI's
    /// (deliberately broad) estimated range. `slack` widens the range on
    /// both ends so a slightly-conservative AI estimate doesn't cause a
    /// false rejection of a correct manual entry. No estimated range at
    /// all (AI didn't venture one) is treated as "anything is plausible."
    func isPlausibleUserYear(_ year: Int, slack: Int = 2) -> Bool {
        guard let start = estimatedYearStart, let end = estimatedYearEnd else { return true }
        return ((start - slack)...(end + slack)).contains(year)
    }
}
