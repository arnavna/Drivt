import SwiftUI

/// Persistent blocking state shown while
/// `CameraSpottingViewModel.requiresRetake` is true — the AI has judged the
/// current photo (or the user's edited fields against it) as not postable:
/// a toy/model/screen photo, no car at all, or an edit that clearly
/// contradicts a confident identification. Post Spot stays disabled the
/// whole time this is showing; the way forward is either to fix the
/// fields back to something the photo supports, or retake the photo.
struct SpotRetakeRequiredBanner: View {
    let reason: String
    let onRetake: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.octagon.fill")
                    .foregroundColor(AppColor.brakeOrange)
                Text("Retake required")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppColor.brakeOrange)
                    .textCase(.uppercase)
                    .kerning(0.4)
            }

            Text(reason)
                .font(.caption)
                .foregroundColor(AppColor.textMuted)

            Button(action: onRetake) {
                Text("Retake photo")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppColor.background)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(AppColor.brakeOrange)
                    .cornerRadius(8)
            }
        }
        .padding(14)
        .background(AppColor.brakeOrange.opacity(0.12))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.brakeOrange.opacity(0.4), lineWidth: 1))
    }
}

#Preview {
    SpotRetakeRequiredBanner(
        reason: "The car you entered doesn't match what the photo shows.",
        onRetake: {}
    )
    .padding(16)
    .background(AppColor.background)
}
