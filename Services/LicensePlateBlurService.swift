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

    /// Vision text regions (normalized 0...1, bottom-left origin — same
    /// convention Core Image uses, so no flip is needed later) that look
    /// plate-like: short, reasonably confident, wider than tall. This is a
    /// heuristic, not a real plate detector — it has no notion of "that's
    /// a badge/model lettering, not a plate," so any short, wide,
    /// confidently-read text anywhere in frame (including on the car
    /// itself) qualifies. The DEBUG log below exists specifically to catch
    /// that: it prints every text region Vision found and whether it
    /// tripped each gate, so a spot that got misidentified after a
    /// same-photo-worked-raw-but-failed-in-app comparison can be checked
    /// for a false-positive blur over a badge/grille/lettering.
    private static func plateLikeRegions(in cgImage: CGImage) async -> [CGRect] {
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

                let regions = results.compactMap { observation -> CGRect? in
                    guard let candidate = observation.topCandidates(1).first else { return nil }

                    let text = candidate.string.trimmingCharacters(in: .whitespaces)
                    let box = observation.boundingBox
                    let aspect = box.width / max(box.height, 0.001)

                    let passesConfidence = candidate.confidence > 0.3
                    let passesLength = (4...9).contains(text.count) // plate-length text
                    let passesAspect = aspect > 1.3 // wider than tall, like a plate
                    let willBlur = passesConfidence && passesLength && passesAspect

                    debugLog(
                        "candidate text=\"\(text)\" confidence=\(String(format: "%.2f", candidate.confidence))" +
                        " length=\(text.count) aspect=\(String(format: "%.2f", aspect)) box=\(box)" +
                        " → \(willBlur ? "BLURRED" : "skipped (confidence=\(passesConfidence) length=\(passesLength) aspect=\(passesAspect))")"
                    )

                    guard willBlur else { return nil }
                    return box
                }
                continuation.resume(returning: regions)
            }
            request.recognitionLevel = .fast

            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            do {
                try handler.perform([request])
            } catch {
                debugLog("Vision request failed: \(error.localizedDescription)")
                continuation.resume(returning: [])
            }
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
