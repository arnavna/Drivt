import SwiftUI

/// Full "Instagram-style" detail screen for a Garage spot — the same
/// `ActivityCarSpotCard` Detail Mode Home's feed and the Crew map's
/// `.postDetail` state use, reached by tapping a thumbnail in
/// `SpottedCarsSection`. Replaces `CarDetailView`'s old static info-page
/// sheet so tapping a spot surfaces the full social context (photo, note,
/// likes, comments) instead of just a make/model/location readout.
///
/// `ActivityCarSpotCard` itself is styled with `AppColor` (Home's palette),
/// not `GAC` (Garage's) — this screen's own chrome (back button, background)
/// uses `GAC` to match the rest of Garage, but the embedded card keeps its
/// own colors rather than forking a GAC-styled copy, since the whole point
/// is reusing one real component instead of maintaining two.
struct GarageSpotDetailView: View {
    let spotActivity: SpotActivity
    var likeCount: Int = 0
    var isLiked: Bool = false
    var commentCount: Int = 0
    var onToggleLike: (() -> Void)? = nil
    var onCommentCountChange: ((Int) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            GAC.bg.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Button {
                        dismiss()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 14, weight: .semibold))
                            Text("Garage")
                                .font(.subheadline.weight(.medium))
                        }
                        .foregroundColor(GAC.textMuted)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 8)

                    ActivityCarSpotCard(
                        spot: spotActivity,
                        likeCount: likeCount,
                        isLiked: isLiked,
                        commentCount: commentCount,
                        onToggleLike: onToggleLike,
                        onCommentCountChange: onCommentCountChange,
                        isDetailView: true
                    )
                    .padding(.bottom, 24)
                }
            }
        }
    }
}

#Preview {
    GarageSpotDetailView(
        spotActivity: SpotActivity(
            id: UUID(),
            spot: Spot(
                id: UUID(), spotterID: UUID(), make: "Subaru", model: "WRX", year: 2020,
                imageURL: nil, latitude: nil, longitude: nil,
                locationLabel: "near Philadelphia, PA", note: "Saw this at the gas station on Broad St.",
                spottedAt: .now
            ),
            actorID: UUID(),
            personName: "You",
            avatarURL: nil,
            timeAgo: "2h ago"
        ),
        likeCount: 4,
        isLiked: true
    )
}
