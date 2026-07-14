import UIKit
import Vision

/// On-device (no AI, no network) heuristic for "this photo is of a screen
/// showing a car, not a real car in front of the camera" — a backstop
/// alongside the AI's own screen/toy judgment, not a replacement for it.
/// The AI already gets the full uncropped photo specifically so it can
/// catch this (see `CarRecognitionService`'s `contextImage` docs), but its
/// judgment isn't perfect, and this runs regardless of what it decides.
///
/// Three independent weak signals (a dominant screen-shaped rectangle, a
/// dense cluster of legible text, and OCR text that reads like browser/app
/// UI chrome) each contribute a weight toward a combined score — no single
/// signal alone crosses `screenProbabilityThreshold`, but any two agreeing
/// does. That's deliberately conservative for the same reason the original
/// two-signal AND was: a car window or storefront can look rectangular; a
/// dealer lot sign can have a couple of text clusters — but a real car
/// photo essentially never trips two of these three at once. A false
/// positive here only costs a soft warning and zero points (see
/// `CameraSpottingViewModel.isLikelyScreenPhoto`/`earnsPoints`) — never a
/// hard block — but it should still be rare enough not to be annoying.
/// Structured as independent weighted signals (rather than a hardcoded
/// AND) specifically so another detector can be added later as one more
/// weighted term without touching this combining logic. `MoireDetector`
/// (frequency-domain pixel-grid analysis) already runs alongside these
/// three in shadow mode — computed and logged, not yet counted toward
/// `score` — see its own doc comment for why.
enum ScreenPhotoDetector {
    /// `VNDetectRectanglesRequest.minimumSize` is a fraction of *image
    /// area*, not of a linear dimension — a 0.5 here (the original value)
    /// demanded the candidate rectangle cover half the frame's pixels,
    /// which a handheld photo of a laptop/phone screen at a natural
    /// distance essentially never does (Vision's own SDK default is
    /// 0.2). That mismatch is why this detector never fired on real
    /// test photos despite "blatantly obvious" glare/bezels/UI chrome.
    /// 0.15 still requires the screen to be a genuinely prominent subject
    /// of the frame, not an incidental rectangle in the background.
    private static let minRectangleCoverage: Float = 0.15
    /// Vision's own default is 0.5 — 0.85 (the original value) demanded a
    /// near-ideal candidate, which glare/moiré/off-axis screen photos
    /// routinely fall short of. 0.6 stays above the default (still
    /// deliberately conservative) without requiring a studio-clean shot.
    private static let minRectangleConfidence: Float = 0.6
    /// Band around common screen aspect ratios, expressed as short:long
    /// side (orientation-independent) — 16:9 ≈ 0.56, 16:10 = 0.625,
    /// 3:2 ≈ 0.67, 4:3 = 0.75. Widened from the original 0.5...0.8 to
    /// also cover a modern tall phone screen held in portrait (≈9:19.5 ≈
    /// 0.46, previously just outside the band — a very common real case:
    /// a phone showing a car listing, not just a laptop/monitor) up
    /// through a near-square tablet.
    private static let screenAspectRatioRange: ClosedRange<Float> = 0.35...0.85
    /// Screen photos legitimately vary a lot in how much legible text
    /// Vision can pull out — a single clean listing photo has far less
    /// on-screen chrome than a busy search-results page, and glare/moiré
    /// from photographing a screen actively hurts OCR confidence, working
    /// against this signal in exactly the cases it's meant to catch. 6
    /// (the original value) demanded a text-dense page; 4 still requires
    /// multiple distinct legible clusters — a real car photo's plate/badge
    /// alone won't clear it — without requiring a whole webpage's worth.
    private static let minTextRegionsForScreen = 4

    /// Case-insensitive substrings that, if OCR reads them anywhere in
    /// frame, strongly suggest the camera is pointed at a browser/app UI
    /// rather than a real car — URLs and common web-listing/marketplace
    /// chrome someone photographing a "spot" off a screen would plausibly
    /// have open. Deliberately generic web/marketplace terms only, not
    /// car-specific words (a real dealer lot sign legitimately says
    /// "search inventory" or similar without being a screen photo on its
    /// own — this is one weighted signal among three, not a standalone
    /// rejection).
    private static let browserUIKeywords: [String] = [
        "http://", "https://", "www.", ".com", ".net", ".org",
        "google images", "search results", "sign in", "log in",
        "add to cart", "add to favorites", "cargurus", "autotrader",
        "cars.com", "craigslist", "marketplace", "ebay motors", "carfax"
    ]

