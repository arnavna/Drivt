import Foundation
import CryptoKit
import Supabase
import Combine

/// Caches `recognize-car` results by a hash of the exact (compressed)
/// image bytes sent for analysis, so a byte-identical image (a retry, a
/// pull-to-refresh re-trigger, an accidental duplicate upload) reuses the
/// prior result instead of paying for another vision API call.
///
/// Deliberately global/cross-user: an image hash isn't owner-specific, and
/// sharing cache hits across users only raises the hit rate. No image
/// bytes or user identifier are stored — just the hash, the parsed
/// result, and lightweight cost-visibility metadata.
struct RecognitionCacheService {
    private struct CacheRow: Decodable {
        let recognitionJSON: CarRecognitionResult

        enum CodingKeys: String, CodingKey {
            case recognitionJSON = "recognition_json"
        }
    }

    private struct NewCacheRow: Encodable {
        let image_hash: String
        let recognition_json: CarRecognitionResult
        let model_used: String?
        let detail_level: String?
        let compressed_image_size: Int?
        let token_usage: Int?
        let estimated_cost: Double?
    }

    /// SHA-256 hex digest of the exact bytes sent to the vision API — the
    /// same photo, compressed the same way, always hashes identically.
    static func hash(for imageData: Data) -> String {
        SHA256.hash(data: imageData).map { String(format: "%02x", $0) }.joined()
    }

    /// `nil` on a cache miss *or* any lookup failure — caching is a cost
    /// optimization, never a hard dependency, so callers should fall back
    /// to a live recognition call either way.
    func cachedResult(forHash hash: String) async throws -> CarRecognitionResult? {
        let rows: [CacheRow] = try await supabase
            .from("recognition_cache")
            .select("recognition_json")
            .eq("image_hash", value: hash)
            .limit(1)
            .execute()
            .value
        return rows.first?.recognitionJSON
    }

    /// Best-effort write — never throws. If two clients race on the same
    /// hash, the table's unique constraint on `image_hash` rejects the
    /// second insert, which is fine: the cache already has this result.
    func store(
        hash: String,
        result: CarRecognitionResult,
        modelUsed: String?,
        detailLevel: String?,
        compressedImageSize: Int?,
        tokenUsage: Int?
    ) async {
        let estimatedCost = tokenUsage.map { Double($0) * RecognitionConfig.approximateCostPerToken }
        let row = NewCacheRow(
            image_hash: hash,
            recognition_json: result,
            model_used: modelUsed,
            detail_level: detailLevel,
            compressed_image_size: compressedImageSize,
            token_usage: tokenUsage,
            estimated_cost: estimatedCost
        )
        try? await supabase
            .from("recognition_cache")
            .insert(row)
            .execute()
    }
}
