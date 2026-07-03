import Foundation

/// Recognizes a car's identity (make/model/color, optionally year/trim) by
/// calling the `recognize-car` Supabase Edge Function, which holds the
/// OpenAI key server-side. No API key ever lives on-device — RLS/keys, not
/// client secrecy, protect this app's data, and the OpenAI key must never
/// appear in the app.
///
/// The AI only identifies the car. It never returns specs, history, fun
/// facts, or any other car info — that's out of scope by design.
struct CarRecognitionService {
    enum RecognitionError: LocalizedError {
        case emptyImageURL

        var errorDescription: String? {
            switch self {
            case .emptyImageURL:
                return "Couldn't recognize the car — no photo to analyze."
            }
        }
    }

    private struct RecognizeRequest: Encodable {
        let imageUrl: String
    }

    /// Calls `recognize-car` with the already-uploaded (plate-blurred)
    /// photo's public URL. Throws on any failure — the caller falls back to
    /// a blank, manually-editable form rather than a guessed result.
    func recognize(imageUrl: String) async throws -> CarRecognitionResult {
        let trimmedURL = imageUrl.trimmingCharacters(in: .whitespaces)
        guard !trimmedURL.isEmpty else { throw RecognitionError.emptyImageURL }

        let data: Data = try await supabase.functions.invoke(
            "recognize-car",
            options: .init(body: RecognizeRequest(imageUrl: trimmedURL))
        )
        return try JSONDecoder().decode(CarRecognitionResult.self, from: data)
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
}
