import Foundation
import Combine

/// Tunable knobs for car-recognition cost/quality tradeoffs, kept in one
/// place so they're easy to find and adjust without hunting through
/// `CarRecognitionService`/`CameraSpottingViewModel`.
enum RecognitionConfig {
    // MARK: - Detail level

    /// Master switch for quality-gated detail selection. When `false`,
    /// `firstPassDetail(for:)` always returns `.high` regardless of the
    /// local score — a one-line revert if this misbehaves.
    static let enableLocalQualityGate = true

    /// `PhotoQualityAnalyzer` score at/above which the first pass is sent
    /// at cheap `.low` detail rather than `.high`. On `gpt-4o-mini`
    /// specifically, `.low` isn't just "somewhat cheaper" than `.high` —
    /// it's a flat, tiny per-image cost regardless of resolution, versus a
    /// tiled cost for `.high` that's roughly an order of magnitude more.
    /// A photo scoring below this is judged unlikely to identify well at
    /// `.low` anyway, so it skips straight to `.high` instead of paying
    /// for a first pass that would probably just escalate.
    static let localQualityLowDetailThreshold = 0.55

    /// The OpenAI `image_url.detail` level for the first recognition pass,
    /// chosen from `PhotoQualityAnalyzer`'s on-device score for this
    /// specific photo (`nil` — analysis failed — falls back to `.high`,
    /// the safer/more expensive reading rather than a silent under-score).
    ///
    /// This used to be a flat `.high` for every photo. `.low` was tried
    /// once before and reverted: it was a real recognition-quality
    /// regression, and self-reinforcing — the *AI's own* `imageQualityScore`
    /// gated escalation to `.high`, but that score was itself reported
    /// from the same low-detail-degraded first pass, so a genuinely sharp
    /// photo could get marked low-quality (because it was only ever shown
    /// a blurry-by-design downsample) and never escalate to the fix.
    /// `PhotoQualityAnalyzer` breaks that loop by scoring the original
    /// full-resolution photo on-device, before any detail-level decision
    /// or network call — the escalation signal is no longer produced by
    /// the thing it's supposed to gate.
    static func firstPassDetail(for localQualityScore: Double?) -> CarRecognitionService.DetailLevel {
        guard enableLocalQualityGate, let localQualityScore, localQualityScore >= localQualityLowDetailThreshold else {
            return .high
        }
        return .low
    }

    // MARK: - Image preprocessing

    /// Longest side (in points) the analysis image is downscaled to
    /// before being sent for recognition. Recognition doesn't need full
    /// resolution — a smaller image means a smaller (cheaper, faster)
    /// request without materially hurting make/model recognition.
    static let imageAnalysisMaxDimension: CGFloat = 1024

    /// JPEG compression quality (0...1) for the analysis image. Lower
    /// shrinks the request further at some cost to fine detail.
    static let imageAnalysisJPEGQuality: CGFloat = 0.7

    // MARK: - Two-pass escalation

    /// Below this first-pass confidence — provided the photo itself is
    /// decent quality (see `minimumImageQualityForSecondPass`) — escalate
    /// to a second, higher-detail pass rather than accepting the cheap
    /// first pass as final.
    static let firstPassConfidenceThreshold = 0.65

    /// A second-pass result only overrides the first pass outright once
    /// it clears this confidence; below it, whichever pass scored higher
    /// wins — a second pass isn't assumed better just because it cost
    /// more.
    static let secondPassConfidenceThreshold = 0.70

    /// Minimum `PhotoQualityAnalyzer` (`localQualityScore`) worth spending
    /// a second pass on — a blurry/dark photo won't identify better just
    /// because we look harder at it, so don't pay for a second pass on a
    /// bad photo.
    static let minimumImageQualityForSecondPass = 0.5

    /// Master switch for the whole second-pass mechanism. Flip off to
    /// force single-pass (cheapest) recognition everywhere.
    static let enableSecondPassVerification = true

    /// Rarity tiers a first-pass match against is enough, by itself, to
    /// trigger a second pass — a low-cost first guess claiming a
    /// high-value car is exactly the case worth double-checking before
    /// trusting. Mirrors `RarityTier.highRarityTiers`.
    static var highRarityTiers: Set<RarityTier> { RarityTier.highRarityTiers }

    // MARK: - Cost visibility (rough, for logging only)

    /// Rough, deliberately approximate blended $/token estimate for the
    /// configured vision model — NOT a substitute for real OpenAI billing
    /// data. Only used to populate `recognition_cache.estimated_cost` for
    /// at-a-glance cost visibility; adjust to match actual pricing/model.
    static let approximateCostPerToken = 0.0000003
}
