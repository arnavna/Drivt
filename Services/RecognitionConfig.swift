import Foundation
import Combine

/// Tunable knobs for car-recognition cost/quality tradeoffs, kept in one
/// place so they're easy to find and adjust without hunting through
/// `CarRecognitionService`/`CameraSpottingViewModel`.
enum RecognitionConfig {
    // MARK: - Detail level

    /// The OpenAI `image_url.detail` level for the first recognition pass.
    ///
    /// Was `.low` (a flat, cheap cost regardless of resolution — OpenAI
    /// internally downsamples to a fixed 512×512/~85 tokens) from the
    /// "low-detail-first" cost optimization. That saved money but was a
    /// real recognition-quality regression: a `.low` image loses exactly
    /// the fine detail needed to tell similar makes/models apart, and
    /// worse, it's self-reinforcing — `imageQualityScore` (the signal that
    /// gates escalating to a `.high` second pass, see
    /// `firstPassConfidenceThreshold`/`minimumImageQualityForSecondPass`
    /// below) is itself reported by the same low-detail-degraded first
    /// pass, so a genuinely sharp photo could get marked low-quality
    /// (because it's only ever shown a blurry-by-design 512×512 version)
    /// and never escalate to the fix. Back to `.high` restores the
    /// pre-regression behavior at several-times-higher per-scan cost.
    static let firstPassDetail: CarRecognitionService.DetailLevel = .high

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
    /// to a second, higher-detail/trim-aware pass rather than accepting
    /// the cheap first pass as final.
    static let firstPassConfidenceThreshold = 0.65

    /// A second-pass result only overrides the first pass outright once
    /// it clears this confidence; below it, whichever pass scored higher
    /// wins — a second pass isn't assumed better just because it cost
    /// more.
    static let secondPassConfidenceThreshold = 0.70

    /// Minimum `imageQualityScore` worth spending a second pass on — a
    /// blurry/dark photo won't identify better just because we look
    /// harder at it, so don't pay for a second pass on a bad photo.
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
