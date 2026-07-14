import UIKit
import Accelerate

/// On-device frequency-domain heuristic for "this photo shows a screen's
/// pixel grid" — independent of, and complementary to, `ScreenPhotoDetector`'s
/// rectangle/text signals. A real car's paint, chrome, and glass don't
/// produce this signature; a camera sensor sampling a screen's own pixel
/// grid does, via the classic moiré interference between the two grids.
///
/// Runs on a fixed-size grayscale downsample of the analysis region (a
/// detected screen-like rectangle if one exists, otherwise a center crop
/// of the whole photo) and looks at the *shape* of its 2D power spectrum:
/// a real photographed scene's spectrum falls off smoothly across
/// frequencies (natural images are well known to be close to a 1/f power
/// law); a moiré/pixel-grid pattern instead concentrates a large share of
/// its energy into a handful of sharp, localized peaks. That
/// concentration — not "peaks exist" or "peaks are symmetric" — is the
/// signal. (A real-valued image's FFT is *always* Hermitian-symmetric, so
/// peak symmetry by itself is never diagnostic — every image has it.)
///
/// SHADOW MODE: not wired into `ScreenPhotoDetector`'s combined score yet.
/// Hand-written Accelerate/vDSP FFT code is easy to get subtly wrong
/// (packing format, axis conventions, off-by-one buffer sizing) in ways
/// that only show up at runtime, and none of this could be compiled or
/// run against a real screen photo during development (see CLAUDE.md's
/// build restriction — this file has never been built). `logOnlyScore`
/// is meant to be exercised and its console output compared against known
/// screen vs. real photos — and to confirm it doesn't crash — before
/// `peakConcentrationScore` is ever folded into a real weight in
/// `ScreenPhotoDetector`.
enum MoireDetector {
    /// Analysis resolution — must be a power of two for `vDSP`'s FFT. 256
    /// balances catching pixel-grid-scale frequencies against keeping the
    /// FFT (and the peak scan after it) cheap enough to run per-capture
    /// on-device.
    private static let analysisSize = 256
    private static let log2Size: vDSP_Length = 8 // log2(256)

    /// Radius (in bins) around DC, and half-width around the exact
    /// horizontal/vertical axes, excluded before scoring — natural
    /// low-frequency image content and ordinary axis-aligned edges
    /// (including JPEG block artifacts) live here and aren't
    /// moiré-specific; leaving them in would swamp the peak-concentration
    /// signal with structure that has nothing to do with a screen.
    private static let dcExclusionRadius = 8
    private static let axisExclusionWidth = 2

    /// Fraction of unmasked AC bins treated as "peaks" when ranking by
    /// magnitude — the top slice's share of total unmasked energy is the
    /// actual score.
    private static let peakFraction = 0.02

    struct Result {
        /// 0...1 — how concentrated the spectrum's energy is in a small
        /// number of peaks, after masking DC and the axis cross. Higher
        /// means more moiré-like. Not yet calibrated against real photos
        /// — see the type doc comment on shadow mode.
        let peakConcentrationScore: Double
        let regionSource: String
    }

    /// `rectangle`, if provided, is the normalized (Vision-space,
    /// bottom-left origin) bounding box of a screen-like rectangle already
    /// found elsewhere (see `ScreenPhotoDetector`) — analyzing just that
    /// region avoids diluting the signal with whatever's outside the
    /// candidate screen. `nil` falls back to a center 60% crop of the
    /// whole photo.
    static func analyze(_ image: UIImage, rectangle: CGRect?) -> Result? {
        guard let cgImage = image.cgImage else { return nil }
        let regionSource = rectangle != nil ? "detected rectangle" : "center crop (no rectangle)"

        guard let grayscale = grayscalePixels(from: cgImage, croppingTo: rectangle, size: analysisSize) else {
            return nil
        }
        guard let spectrum = powerSpectrum(of: grayscale, size: analysisSize) else {
            return nil
        }

        let score = peakConcentration(of: spectrum, size: analysisSize)
        return Result(peakConcentrationScore: score, regionSource: regionSource)
    }

    /// Shadow-mode entry point — computes and logs the result without
    /// returning anything, so a call site can't accidentally start
    /// depending on this for real behavior before it's validated.
    static func logOnlyScore(for image: UIImage, rectangle: CGRect?) {
        #if DEBUG
        guard let result = analyze(image, rectangle: rectangle) else {
            print("[MoireDetector] analysis failed (no cgImage, crop, or FFT setup failure)")
            return
        }
        print(
            "[MoireDetector] peakConcentrationScore=\(String(format: "%.3f", result.peakConcentrationScore))" +
            " region=\(result.regionSource) (shadow mode — not counted toward isLikelyScreenPhoto)"
        )
        #endif
    }

