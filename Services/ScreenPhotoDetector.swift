import UIKit
import Vision

/// On-device (no AI, no network) heuristic for "this photo is of a screen
/// showing a car, not a real car in front of the camera" — a backstop
/// alongside the AI's own screen/toy judgment, not a replacement for it.
/// The AI already gets the full uncropped photo specifically so it can
/// catch this (see `CarRecognitionService`'s `contextImage` docs), but its
/// judgment isn't perfect, and this runs regardless of what it decides.
///
/// Deliberately conservative: both signals below (a dominant screen-shaped
/// rectangle, and a high density of small text clusters) must agree before
/// this reports positive. Either alone is common in ordinary photos — a
/// car window or a storefront can look rectangular; a dealer lot or a
/// parking sign can have a couple of text clusters — but a real car photo
/// essentially never has *both* a screen-dominant frame *and* a page's
/// worth of scattered text at once. That combination is what makes a
/// false positive on a genuine spot rare, which matters because a false
/// positive here only costs a soft warning and zero points (see
/// `CameraSpottingViewModel.isLikelyScreenPhoto`/`earnsPoints`) — never a
/// hard block — but it should still be rare enough not to be annoying.
enum ScreenPhotoDetector {
    /// A rectangle must cover at least this fraction of the image to
    /// count as "the photo is dominated by a screen," not just "there's a
    /// rectangular object somewhere in frame."
    private static let minRectangleCoverage: Float = 0.5
    /// High relative to Vision's own default (0.5) — only a rectangle
    /// Vision itself is quite sure about, not a loose/ambiguous candidate.
    private static let minRectangleConfidence: Float = 0.85
    /// Narrow-ish band around common screen aspect ratios (16:9 ≈ 0.56,
    /// 16:10 = 0.625, 3:2 ≈ 0.67, 4:3 = 0.75) — wide enough to cover a
    /// laptop/monitor photographed slightly off-axis, not so wide it
    /// matches arbitrary rectangular objects (a car door, a building
    /// facade) that aren't screen-shaped at all.
    private static let screenAspectRatioRange: ClosedRange<Float> = 0.5...0.8
    /// A real car photo essentially never has this many separate legible
    /// text clusters (a plate is one, maybe a badge is another) — a
    /// screenshot of a search-results/wiki page bristles with headings,
    /// captions, and UI chrome.
    private static let minTextRegionsForScreen = 6

    /// `image` should already be upright (`imageOrientation == .up`) — the
    /// same normalized image `LicensePlateBlurService` produces, not a raw
    /// camera buffer. Never throws; a detection failure reads as "not a
    /// screen photo" rather than blocking the flow.
    static func isLikelyScreenPhoto(_ image: UIImage) async -> Bool {
        guard let cgImage = image.cgImage else { return false }

        async let hasDominantRectangle = hasScreenLikeRectangle(in: cgImage)
        async let textRegionCount = countTextRegions(in: cgImage)
        let (rectangleFound, count) = await (hasDominantRectangle, textRegionCount)

        let result = rectangleFound && count >= minTextRegionsForScreen
        debugLog("dominantRectangle=\(rectangleFound) textRegions=\(count) -> isLikelyScreenPhoto=\(result)")
        return result
    }

    private static func hasScreenLikeRectangle(in cgImage: CGImage) async -> Bool {
        await withCheckedContinuation { continuation in
            let request = VNDetectRectanglesRequest { request, error in
                guard error == nil, let results = request.results as? [VNRectangleObservation] else {
                    if let error {
                        debugLog("rectangle detection failed: \(error.localizedDescription)")
                    }
                    continuation.resume(returning: false)
                    return
                }
                continuation.resume(returning: !results.isEmpty)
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
                continuation.resume(returning: false)
            }
        }
    }

    private static func countTextRegions(in cgImage: CGImage) async -> Int {
        await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                guard error == nil, let results = request.results as? [VNRecognizedTextObservation] else {
                    if let error {
                        debugLog("text density detection failed: \(error.localizedDescription)")
                    }
                    continuation.resume(returning: 0)
                    return
                }
                let count = results.filter { ($0.topCandidates(1).first?.confidence ?? 0) > 0.3 }.count
                continuation.resume(returning: count)
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                debugLog("Vision text request failed: \(error.localizedDescription)")
                continuation.resume(returning: 0)
            }
        }
    }

    private static func debugLog(_ message: String) {
        #if DEBUG
        print("[ScreenPhotoDetector] \(message)")
        #endif
    }
}
