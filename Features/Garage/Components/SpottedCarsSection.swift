import SwiftUI

struct SpottedCarsSection: View {
    let spots: [Spot]
    /// Keyed by spot ID — see `GarageViewModel.likeSummaries`. Missing entry
    /// means zero likes / not liked by the signed-in user, same as an
    /// explicit `SpotLikeSummary(count: 0, likedByMe: false)`.
    var likeSummaries: [UUID: SpotLikeSummary] = [:]
    var onToggleLike: ((Spot) -> Void)? = nil
    /// `false` when viewing someone else's garage — swaps the empty state's
    /// owner-facing "Head to Camera..." prompt for a static viewer-facing
    /// message.
    var isCurrentUser: Bool = true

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
            }
        }
        .sheet(item: $selectedSpot) { spot in
            let summary = likeSummaries[spot.id]
            CarDetailView(
                spot: spot,
                likeCount: summary?.count ?? 0,
                isLiked: summary?.likedByMe ?? false,
                onToggleLike: onToggleLike.map { toggle in { toggle(spot) } }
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
