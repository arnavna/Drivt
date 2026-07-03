import Foundation
import UIKit
import Supabase
import Functions

/// Recognizes a car's identity (make/model/color, optionally year/trim) by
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
    }

    /// Recognition doesn't need full resolution — downscaling keeps the
    /// request small and fast.
    private static let maxDimension: CGFloat = 1024

    /// Calls `recognize-car` with `image` inlined as a base64 data URL —
    /// this is the user's cropped selection of just the car (or the full,
    /// plate-blurred photo if they skipped cropping), never uploaded to
    /// storage first. Sending only the car region, not the whole scene,
    /// both improves recognition accuracy and keeps the AI from being
    /// confused by other vehicles in frame. Throws on any failure — the
    /// caller falls back to a blank, manually-editable form rather than a
    /// guessed result.
    func recognize(image: UIImage) async throws -> CarRecognitionResult {
        guard let dataURL = Self.dataURL(for: image) else {
            throw RecognitionError.imageEncodingFailed
        }

        let data: Data = try await supabase.functions.invoke(
            "recognize-car",
            options: .init(body: RecognizeRequest(imageUrl: dataURL))
        )
        return try JSONDecoder().decode(CarRecognitionResult.self, from: data)
    }

    private static func dataURL(for image: UIImage) -> String? {
        let scaled = resized(image, maxDimension: maxDimension)
        guard let jpegData = scaled.jpegData(compressionQuality: 0.7) else { return nil }
        return "data:image/jpeg;base64,\(jpegData.base64EncodedString())"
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

    /// Simple normalized string compare — deliberately not overcomplicated.
    /// True only when the AI was confident (>= highConfidenceThreshold)
    /// *and* the user's manual make/model clearly don't match its guess.
    /// Year/trim edits never conflict, and small model-name differences at
    /// lower confidence are never flagged. See `requiredRetakeReason`,
    /// which uses this to decide whether an "impossible" edit should block
    /// posting outright.
    static func conflicts(aiResult: CarRecognitionResult, userMake: String, userModel: String) -> Bool {
        guard aiResult.confidence >= CarRecognitionResult.highConfidenceThreshold else { return false }
        return normalize(userMake) != normalize(aiResult.make)
            || normalize(userModel) != normalize(aiResult.model)
    }

    /// Why (if at all) the current photo + fields can't be posted for
    /// points and need a fresh photo instead. `nil` means postable as-is
    /// (may still be points-ineligible for other reasons — see
    /// `CarRecognitionResult.earnsPointsAsIs` — without requiring a
    /// retake).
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

    private static func normalize(_ text: String) -> String {
        text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
