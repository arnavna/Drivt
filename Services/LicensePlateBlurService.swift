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
/// A plate at normal car-spotting distance (the whole car framed, not a
/// close-up of the plate) is often a genuinely small fraction of even a
/// full-resolution photo — small enough that Vision's default text-height
/// floor and full-frame analysis can simply never recognize it as text at
/// all, independent of the length/aspect filtering below. Two things here
/// specifically target that: an explicit, lower `minimumTextHeight` on
/// every pass, and a fallback second pass — upscaled, cropped to the
/// bottom of the frame where a bumper plate usually sits — that only runs
/// when the full-frame pass at native resolution finds nothing.
///
/// TODO: replace the text-region heuristic with a dedicated plate detector
/// (e.g. a small on-device CoreML model) once one exists — text detection
/// is a reasonable proxy but will miss unusual fonts/angles and can
/// occasionally blur other short signage in frame.
enum LicensePlateBlurService {

    /// Vision's own default minimum recognizable text height is tuned for
    /// "typical" text and is too conservative for a plate at spotting
    /// distance. Lowering this explicitly makes Vision attempt
    /// recognition on smaller text than it otherwise would, at some cost
    /// to processing time and (mildly) to noise — acceptable here since
    /// the length/aspect filter downstream still has to agree before
    /// anything gets blurred.
    private static let minimumTextHeight: Float = 0.015

    /// Bottom fraction of the frame (in normal upright viewing
    /// orientation) retried at higher resolution when the full-frame pass
    /// finds nothing plate-like — where a bumper-mounted plate typically
    /// falls for a normally-framed spotting photo. A fallback, not a
    /// replacement: an unusually framed photo where the plate falls
    /// outside this band just gets whatever the full-frame pass already
    /// found (nothing, in that case), rather than a wrong crop silently
    /// overriding a right one.
    private static let fallbackCropHeightFraction: CGFloat = 0.65
    /// Upscaling doesn't add real detail, but is a common practical trick
    /// for small-text OCR recall — it can nudge borderline-sized text over
    /// whatever internal size heuristics Vision's own candidate-proposal
    /// stage uses, even without adding true pixel information.
    private static let fallbackUpscaleFactor: CGFloat = 2.0

    /// Always returns *some* image (never throws), so the camera flow can
    /// never get stuck on this step. Callers should treat the result as
    /// "processed" and never upload the pre-blur original — see
    /// `SpotService`, which only ever holds this output in memory.
    static func blurLicensePlateIfPossible(_ image: UIImage) async -> UIImage {
        // A camera photo's pixel buffer is very often landscape with a
        // rotation tag (imageOrientation == .right for a normal vertical
        // phone photo) rather than pixels that are actually upright. Every
        // step below — Vision detection, the "wider than tall" plate-shape
        // filter, and blur compositing — was operating directly on that
        // raw, still-rotated buffer, with no orientation ever told to
        // Vision. A plate that's wide on screen is *tall* in that raw
        // buffer, so it was failing the aspect check even on the rare
        // occasion Vision detected it at all. Baking the orientation into
        // the pixels up front (once) makes every downstream step work in
        // the same, already-correct space no coordinate transform needed.
        let upright = normalizedUpright(image)
        guard let cgImage = upright.cgImage else { return image }

        let regions = await plateLikeRegions(in: cgImage)
        debugLog("blurring \(regions.count) region(s)")
        guard !regions.isEmpty else { return upright }

        guard let blurred = applyBlur(to: cgImage, in: regions) else { return upright }
        return UIImage(cgImage: blurred, scale: upright.scale, orientation: .up)
    }

    /// Redraws `image` so its pixel data matches what's actually displayed
    /// — i.e. `imageOrientation == .up` — at the same pixel density as the
    /// source (`format.scale = image.scale`, not the device's screen
    /// scale, so this never silently changes resolution). A no-op re-draw
    /// when the image is already upright, which is the common case for
    /// anything not fresh off the camera (e.g. a photo-library pick may
    /// already be `.up`).
    private static func normalizedUpright(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
    }

    private struct TextCandidate {
        let box: CGRect // normalized 0...1, bottom-left origin
        let text: String
        let confidence: Float
    }

