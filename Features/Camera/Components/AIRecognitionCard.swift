import SwiftUI

/// "AI guess" card — shows what CarRecognitionService thinks the spotted
/// car is (make/model/color, optionally year/trim), with confidence. The
/// AI only identifies the car — no specs, history, or other car info.
/// The fields below this card (see SpotComposerFields) are what actually
/// gets submitted; this is just the suggestion that prefilled them.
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
                confidenceBadge(result.confidence)
            }

            Text(guessTitle)
                .font(.headline)
                .foregroundColor(AppColor.textMain)

            VStack(alignment: .leading, spacing: 4) {
                detailRow(label: "Color", value: result.color, confidence: result.colorConfidence)
                if let trim = result.trim, let trimConfidence = result.trimConfidence {
                    detailRow(label: "Trim", value: trim, confidence: trimConfidence)
                }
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

    private func detailRow(label: String, value: String, confidence: Double) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundColor(AppColor.textFaint)
                .frame(width: 44, alignment: .leading)
            Text(value)
                .font(.caption.weight(.medium))
                .foregroundColor(AppColor.textMuted)
            Spacer()
            Text("\(Int((confidence * 100).rounded()))%")
                .font(.caption2)
                .foregroundColor(AppColor.textFaint)
        }
    }

    private func confidenceBadge(_ confidence: Double) -> some View {
        let percent = Int((confidence * 100).rounded())
        let color: Color = confidence >= CarRecognitionResult.highConfidenceThreshold
            ? AppColor.successGreen
            : (confidence >= 0.5 ? AppColor.amber : AppColor.textFaint)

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
            make: "Honda", model: "Civic", color: "White",
            makeConfidence: 0.94, modelConfidence: 0.88, colorConfidence: 0.91,
            year: 2020, yearConfidence: 0.55,
            trim: "Si", trimConfidence: 0.62,
            confidence: 0.86,
            verificationStatus: .verified,
            isRealFullSizeCar: true, isToyOrModel: false, vehicleScaleConfidence: 0.92,
            needsRetake: false,
            alternatives: [
                CarRecognitionAlternative(make: "Honda", model: "Accord", color: "White", confidence: 0.42)
            ]
        ))
        AIRecognitionCard(result: CarRecognitionResult(
            make: "Subaru", model: "WRX", color: "Blue",
            makeConfidence: 0.7, modelConfidence: 0.62, colorConfidence: 0.8,
            year: nil, yearConfidence: nil,
            trim: nil, trimConfidence: nil,
            confidence: 0.58,
            verificationStatus: .uncertain,
            isRealFullSizeCar: true, isToyOrModel: false, vehicleScaleConfidence: 0.55,
            needsRetake: true,
            alternatives: []
        ))
    }
    .padding(16)
    .background(AppColor.background)
}
