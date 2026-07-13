import UIKit
import Vision
import CoreImage
import Combine

/// Best-effort license-plate blur, run before any spot photo is uploaded.
///
/// Uses Vision's text detector as a proxy for plate detection (most plates
/// are short, high-contrast, wider-than-tall text) and blurs those regions.
/// This is intentionally best-effort: if Vision finds nothing or any step
/// fails, it returns the original image untouched rather than blocking the
/// spotting flow.
///
/// TODO: replace the text-region heuristic with a dedicated plate detector
/// (e.g. a small on-device CoreML model) once one exists — text detection
/// is a reasonable proxy but will miss unusual fonts/angles and can
/// occasionally blur other short signage in frame.
enum LicensePlateBlurService {

    /// Always returns *some* image (never throws), so the camera flow can
    /// never get stuck on this step. Callers should treat the result as
    /// "processed" and never upload the pre-blur original — see
    /// `SpotService`, which only ever holds this output in memory.
    static func blurLicensePlateIfPossible(_ image: UIImage) async -> UIImage {
        guard let cgImage = image.cgImage else { return image }

        let regions = await plateLikeRegions(in: cgImage)
        debugLog("blurring \(regions.count) region(s)")
        guard !regions.isEmpty else { return image }

        guard let blurred = applyBlur(to: cgImage, in: regions) else { return image }
        return UIImage(cgImage: blurred, scale: image.scale, orientation: image.imageOrientation)
    }

    private struct TextCandidate {
        let box: CGRect // normalized 0...1, bottom-left origin
        let text: String
        let confidence: Float
    }

    /// Every text observation Vision found, above a low confidence bar —
    /// no length/aspect filtering yet, that happens after merging (see
    /// `mergeAdjacentCandidates`) since a real plate often isn't read back
    /// as a single observation.
    private static func recognizedTextCandidates(in cgImage: CGImage) async -> [TextCandidate] {
        await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                guard error == nil,
                      let results = request.results as? [VNRecognizedTextObservation] else {
                    if let error {
                        debugLog("text detection failed: \(error.localizedDescription)")
                    }
                    continuation.resume(returning: [])
                    return
                }

                let candidates = results.compactMap { observation -> TextCandidate? in
                    guard let candidate = observation.topCandidates(1).first else { return nil }
                    let text = candidate.string.trimmingCharacters(in: .whitespaces)
                    guard !text.isEmpty, candidate.confidence > 0.3 else { return nil }
                    return TextCandidate(box: observation.boundingBox, text: text, confidence: candidate.confidence)
                }
                continuation.resume(returning: candidates)
            }
            // `.accurate` finds small/angled text (like a plate several
            // car-lengths away) far more reliably than `.fast`, which is
            // tuned for large, straight-on text. This runs once per photo,
            // not in a hot loop, so the extra latency is worth it for a
            // privacy step that was silently missing plates.
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                debugLog("Vision request failed: \(error.localizedDescription)")
                continuation.resume(returning: [])
            }
        }
    }

    /// A real plate (e.g. "ABC 1234") is frequently read back as two or
    /// more separate observations ("ABC", "1234") because Vision groups
    /// text by visual word, not by "this is one plate" — each fragment
    /// alone is too short to pass the plate-length filter below, so a real
    /// plate could slip through entirely unblurred. This merges same-line,
    /// horizontally-adjacent observations into one candidate region before
    /// that filter runs.
    private static func mergeAdjacentCandidates(_ candidates: [TextCandidate]) -> [TextCandidate] {
        let sorted = candidates.sorted { $0.box.minX < $1.box.minX }
        var merged: [TextCandidate] = []

        for candidate in sorted {
            guard let last = merged.last, canMerge(last, candidate) else {
                merged.append(candidate)
                continue
            }
            merged[merged.count - 1] = TextCandidate(
                box: last.box.union(candidate.box),
                text: "\(last.text) \(candidate.text)",
                confidence: min(last.confidence, candidate.confidence)
            )
        }
        return merged
    }

    /// Same line (box centers within half a box-height of each other) and
    /// close together horizontally (gap under 1.5x the average box
    /// height) — loose enough to bridge a plate's word-gap, tight enough
    /// not to merge unrelated text elsewhere in the photo.
    private static func canMerge(_ a: TextCandidate, _ b: TextCandidate) -> Bool {
        let averageHeight = (a.box.height + b.box.height) / 2
        guard averageHeight > 0 else { return false }

        let verticalGap = abs(a.box.midY - b.box.midY)
        guard verticalGap < averageHeight * 0.6 else { return false }

        let horizontalGap = b.box.minX - a.box.maxX
        return horizontalGap < averageHeight * 1.5
    }

    /// Vision text regions (normalized 0...1, bottom-left origin — same
    /// convention Core Image uses, so no flip is needed later) that look
    /// plate-like: short, wider than tall. This is a heuristic, not a real
    /// plate detector — it has no notion of "that's a badge/model
    /// lettering, not a plate," so any short, wide text anywhere in frame
    /// (including on the car itself) qualifies. The DEBUG log below exists
    /// specifically to catch that: it prints every merged candidate and
    /// whether it tripped each gate, so a spot that got misidentified
    /// after a same-photo-worked-raw-but-failed-in-app comparison can be
    /// checked for a false-positive blur over a badge/grille/lettering.
    private static func plateLikeRegions(in cgImage: CGImage) async -> [CGRect] {
        let candidates = await recognizedTextCandidates(in: cgImage)
        let merged = mergeAdjacentCandidates(candidates)

        return merged.compactMap { candidate -> CGRect? in
            let compactText = candidate.text.replacingOccurrences(of: " ", with: "")
            let aspect = candidate.box.width / max(candidate.box.height, 0.001)

            let passesLength = (4...10).contains(compactText.count) // plate-length text
            let passesAspect = aspect > 1.3 // wider than tall, like a plate
            let willBlur = passesLength && passesAspect

            debugLog(
                "candidate text=\"\(candidate.text)\" confidence=\(String(format: "%.2f", candidate.confidence))" +
                " length=\(compactText.count) aspect=\(String(format: "%.2f", aspect)) box=\(candidate.box)" +
                " → \(willBlur ? "BLURRED" : "skipped (length=\(passesLength) aspect=\(passesAspect))")"
            )

            return willBlur ? candidate.box : nil
        }
    }

    private static func debugLog(_ message: String) {
        #if DEBUG
        print("[LicensePlateBlurService] \(message)")
        #endif
    }

    private static func applyBlur(to cgImage: CGImage, in normalizedRegions: [CGRect]) -> CGImage? {
        let ciImage = CIImage(cgImage: cgImage)
        let context = CIContext()
        let imageSize = ciImage.extent.size

        guard let blurFilter = CIFilter(name: "CIGaussianBlur") else { return nil }
        blurFilter.setValue(ciImage, forKey: kCIInputImageKey)
        blurFilter.setValue(24, forKey: kCIInputRadiusKey)
        guard let blurredOutput = blurFilter.outputImage else { return nil }
        let blurredImage = blurredOutput.cropped(to: ciImage.extent)

        var composited = ciImage
        for normalized in normalizedRegions {
            let rect = CGRect(
                x: normalized.minX * imageSize.width,
                y: normalized.minY * imageSize.height,
                width: normalized.width * imageSize.width,
                height: normalized.height * imageSize.height
            ).insetBy(dx: -6, dy: -6) // small padding around the detected text

            let patch = blurredImage.cropped(to: rect)
            composited = patch.composited(over: composited)
        }

        return context.createCGImage(composited, from: ciImage.extent)
    }
}
