import Foundation

/// A single alternate guess, returned when the top identification is uncertain.
struct CarRecognitionAlternative: Codable, Sendable, Equatable {
    var make: String
    var model: String
    var color: String
    var confidence: Double
}

/// What the AI recognition step returns from the `recognize-car` Edge
/// Function. Client-side only — never persisted as-is; only the
/// user-confirmed fields end up on the `Spot`.
///
/// This only identifies the car (make/model/color, optionally year/trim).
/// It deliberately carries no specs, history, fun facts, or other car info
/// — that's out of scope by design, both here and server-side.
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
    /// Overall confidence in the top guess. Drives the conflict-block rule.
    var confidence: Double
    var alternatives: [CarRecognitionAlternative] = []

    /// Above this, a manual edit that clearly doesn't match the AI guess
    /// blocks submission (see `CarRecognitionService.conflicts`).
    static let highConfidenceThreshold = 0.85

    /// Year/trim only prefill the form when their confidence clears this —
    /// otherwise they're left blank for the user to fill in themselves.
    static let optionalFieldConfidenceThreshold = 0.6
}
