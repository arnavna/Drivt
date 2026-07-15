import SwiftUI

/// Soft, informational banner shown when this car has already been
/// claimed by the user in their active Spot Race game — see
/// `GameProgressService.isCarAlreadyClaimedInActiveGame` and
/// `CameraSpottingViewModel.isAlreadyClaimedInActiveGame`. Unlike
/// `SpotScreenPhotoWarningBanner`, there's no retake action: retaking a
/// photo of the same physical car can't change which catalog car it
/// matches, so nothing here is actionable except posting anyway (still
/// earns normal spot points — only *this game's* points are affected) or
/// going to spot something else. Uses `AppColor.neutralInfo` rather than
/// `amber` on purpose — this is an expected, unsurprising state, not a
/// warning the user did something wrong.
struct SpotAlreadyClaimedBanner: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "info.circle.fill")
                    .foregroundColor(AppColor.neutralInfo)
                Text("Already spotted this car")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppColor.neutralInfo)
                    .textCase(.uppercase)
                    .kerning(0.4)
            }

            Text("This won't count for game points, but you can still post it.")
                .font(.caption)
                .foregroundColor(AppColor.textMuted)
        }
        .padding(14)
        .background(AppColor.neutralInfo.opacity(0.12))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.neutralInfo.opacity(0.4), lineWidth: 1))
    }
}

#Preview {
    SpotAlreadyClaimedBanner()
        .padding(16)
        .background(AppColor.background)
}
