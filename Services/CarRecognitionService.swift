import Foundation
import UIKit
import Supabase
import Functions

/// Recognizes a car's identity (make/model/color, optionally year) by
/// calling the `recognize-car` Supabase Edge Function, which holds the
/// OpenAI key server-side. No API key ever lives on-device — RLS/keys, not
/// client secrecy, protect this app's data, and the OpenAI key must never
/// appear in the app.
///
/// The AI only identifies the car and classifies whether it's a real
/// full-size vehicle (see `SpotVerificationStatus`) — it never returns
/// specs, history, fun facts, or any other car info, that's out of scope
/// by design.
struct CarRecognitionService {
    /// Mirrors the edge function's `image_url.detail` — "low" is a flat,
    /// cheap cost regardless of image resolution (OpenAI downsamples to a
    /// fixed 512×512/~85 tokens internally); "high" costs several times
    /// more but actually gives the model enough detail to distinguish
    /// similar makes/models. See `RecognitionConfig.firstPassDetail`.
    enum DetailLevel: String {
        case low
        case high
    }

    enum RecognitionError: LocalizedError {
        case imageEncodingFailed

        var errorDescription: String? {
            switch self {
            case .imageEncodingFailed:
                return "Couldn't recognize the car — no photo to analyze."
            }
        }
    }

    private struct RecognizeRequest: Encodable {
        let imageUrl: String
        let contextImageUrl: String?
        let detail: String
    }

    /// The extra fields `recognize-car` adds to its response purely for
    /// client-side cost logging/caching — decoded separately from
    /// `CarRecognitionResult`, which ignores them.
    private struct RecognitionMeta: Decodable {
        let modelUsed: String?
        let tokenUsage: Int?
    }

    private let cacheService = RecognitionCacheService()

