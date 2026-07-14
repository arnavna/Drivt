import SwiftUI

/// Soft warning shown when `ScreenPhotoDetector`'s on-device heuristic
/// flags this photo as likely being of a screen rather than a real car.
/// Unlike `SpotRetakeRequiredBanner`, this never blocks Post Spot — it
/// only zeroes out points for this submission (see
/// `CameraSpottingViewModel.earnsPoints`). Deliberately soft: the signal
/// is a conservative heuristic, not a certainty, so even in the rare case
/// it misfires, the cost is "no points, with an offer to retake" — never
/// a hard block on posting the spot at all.
struct SpotScreenPhotoWarningBanner: View {
    let onRetake: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(AppColor.amber)
                Text("Looks like a photo of a screen")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppColor.amber)
                    .textCase(.uppercase)
                    .kerning(0.4)
            }

            Text("This won't earn game points. You can still post it, or retake a photo of the real car for points.")
                .font(.caption)
                .foregroundColor(AppColor.textMuted)

            Button(action: onRetake) {
                Text("Retake for points")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppColor.background)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(AppColor.amber)
                    .cornerRadius(8)
            }
        }
        .padding(14)
        .background(AppColor.amber.opacity(0.12))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.amber.opacity(0.4), lineWidth: 1))
    }
}

#Preview {
    SpotScreenPhotoWarningBanner(onRetake: {})
        .padding(16)
        .background(AppColor.background)
}
