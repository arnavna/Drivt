import Foundation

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
    var year: Int?
    var yearConfidence: Double?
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

    /// Year/trim only prefill the form when their confidence clears this —
    /// otherwise they're left blank for the user to fill in themselves.
    static let optionalFieldConfidenceThreshold = 0.6

    /// Minimum `confidence` for a verified spot of an ordinary car to earn
    /// game points.
    static let normalCarPointsThreshold = 0.70

    /// Minimum `confidence` for a verified spot of a rare/high-value car to
    /// earn game points — stricter, since a false-positive exotic ID is
    /// worth cheating for.
    static let rareCarPointsThreshold = 0.85

    /// Makes treated as "rare/high-value" for the stricter points bar.
    /// Deliberately simple/hardcoded — this app has no car-rarity/valuation
    /// data model, just an anti-cheat threshold bump for the makes most
    /// likely to be worth faking a spot for.
    private static let rareMakes: Set<String> = [
        "ferrari", "lamborghini", "mclaren", "bugatti", "koenigsegg", "pagani",
        "rolls-royce", "rolls royce", "bentley", "aston martin", "maserati",
        "lotus", "rimac", "de tomaso", "spyker",
    ]

    /// The confidence bar this result's make must clear to earn game points.
    var pointsConfidenceThreshold: Double {
        let normalizedMake = make.lowercased().trimmingCharacters(in: .whitespaces)
        return Self.rareMakes.contains(normalizedMake) ? Self.rareCarPointsThreshold : Self.normalCarPointsThreshold
    }

    /// Whether this AI result, taken at face value, qualifies for game
    /// points. Callers still need to check for a conflicting manual edit —
    /// see `CarRecognitionService.requiredRetakeReason` — which blocks
    /// posting entirely rather than just withholding points.
    var earnsPointsAsIs: Bool {
        verificationStatus == .verified && confidence >= pointsConfidenceThreshold
    }
}