    /// Calls `recognize-car` with `image` inlined as a base64 data URL —
    /// this is the user's cropped selection of just the car (or the full,
    /// plate-blurred photo if they skipped cropping), never uploaded to
    /// storage first. Checks the recognition cache first (see
    /// `RecognitionCacheService`) so a byte-identical image never pays for
    /// a second vision API call. Throws on any failure — the caller falls
    /// back to a blank, manually-editable form rather than a guessed
    /// result.
    ///
    /// `detail` has no implicit default tied to `RecognitionConfig` — the
    /// first pass passes `RecognitionConfig.firstPassDetail(for:)`
    /// (quality-gated per photo) explicitly, and a second pass passes
    /// `.high` explicitly (see `CameraSpottingViewModel`). Omitting it
    /// here falls back to `.high`, the safer/more expensive reading,
    /// rather than silently defaulting to cheap.
    ///
    /// `contextImage`, when provided, is the full uncropped photo `image`
    /// was cropped from — sent alongside it (always at cheap "low" detail,
    /// regardless of `detail`) so the edge function's anti-cheat judgment
    /// can use the wider scene (monitor bezel, glare, room lighting) that
    /// a tight crop strips out. A photo of a screen showing a real car can
    /// look completely genuine once cropped down to just the car — the
    /// giveaway lives in the context around it. Pass `nil` when the user
    /// didn't crop at all (crop == full photo already; nothing gained by
    /// sending the same image twice).
    func recognize(
        image: UIImage,
        contextImage: UIImage? = nil,
        detail: DetailLevel = .high
    ) async throws -> CarRecognitionResult {
        guard let jpegData = Self.compressedJPEG(for: image) else {
            throw RecognitionError.imageEncodingFailed
        }
        let contextJpegData = contextImage.flatMap(Self.compressedJPEG(for:))

        debugLog(
            "sending image size=\(Int(image.size.width))x\(Int(image.size.height))" +
            " compressedBytes=\(jpegData.count) detail=\(detail.rawValue)" +
            " hasContextImage=\(contextJpegData != nil)"
        )

        let imageHash = RecognitionCacheService.hash(for: jpegData)
        let contextHash = contextJpegData.map(RecognitionCacheService.hash(for:))
        // Composite with detail/contextHash, not just the crop's image
        // hash: a second pass deliberately re-calls recognize() on the
        // *same* crop bytes at a different detail level (see
        // CameraSpottingViewModel.runSecondPassIfWarranted) to get a
        // better-informed result. Keying purely on the crop's bytes made
        // that second pass a silent no-op — it always cache-hit the first
        // pass's (cheaper, low-detail) result instead of actually
        // re-querying OpenAI. Folding in the context image's hash the same
        // way keeps a context-aware and a context-less call on the same
        // crop from colliding too.
        let cacheKey = "\(imageHash):\(detail.rawValue):\(contextHash ?? "none")"
        if let cached = try? await cacheService.cachedResult(forHash: cacheKey) {
            debugLog("cache HIT hash=\(imageHash.prefix(12))… detail=\(detail.rawValue) size=\(jpegData.count)B")
            return cached
        }

        let dataURL = "data:image/jpeg;base64,\(jpegData.base64EncodedString())"
        let contextDataURL = contextJpegData.map { "data:image/jpeg;base64,\($0.base64EncodedString())" }
        let request = RecognizeRequest(
            imageUrl: dataURL, contextImageUrl: contextDataURL, detail: detail.rawValue
        )
        // Without an explicit `decode:` closure, Swift resolves this to
        // FunctionsClient's generic `invoke<T: Decodable>` overload with
        // T inferred as Data — which JSON-*decodes* the response into
        // Data (expects a base64-encoded JSON string, since that's how
        // JSONDecoder treats Data by default) instead of just handing
        // back the raw bytes. Our edge function returns a real JSON
        // object, so that decode always threw a type-mismatch ("the data
        // couldn't be read because it isn't in the correct format") —
        // every on-device recognition call failed here, before ever
        // reaching our own JSONDecoder call below. The identity closure
        // selects the other `invoke` overload, which returns the raw
        // response bytes untouched.
        let data: Data = try await supabase.functions.invoke(
            "recognize-car",
            options: .init(body: request)
        ) { data, _ in data }

        #if DEBUG
        if let rawJSON = String(data: data, encoding: .utf8) {
            print("[CarRecognitionService] raw response: \(rawJSON)")
        }
        #endif

        let result = try JSONDecoder().decode(CarRecognitionResult.self, from: data)
        let meta = try? JSONDecoder().decode(RecognitionMeta.self, from: data)

        debugLog(
            "cache MISS hash=\(imageHash.prefix(12))… size=\(jpegData.count)B detail=\(detail.rawValue)" +
            " model=\(meta?.modelUsed ?? "?") tokens=\(meta?.tokenUsage.map(String.init) ?? "?")"
        )
        debugLog(
            "parsed result: make=\(result.make) model=\(result.model) color=\(result.color)" +
            " confidence=\(result.confidence) status=\(result.verificationStatus.rawValue)" +
            " isRealFullSizeCar=\(result.isRealFullSizeCar) vehicleScaleConfidence=\(result.vehicleScaleConfidence)"
        )

        // Best-effort — a cache-write failure should never fail recognition itself.
        await cacheService.store(
            hash: cacheKey,
            result: result,
            modelUsed: meta?.modelUsed,
            detailLevel: detail.rawValue,
            compressedImageSize: jpegData.count,
            tokenUsage: meta?.tokenUsage
        )

        return result
    }

    private func debugLog(_ message: String) {
        #if DEBUG
        print("[CarRecognitionService] \(message)")
        #endif
    }

    private static func compressedJPEG(for image: UIImage) -> Data? {
        let scaled = resized(image, maxDimension: RecognitionConfig.imageAnalysisMaxDimension)
        // Re-drawing into a fresh JPEG (rather than just re-encoding the
        // original) also strips EXIF/location metadata that UIImage would
        // otherwise carry through.
        return scaled.jpegData(compressionQuality: RecognitionConfig.imageAnalysisJPEGQuality)
    }

    private static func resized(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let longestSide = max(image.size.width, image.size.height)
        guard longestSide > maxDimension else { return image }

        let scale = maxDimension / longestSide
        let newSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }

    /// True only when the AI was confident (>= highConfidenceThreshold)
    /// *and* the user's manual make/model are a genuinely different car
    /// from its guess — not just a qualifier added or dropped (see
    /// `isCompatibleEdit`). Year/trim edits never conflict either way.
    /// See `requiredRetakeReason`, which uses this to decide whether an
    /// "impossible" edit should block posting outright.
    static func conflicts(aiResult: CarRecognitionResult, userMake: String, userModel: String) -> Bool {
        guard aiResult.confidence >= CarRecognitionResult.highConfidenceThreshold else { return false }
        return !isCompatibleEdit(userMake: userMake, userModel: userModel, aiResult: aiResult)
    }

