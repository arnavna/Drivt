import Foundation
import CryptoKit
import Supabase
import Combine

/// Caches `recognize-car` results by a key derived from the exact
/// (compressed) image bytes sent for analysis, so a byte-identical
/// request (a retry, a pull-to-refresh re-trigger, an accidental
/// duplicate upload) reuses the prior result instead of paying for
/// another vision API call.
///
/// The lookup/store key callers pass here (see `CarRecognitionService`)
/// is the image hash *composited with* the request's `detail`/
/// `includeTrim` — not the bare image hash. `CameraSpottingViewModel`'s
/// second-pass escalation deliberately re-recognizes the exact same image
/// bytes with different settings (higher detail, trim requested) to get a
/// better-informed result; a bare image-hash key would make that second
/// pass cache-hit the first pass's result and never actually re-query
/// OpenAI. Same-settings retries of the same image still hit the cache as
/// intended — only settings changes miss.
///
/// Deliberately global/cross-user: this key isn't owner-specific, and
/// sharing cache hits across users only raises the hit rate. No image
/// bytes or user identifier are stored — just the key, the parsed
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
    /// to a live recognition call either way. `hash` is the caller's
    /// composite key (image hash + detail + includeTrim), not a bare
    /// image hash — see the type doc comment.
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
    /// key, the table's unique constraint on `image_hash` rejects the
    /// second insert, which is fine: the cache already has this result.
    /// `hash` is the caller's composite key, same as `cachedResult`.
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
