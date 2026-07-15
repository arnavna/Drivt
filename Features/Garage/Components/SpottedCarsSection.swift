import SwiftUI

struct SpottedCarsSection: View {
    let spots: [Spot]
    /// Keyed by spot ID — see `GarageViewModel.likeSummaries`. Missing entry
    /// means zero likes / not liked by the signed-in user, same as an
    /// explicit `SpotLikeSummary(count: 0, likedByMe: false)`.
    var likeSummaries: [UUID: SpotLikeSummary] = [:]
    /// Keyed by activity id (`spotActivity(_:).id`, not the spot id) — see
    /// `GarageViewModel.commentCounts`.
    var commentCounts: [UUID: Int] = [:]
    var onToggleLike: ((Spot) -> Void)? = nil
    /// Called with `(activityID, newCount)` whenever the detail sheet's
    /// comment thread changes — see `GarageViewModel.setCommentCount`.
    var onCommentCountChange: ((UUID, Int) -> Void)? = nil
    /// Builds the `SpotActivity` the detail sheet needs for a tapped spot —
    /// see `GarageViewModel.spotActivity(for:)`. Every spot in this grid
    /// belongs to the same garage owner, so this isn't per-spot data.
    var spotActivity: (Spot) -> SpotActivity = { spot in
        SpotActivity(id: spot.id, spot: spot, actorID: spot.spotterID, personName: "Someone", avatarURL: nil, timeAgo: "")
    }
    /// `false` when viewing someone else's garage — swaps the empty state's
    /// owner-facing "Head to Camera..." prompt for a static viewer-facing
    /// message.
    var isCurrentUser: Bool = true
    /// Whether another page of `spots` is available — drives the trailing
    /// loader row below the grid. See `GarageViewModel.hasMorePages`.
    var hasMorePages: Bool = false
    var isLoadingMore: Bool = false
    var onLoadMore: () -> Void = {}

    @State private var selectedSpot: Spot?

    private let columns = [
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
        GridItem(.flexible(), spacing: 6),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Cars spotted")
                    .font(.subheadline.bold())
                    .foregroundColor(GAC.textMain)
                Text("Cars you've logged around town")
                    .font(.caption)
                    .foregroundColor(GAC.textFaint)
            }
            .padding(.horizontal, 16)

            if spots.isEmpty {
                emptyState
            } else {
                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(spots) { spot in
                        let summary = likeSummaries[spot.id]
                        SpottedCarCell(
                            spot: spot,
                            likeCount: summary?.count ?? 0,
                            isLiked: summary?.likedByMe ?? false,
                            onToggleLike: onToggleLike.map { toggle in { toggle(spot) } },
                            onTap: { selectedSpot = spot }
                        )
                    }
                }
                .padding(.horizontal, 16)

                // Bottom loader row — the ONLY paging trigger, same pattern
                // as `NotificationCenterView`'s. Its `.onAppear` fires solely
                // because it's the last lazy child of the enclosing
                // `ScrollView` (see `GarageView.spottedTab`), so it
                // materializes on scroll, not on load.
                if hasMorePages {
                    Button(action: onLoadMore) {
                        HStack {
                            Spacer()
                            if isLoadingMore {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "chevron.compact.down")
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundColor(.white)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(isLoadingMore)
                    .onAppear(perform: onLoadMore)
                }
            }
        }
        .sheet(item: $selectedSpot) { spot in
            let summary = likeSummaries[spot.id]
            let activity = spotActivity(spot)
            GarageSpotDetailView(
                spotActivity: activity,
                likeCount: summary?.count ?? 0,
                isLiked: summary?.likedByMe ?? false,
                commentCount: commentCounts[activity.id] ?? 0,
                onToggleLike: onToggleLike.map { toggle in { toggle(spot) } },
                onCommentCountChange: onCommentCountChange.map { handler in { count in handler(activity.id, count) } }
            )
        }
    }

    private var emptyState: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(isCurrentUser ? "No cars spotted yet" : "This user has no spots yet")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(GAC.textMain)
                if isCurrentUser {
                    Text("Head to Camera to spot your first car.")
                        .font(.caption)
                        .foregroundColor(GAC.textFaint)
                }
            }
            Spacer()
        }
        .padding(14)
        .background(GAC.raised)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GAC.border, lineWidth: 1))
        .padding(.horizontal, 16)
    }
}

#Preview {
    ScrollView {
        SpottedCarsSection(spots: [])
    }
    .background(GAC.bg)
}