    /// Whether `userMake`/`userModel` are compatible with `aiResult`'s own
    /// guess — the same car with a qualifier added or dropped on either
    /// side (e.g. "RAV4" typed as "RAV4 Hybrid", or "RAV4 H" for "adds a
    /// hint of hybrid"; or a user typing just "Corvette" for an AI guess of
    /// "Corvette Stingray"), as opposed to an outright substitution
    /// ("Civic" typed over an AI guess of "Accord"). True when one side's
    /// word set is entirely contained in the other's — two genuinely
    /// different cars never share that containment relationship, since
    /// neither name is just a more/less specific version of the other.
    ///
    /// Unlike `conflicts`, this doesn't gate on AI confidence — callers
    /// that want "is this basically still the AI's car" for purposes other
    /// than the hard anti-cheat block (e.g. deciding which identity to
    /// re-match against the catalog at submit time, see
    /// `CameraSpottingViewModel.submit`) need that regardless of how
    /// confident the AI was.
    static func isCompatibleEdit(userMake: String, userModel: String, aiResult: CarRecognitionResult) -> Bool {
        isCompatible(userMake, aiResult.make) && isCompatible(userModel, aiResult.model)
    }

    private static func isCompatible(_ a: String, _ b: String) -> Bool {
        let tokensA = normalizedTokens(a)
        let tokensB = normalizedTokens(b)
        guard !tokensA.isEmpty, !tokensB.isEmpty else { return normalize(a) == normalize(b) }
        return tokensA.isSubset(of: tokensB) || tokensB.isSubset(of: tokensA)
    }

    /// Lowercased word tokens with punctuation/hyphens/spaces all treated
    /// as separators — e.g. "RAV4-Hybrid" and "rav4 hybrid" both tokenize
    /// to {"rav4", "hybrid"}. Not `private` — `CarDefinitionService` reuses
    /// this same tokenization for its own fuzzy catalog-match fallback, so
    /// both call sites agree on what counts as "the same word."
    static func normalizedTokens(_ text: String) -> Set<String> {
        // Diacritic folding happens on the whole string before the
        // per-character cleanup below, so e.g. "Huracán" tokenizes to
        // {"huracan"} — the same as the catalog's plain-ASCII "Huracan"
        // — instead of {"huracán"}, a set that would never equal or be a
        // subset of anything the catalog actually stores. See
        // `CarDefinitionService.normalize`'s doc comment for the full
        // reasoning (same fix, same underlying bug).
        let folded = text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        let cleaned = folded.map { $0.isLetter || $0.isNumber ? $0 : " " }
        return Set(String(cleaned).split(separator: " ").map(String.init))
    }

    /// Why (if at all) the current photo + fields can't be posted for
    /// points and need a fresh photo instead. `nil` means postable as-is
    /// (may still be points-ineligible for other reasons — e.g. confidence
    /// below the matched car's rarity-tier bar, see
    /// `CameraSpottingViewModel.effectiveVerificationStatus` — without
    /// requiring a retake).
    ///
    /// A "verified" AI result with a high-confidence make/model the user
    /// then edited to something clearly different (`conflicts`) is treated
    /// as an impossible mismatch — not just "no points" but a hard block,
    /// since posting it as-is would let a user claim any car for a photo
    /// of a different one. `toy_or_model`/`not_car` are always blocked
    /// regardless of what the user typed. `uncertain` is never blocked —
    /// the app should nudge toward a retake, not treat it as cheating.
    static func requiredRetakeReason(
        aiResult: CarRecognitionResult?, userMake: String, userModel: String
    ) -> String? {
        guard let aiResult else { return nil }

        switch aiResult.verificationStatus {
        case .toyOrModel:
            return "This looks like a toy, model, or image of a car rather than a real one."
        case .notCar:
            return "No real car was detected in this photo."
        case .verified:
            guard conflicts(aiResult: aiResult, userMake: userMake, userModel: userModel) else { return nil }
            return "The car you entered doesn't match what the photo shows."
        case .uncertain, .manual:
            return nil
        }
    }

    /// See `CarDefinitionService.normalize`'s doc comment — same fix, same
    /// reasoning: diacritic-insensitive so an accented AI guess and a
    /// plain-ASCII (or vice versa) user edit still compare equal.
    private static func normalize(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