    /// Combined weighted score at/above this reports positive. Calibrated
    /// so any two of the three signals agree (0.4+0.3, 0.4+0.4, or
    /// 0.3+0.4 are all ≥ 0.6) but no single signal alone ever crosses it
    /// (max single weight is 0.4) — preserves the "at least two
    /// independent signals must agree" conservatism of the original
    /// design while letting a strong OCR-content match substitute for
    /// either the rectangle or the text-density signal, not just add to
    /// them.
    private static let screenProbabilityThreshold = 0.6
    private static let rectangleWeight = 0.4
    private static let textDensityWeight = 0.3
    private static let ocrContentWeight = 0.4

    private struct TextAnalysis {
        let regionCount: Int
        let matchedKeyword: String?
    }

    /// `image` should already be upright (`imageOrientation == .up`) — the
    /// same normalized image `LicensePlateBlurService` produces, not a raw
    /// camera buffer. Never throws; a detection failure reads as "not a
    /// screen photo" rather than blocking the flow.
    static func isLikelyScreenPhoto(_ image: UIImage) async -> Bool {
        guard let cgImage = image.cgImage else { return false }

        async let rectangleBoundingBox = screenLikeRectangleBoundingBox(in: cgImage)
        async let textAnalysis = analyzeText(in: cgImage)
        let (rectangleBox, text) = await (rectangleBoundingBox, textAnalysis)
        let rectangleFound = rectangleBox != nil

        // Shadow mode only — computed and logged for calibration, never
        // affects the score below. See MoireDetector's doc comment for why.
        #if DEBUG
        Task.detached(priority: .background) {
            MoireDetector.logOnlyScore(for: image, rectangle: rectangleBox)
        }
        #endif

        var score = 0.0
        var reasons: [String] = []

        if rectangleFound {
            score += rectangleWeight
            reasons.append("screen-shaped rectangle")
        }
        if text.regionCount >= minTextRegionsForScreen {
            score += textDensityWeight
            reasons.append("\(text.regionCount) text regions")
        }
        if let matchedKeyword = text.matchedKeyword {
            score += ocrContentWeight
            reasons.append("browser/UI text (\"\(matchedKeyword)\")")
        }

        let result = score >= screenProbabilityThreshold
        debugLog("score=\(score) reasons=\(reasons) -> isLikelyScreenPhoto=\(result)")
        return result
    }

    /// Normalized (Vision-space, bottom-left origin) bounding box of the
    /// highest-confidence screen-like rectangle found, or `nil` if none
    /// qualified. Returning the box (not just whether one exists) lets
    /// `MoireDetector` analyze that specific region rather than the whole
    /// frame — see its shadow-mode call above.
    private static func screenLikeRectangleBoundingBox(in cgImage: CGImage) async -> CGRect? {
        await withCheckedContinuation { continuation in
            let request = VNDetectRectanglesRequest { request, error in
                guard error == nil, let results = request.results as? [VNRectangleObservation] else {
                    if let error {
                        debugLog("rectangle detection failed: \(error.localizedDescription)")
                    }
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: results.first?.boundingBox)
            }
            request.minimumConfidence = minRectangleConfidence
            request.minimumAspectRatio = screenAspectRatioRange.lowerBound
            request.maximumAspectRatio = screenAspectRatioRange.upperBound
            request.minimumSize = minRectangleCoverage
            request.maximumObservations = 3

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                debugLog("Vision rectangle request failed: \(error.localizedDescription)")
                continuation.resume(returning: nil)
            }
        }
    }

    /// One Vision text pass drives both the region-count signal and the
    /// OCR-content signal — no reason to run recognition twice over the
    /// same image for two different readings of its output.
    private static func analyzeText(in cgImage: CGImage) async -> TextAnalysis {
        await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                guard error == nil, let results = request.results as? [VNRecognizedTextObservation] else {
                    if let error {
                        debugLog("text detection failed: \(error.localizedDescription)")
                    }
                    continuation.resume(returning: TextAnalysis(regionCount: 0, matchedKeyword: nil))
                    return
                }
                let candidates = results.compactMap { $0.topCandidates(1).first }
                    .filter { $0.confidence > 0.3 }
                let joined = candidates.map(\.string).joined(separator: " ").lowercased()
                let matchedKeyword = browserUIKeywords.first { joined.contains($0) }
                continuation.resume(returning: TextAnalysis(regionCount: candidates.count, matchedKeyword: matchedKeyword))
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                debugLog("Vision text request failed: \(error.localizedDescription)")
                continuation.resume(returning: TextAnalysis(regionCount: 0, matchedKeyword: nil))
            }
        }
    }

    private static func debugLog(_ message: String) {
        #if DEBUG
        print("[ScreenPhotoDetector] \(message)")
        #endif
    }
}