    /// Every text observation Vision found in `cgImage`, above a low
    /// confidence bar — no length/aspect filtering yet, that happens after
    /// merging (see `mergeAdjacentCandidates`) since a real plate often
    /// isn't read back as a single observation. `cgImage` may be the full
    /// photo or a cropped/upscaled sub-region (see
    /// `plateLikeRegionsFromFallbackCrop`) — either way, the returned
    /// boxes are normalized to whatever image was actually passed in.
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
            // tuned for large, straight-on text. This runs once or twice
            // per photo, not in a hot loop, so the extra latency is worth
            // it for a privacy step that was silently missing plates.
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            request.minimumTextHeight = minimumTextHeight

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
    /// plate-like: short, wider than tall. Runs the full-frame pass at
    /// native resolution first; if that finds nothing, falls back to a
    /// cropped/upscaled retry (see `plateLikeRegionsFromFallbackCrop`)
    /// rather than giving up. This is a heuristic, not a real plate
    /// detector — it has no notion of "that's a badge/model lettering,
    /// not a plate," so any short, wide text anywhere in frame (including
    /// on the car itself) qualifies. The DEBUG log in
    /// `filterPlateLikeCandidates` exists specifically to catch that: it
    /// prints every merged candidate and whether it tripped each gate, so
    /// a spot that got misidentified can be checked for a false-positive
    /// blur over a badge/grille/lettering.
    private static func plateLikeRegions(in cgImage: CGImage) async -> [CGRect] {
        let candidates = await recognizedTextCandidates(in: cgImage)
        let merged = mergeAdjacentCandidates(candidates)
        let filtered = filterPlateLikeCandidates(merged)
        guard filtered.isEmpty else { return filtered }

        debugLog("no plate-like candidates at native scale — retrying upscaled lower-frame crop")
        return await plateLikeRegionsFromFallbackCrop(of: cgImage)
    }

    private static func filterPlateLikeCandidates(_ candidates: [TextCandidate]) -> [CGRect] {
        candidates.compactMap { candidate -> CGRect? in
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

    /// Retries recognition on the bottom `fallbackCropHeightFraction` of
    /// the frame, upscaled `fallbackUpscaleFactor`x. Maps results back
    /// into full-image-normalized (bottom-left origin) coordinates before
    /// returning, since `applyBlur` always works in that space — the crop
    /// spans the full width and the bottom `fallbackCropHeightFraction` of
    /// the original, which in bottom-left-origin normalized full-image
    /// terms is exactly y ∈ [0, fallbackCropHeightFraction], so mapping
    /// back is a straight rescale with no offset needed on either axis.
    private static func plateLikeRegionsFromFallbackCrop(of cgImage: CGImage) async -> [CGRect] {
        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)
        let cropPixelRect = CGRect(
            x: 0,
            y: height * (1 - fallbackCropHeightFraction),
            width: width,
            height: height * fallbackCropHeightFraction
        ).integral
        guard let cropped = cgImage.cropping(to: cropPixelRect) else { return [] }

        let upscaledSize = CGSize(
            width: CGFloat(cropped.width) * fallbackUpscaleFactor,
            height: CGFloat(cropped.height) * fallbackUpscaleFactor
        )
        guard let upscaled = upscale(cropped, to: upscaledSize) else { return [] }

        let candidates = await recognizedTextCandidates(in: upscaled)
        let merged = mergeAdjacentCandidates(candidates)
        let localRegions = filterPlateLikeCandidates(merged)

        return localRegions.map { local in
            CGRect(
                x: local.minX,
                y: local.minY * fallbackCropHeightFraction,
                width: local.width,
                height: local.height * fallbackCropHeightFraction
            )
        }
    }

    private static func upscale(_ cgImage: CGImage, to size: CGSize) -> CGImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        let colorSpace = cgImage.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: Int(size.width),
            height: Int(size.height),
            bitsPerComponent: cgImage.bitsPerComponent,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: cgImage.bitmapInfo.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        context.draw(cgImage, in: CGRect(origin: .zero, size: size))
        return context.makeImage()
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
