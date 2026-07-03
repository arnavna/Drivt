import Foundation
import UIKit

/// Recognizes a likely year/make/model from a spotted-car photo.
///
/// No API key ever lives on-device — this is meant to call a Supabase Edge
/// Function that holds the OpenAI key server-side. No such function is
/// deployed yet (see TODO), so `recognize` currently returns a clearly
/// mock, low-confidence result so the composer's AI-guess UI is fully
/// exercisable without blocking on backend work.
struct CarRecognitionService {

    /// TODO: point this at a real Supabase Edge Function once deployed:
    ///   1. Send the (already plate-blurred) photo — upload first and pass
    ///      the URL, or send image bytes as base64 in the function body.
    ///   2. The Edge Function calls OpenAI's Vision API with a
    ///      structured-output prompt asking for { year, make, model,
    ///      confidence, alternatives, explanation }.
    ///   3. Replace the body below with:
    ///      `try await supabase.functions.invoke("recognize-car", options: .init(body: ...))`
    ///      decoded into `CarRecognitionResult`.
    /// Never call OpenAI directly from the app — the API key must stay
    /// server-side; RLS/keys, not client secrecy, protect this app's data.
    func recognize(_ image: UIImage) async -> CarRecognitionResult? {
        Self.mockResults.randomElement()
    }

    /// Simple normalized string compare — deliberately not overcomplicated.
    /// True only when the AI was confident (>= highConfidenceThreshold)
    /// *and* the user's manual make/model clearly don't match its guess.
    /// Year/trim edits never conflict.
    static func conflicts(aiResult: CarRecognitionResult, userMake: String, userModel: String) -> Bool {
        guard aiResult.confidence >= CarRecognitionResult.highConfidenceThreshold else { return false }
        return normalize(userMake) != normalize(aiResult.make)
            || normalize(userModel) != normalize(aiResult.model)
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // Deliberately kept at moderate/low confidence (< highConfidenceThreshold)
    // so the stub never triggers the conflict-block path on its own.
    private static let mockResults: [CarRecognitionResult] = [
        CarRecognitionResult(year: 2020, make: "Subaru", model: "WRX", confidence: 0.62,
                              explanation: "Mock recognition — no Edge Function deployed yet."),
        CarRecognitionResult(year: 2019, make: "Honda", model: "Civic Si", confidence: 0.58,
                              explanation: "Mock recognition — no Edge Function deployed yet."),
        CarRecognitionResult(year: 2018, make: "BMW", model: "M3", confidence: 0.55,
                              explanation: "Mock recognition — no Edge Function deployed yet."),
    ]
}
