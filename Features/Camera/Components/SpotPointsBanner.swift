import SwiftUI

/// Tells the user, before they submit, whether this spot will earn game
/// points — driven by the AI's verification status plus whether they've
/// hand-edited make/model away from a confident AI guess. See
/// `CameraSpottingViewModel.effectiveVerificationStatus`/`earnsPoints`.
struct SpotPointsBanner: View {
    let status: SpotVerificationStatus
    let earnsPoints: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.subheadline)
                .foregroundColor(tint)
            Text(message)
                .font(.caption.weight(.medium))
                .foregroundColor(tint)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tint.opacity(0.12))
        .cornerRadius(10)
    }

    private var message: String {
        switch status {
        case .verified:
            return earnsPoints
                ? "Verified spot"
                : "Couldn't verify this car clearly. Retake for points or post without points."
        case .uncertain:
            return "Couldn't verify this car clearly. Retake for points or post without points."
        case .toyOrModel:
            return "This looks like a toy/model or image of a car. No game points."
        case .notCar:
            return "No car detected in this photo. No game points."
        case .manual:
            return "Manual spot · no game points"
        }
    }

    private var icon: String {
        switch status {
        case .verified: return earnsPoints ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"
        case .uncertain: return "exclamationmark.triangle.fill"
        case .toyOrModel: return "cube.fill"
        case .notCar: return "xmark.circle.fill"
        case .manual: return "pencil.circle.fill"
        }
    }

    private var tint: Color {
        switch status {
        case .verified: return earnsPoints ? AppColor.successGreen : AppColor.amber
        case .uncertain: return AppColor.amber
        case .toyOrModel, .notCar: return AppColor.brakeOrange
        case .manual: return AppColor.textFaint
        }
    }
}

#Preview {
    VStack(spacing: 10) {
        SpotPointsBanner(status: .verified, earnsPoints: true)
        SpotPointsBanner(status: .verified, earnsPoints: false)
        SpotPointsBanner(status: .uncertain, earnsPoints: false)
        SpotPointsBanner(status: .toyOrModel, earnsPoints: false)
        SpotPointsBanner(status: .notCar, earnsPoints: false)
        SpotPointsBanner(status: .manual, earnsPoints: false)
    }
    .padding(16)
    .background(AppColor.background)
}
