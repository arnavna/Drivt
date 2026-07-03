import SwiftUI

/// "AI guess" card — shows what CarRecognitionService thinks the spotted
/// car is, with a confidence indicator. The fields below this card (see
/// SpotComposerFields) are what actually gets submitted; this is just the
/// suggestion that prefilled them.
struct AIRecognitionCard: View {
    let result: CarRecognitionResult

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "sparkles")
                    .font(.caption)
                    .foregroundColor(AppColor.garageBlue)
                Text("AI guess")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppColor.textFaint)
                    .textCase(.uppercase)
                    .kerning(0.4)
                Spacer()
                confidenceBadge
            }

            Text(guessTitle)
                .font(.headline)
                .foregroundColor(AppColor.textMain)

            if let explanation = result.explanation {
                Text(explanation)
                    .font(.caption)
                    .foregroundColor(AppColor.textFaint)
            }
        }
        .padding(14)
        .background(AppColor.raised)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
    }

    private var guessTitle: String {
        if let year = result.year {
            return "\(year) \(result.make) \(result.model)"
        }
        return "\(result.make) \(result.model)"
    }

    private var confidenceBadge: some View {
        let percent = Int((result.confidence * 100).rounded())
        let color: Color = result.confidence >= CarRecognitionResult.highConfidenceThreshold
            ? AppColor.successGreen
            : (result.confidence >= 0.5 ? AppColor.amber : AppColor.textFaint)

        return Text("\(percent)% match")
            .font(.caption2.weight(.semibold))
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.12))
            .cornerRadius(4)
    }
}

#Preview {
    VStack(spacing: 12) {
        AIRecognitionCard(result: CarRecognitionResult(
            year: 2020, make: "Subaru", model: "WRX", confidence: 0.91, explanation: nil
        ))
        AIRecognitionCard(result: CarRecognitionResult(
            year: 2019, make: "Honda", model: "Civic Si", confidence: 0.58,
            explanation: "Mock recognition — no Edge Function deployed yet."
        ))
    }
    .padding(16)
    .background(AppColor.background)
}