    // MARK: - Preprocessing

    /// Renders `cgImage` (optionally cropped to `rect`, a normalized
    /// Vision-space bounding box) into a `size`x`size` grayscale buffer,
    /// normalized to 0...1.
    private static func grayscalePixels(from cgImage: CGImage, croppingTo rect: CGRect?, size: Int) -> [Float]? {
        let width = CGFloat(cgImage.width)
        let height = CGFloat(cgImage.height)

        let pixelRect: CGRect
        if let rect {
            // Vision's normalized rect has a bottom-left origin; CGImage
            // cropping needs top-left — flip Y before converting to pixels.
            pixelRect = CGRect(
                x: rect.minX * width,
                y: (1 - rect.maxY) * height,
                width: rect.width * width,
                height: rect.height * height
            ).integral
        } else {
            pixelRect = CGRect(x: width * 0.2, y: height * 0.2, width: width * 0.6, height: height * 0.6).integral
        }
        guard pixelRect.width > 1, pixelRect.height > 1, let cropped = cgImage.cropping(to: pixelRect) else {
            return nil
        }

        var pixels = [UInt8](repeating: 0, count: size * size)
        let colorSpace = CGColorSpaceCreateDeviceGray()
        guard let context = CGContext(
            data: &pixels,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            return nil
        }
        context.interpolationQuality = .high
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: size, height: size))

        return pixels.map { Float($0) / 255.0 }
    }

    // MARK: - FFT

    /// Real-input 2D power spectrum via `vDSP`'s packed-real FFT
    /// (`vDSP_fft2d_zrip`). Follows Apple's standard packed-real-FFT idiom:
    /// reinterpret the flat real buffer as half as many complex pairs via
    /// `vDSP_ctoz`, transform in place, then take the magnitude-squared of
    /// each resulting bin. Output is `size` rows × `size/2` packed
    /// columns (real FFT symmetry means the other half carries no extra
    /// information) — every caller here already expects that shape.
    private static func powerSpectrum(of pixels: [Float], size: Int) -> [Float]? {
        guard let setup = vDSP_create_fftsetup(log2Size, FFTRadix(kFFTRadix2)) else { return nil }
        defer { vDSP_destroy_fftsetup(setup) }

        let halfSize = size / 2
        var realp = [Float](repeating: 0, count: size * halfSize)
        var imagp = [Float](repeating: 0, count: size * halfSize)
        var power = [Float](repeating: 0, count: size * halfSize)

        realp.withUnsafeMutableBufferPointer { realPtr in
            imagp.withUnsafeMutableBufferPointer { imagPtr in
                var splitComplex = DSPSplitComplex(realp: realPtr.baseAddress!, imagp: imagPtr.baseAddress!)

                pixels.withUnsafeBufferPointer { pixelPtr in
                    pixelPtr.baseAddress!.withMemoryRebound(to: DSPComplex.self, capacity: size * halfSize) { complexPtr in
                        vDSP_ctoz(complexPtr, 2, &splitComplex, 1, vDSP_Length(size * halfSize))
                    }
                }

                vDSP_fft2d_zrip(setup, &splitComplex, 1, 0, log2Size, log2Size, FFTDirection(kFFTDirection_Forward))
                vDSP_zvmags(&splitComplex, 1, &power, 1, vDSP_Length(size * halfSize))
            }
        }

        return power
    }

    // MARK: - Scoring

    /// Fraction of unmasked AC energy held by the top `peakFraction` of
    /// unmasked bins — the actual moiré-concentration signal. `power` is
    /// laid out as `size` rows of `size/2` packed columns (see
    /// `powerSpectrum`); the DC/low-frequency corner and the axis-aligned
    /// rows/columns are excluded before ranking, per the type doc comment
    /// on why those aren't moiré-specific.
    private static func peakConcentration(of power: [Float], size: Int) -> Double {
        let halfSize = size / 2
        var unmasked: [Float] = []
        unmasked.reserveCapacity(size * halfSize)

        for y in 0..<size {
            for x in 0..<halfSize {
                if x < dcExclusionRadius && (y < dcExclusionRadius || y > size - dcExclusionRadius) { continue }
                if x < axisExclusionWidth { continue }
                if y < axisExclusionWidth || y > size - axisExclusionWidth { continue }
                unmasked.append(power[y * halfSize + x])
            }
        }
        guard !unmasked.isEmpty else { return 0 }

        let total = unmasked.reduce(0, +)
        guard total > 0 else { return 0 }

        let sorted = unmasked.sorted(by: >)
        let peakCount = max(1, Int(Double(sorted.count) * peakFraction))
        let peakEnergy = sorted.prefix(peakCount).reduce(0, +)

        return Double(peakEnergy / total)
    }
}
