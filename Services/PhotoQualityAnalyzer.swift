import UIKit

/// On-device photo quality score (sharpness + exposure), computed from the
/// original captured photo before any network call or detail-level
/// decision. Replaces the AI's self-reported `imageQualityScore` — having
/// the vision model judge a photo's own quality using a version of itself
/// already degraded by a cheap `.low`-detail pass was a feedback loop (a
/// blurry-by-design downsample could read as "low quality" even for a
/// genuinely sharp photo), not a real signal. Scoring locally, on the
/// full-resolution original, breaks that loop and costs nothing.
enum PhotoQualityAnalyzer {
    /// Longest side the analysis bitmap is downscaled to before scoring —
    /// blur/exposure signals don't need full resolution, and a small
    /// bitmap keeps the manual convolution below cheap.
    private static let analysisDimension: CGFloat = 300

    /// 0...1 blended sharpness/exposure score, weighted toward sharpness
    /// since a blurry photo can't be rescued by good lighting but a dim
    /// photo can still be identifiable. Defaults to 1.0 (the "trust it,
    /// don't penalize" reading) if the image can't be analyzed at all —
    /// errs toward the safer/more expensive path rather than silently
    /// under-scoring a photo that may have been fine.
    static func score(for image: UIImage) -> Double {
        guard let bitmap = grayscaleBitmap(from: image) else { return 1.0 }
        return min(1, max(0, 0.65 * sharpnessScore(bitmap) + 0.35 * exposureScore(bitmap)))
    }

    // MARK: - Grayscale extraction

    private struct GrayscaleBitmap {
        let bytes: [UInt8]
        let width: Int
        let height: Int
    }

    private static func grayscaleBitmap(from image: UIImage) -> GrayscaleBitmap? {
        guard let cgImage = image.cgImage else { return nil }

        let longestSide = max(CGFloat(cgImage.width), CGFloat(cgImage.height))
        let scale = min(1, analysisDimension / longestSide)
        let width = max(1, Int(CGFloat(cgImage.width) * scale))
        let height = max(1, Int(CGFloat(cgImage.height) * scale))

        var bytes = [UInt8](repeating: 0, count: width * height)
        guard let context = CGContext(
            data: &bytes,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else { return nil }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return GrayscaleBitmap(bytes: bytes, width: width, height: height)
    }

    // MARK: - Sharpness (Laplacian variance — a standard blur-detection technique)

    private static func sharpnessScore(_ bitmap: GrayscaleBitmap) -> Double {
        let width = bitmap.width
        let height = bitmap.height
        guard width > 2, height > 2 else { return 1.0 }
        let bytes = bitmap.bytes

        var laplacianValues: [Double] = []
        laplacianValues.reserveCapacity((width - 2) * (height - 2))

        for y in 1..<(height - 1) {
            let row = y * width
            let rowAbove = row - width
            let rowBelow = row + width
            for x in 1..<(width - 1) {
                let center = Double(bytes[row + x])
                let up = Double(bytes[rowAbove + x])
                let down = Double(bytes[rowBelow + x])
                let left = Double(bytes[row + x - 1])
                let right = Double(bytes[row + x + 1])
                laplacianValues.append(up + down + left + right - 4 * center)
            }
        }
        guard !laplacianValues.isEmpty else { return 1.0 }

        let mean = laplacianValues.reduce(0, +) / Double(laplacianValues.count)
        let variance = laplacianValues.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(laplacianValues.count)

        // Empirical thresholds for an 8-bit grayscale bitmap downscaled to
        // ~300px on its longest side: variance below ~15 reads as visibly
        // blurry, above ~120 reads as clearly sharp. Deliberately rough —
        // tune against real spot photos once this score is visible in logs.
        return min(1, max(0, (variance - 15) / (120 - 15)))
    }

    // MARK: - Exposure (mean brightness, penalized at both extremes)

    private static func exposureScore(_ bitmap: GrayscaleBitmap) -> Double {
        guard !bitmap.bytes.isEmpty else { return 1.0 }
        let mean = bitmap.bytes.reduce(0.0) { $0 + Double($1) } / Double(bitmap.bytes.count)

        // A well-exposed midrange is roughly 60...200 out of 255; score
        // falls off linearly toward near-black/near-white.
        switch mean {
        case 60...200:
            return 1.0
        case ..<60:
            return max(0, mean / 60)
        default:
            return max(0, (255 - mean) / 55)
        }
    }
}
