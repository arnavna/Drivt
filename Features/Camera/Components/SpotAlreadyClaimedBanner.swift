import SwiftUI

/// Soft, informational banner shown when this car has already been
/// claimed in the user's active Spot Race game — see
/// `GameProgressService.claimStatus(forCarDefinitionID:)` and
/// `CameraSpottingViewModel.claimStatus`. Unlike
/// `SpotScreenPhotoWarningBanner`, there's no retake action: retaking a
/// photo of the same physical car can't change which catalog car it
/// matches, so nothing here is actionable except posting anyway (still
/// earns normal spot points — only *this game's* points are affected) or
/// going to spot something else. Uses `AppColor.neutralInfo` rather than
/// `amber` on purpose — this is an expected, unsurprising state, not a
/// warning the user did something wrong.
///
/// Copy differs by who claimed it: `.claimedByMe` is always true in
/// Standard-mode games (the only way a car is "taken" there is by the
/// user's own past scan); `.claimedByOther` is only possible in
/// Challenge-mode games, where anyone's claim locks a car for everyone
/// else. `.notClaimed` never renders this banner at all — see
/// `CarConfirmationView`'s banner priority chain.
struct SpotAlreadyClaimedBanner: View {
    let claimStatus: GameProgressService.ClaimStatus

    private var title: String {
        claimStatus == .claimedByOther ? "Already claimed" : "Already spotted this car"
    }

    private var message: String {
        claimStatus == .claimedByOther
            ? "Someone else already claimed this car, so it won't count for game points, but you can still post it."
            : "This won't count for game points, but you can still post it."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "info.circle.fill")
                    .foregroundColor(AppColor.neutralInfo)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppColor.neutralInfo)
                    .textCase(.uppercase)
                    .kerning(0.4)
            }

            Text(message)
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
    VStack(spacing: 12) {
        SpotAlreadyClaimedBanner(claimStatus: .claimedByMe)
        SpotAlreadyClaimedBanner(claimStatus: .claimedByOther)
    }
    .padding(16)
    .background(AppColor.background)
}
