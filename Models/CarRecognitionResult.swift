import Foundation

/// What the AI recognition step returns. Client-side only — never persisted
/// as-is; only the user-confirmed year/make/model end up on the `Spot`.
struct CarRecognitionResult: Sendable, Equatable {
    var year: Int?
    var make: String
    var model: String
    /// 0.0–1.0. Drives both the confidence UI and the conflict-block rule.
    var confidence: Double
    var alternatives: [String] = []
    var explanation: String?

    /// Above this, a manual edit that clearly doesn't match the AI guess
    /// blocks submission (see `CarRecognitionService.conflicts`).
    static let highConfidenceThreshold = 0.85
}
