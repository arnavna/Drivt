import SwiftUI

/// Real-data "active game" hero card for the top of the Games page — LIVE
/// badge, title, time remaining, total qualifying spots, and the top of
/// the leaderboard inline (not a separate card below, per the reference
/// design). Fed entirely from `Game`/`LeaderboardEntry`
/// (`GamesViewModel.asLeaderboardEntries`), never mock data.
struct SpotRaceActiveGameCard: View {
    let game: Game
    /// Already resolved to "You"/rank order by
    /// `GamesViewModel.asLeaderboardEntries(currentUserID:)`.
    let leaderboardEntries: [LeaderboardEntry]
    var onTapAvatar: ((UUID) -> Void)? = nil
    var onSeeFullLeaderboard: (() -> Void)? = nil

    private var totalSpots: Int {
        leaderboardEntries.reduce(0) { $0 + $1.spots }
    }

    private var topEntries: [LeaderboardEntry] {
        Array(leaderboardEntries.prefix(3))
    }

    private var currentUserEntry: LeaderboardEntry? {
        leaderboardEntries.first { $0.isCurrentUser }
    }

    private var currentUserVisibleInTop: Bool {
        topEntries.contains { $0.isCurrentUser }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Circle().fill(GC.orange).frame(width: 7, height: 7)
                Text("LIVE")
                    .font(.caption.weight(.bold))
                    .foregroundColor(GC.orange)
                    .kerning(0.6)
                Spacer()
                if let timeRemainingLabel = game.timeRemainingLabel {
                    Text("Ends in \(timeRemainingLabel)")
                        .font(.caption.weight(.medium))
                        .foregroundColor(GC.textFaint)
                }
            }

            HStack(alignment: .firstTextBaseline) {
                Text(game.title)
                    .font(.title3.bold())
                    .foregroundColor(GC.textMain)
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(totalSpots)")
                        .font(.subheadline.bold())
                        .foregroundColor(GC.textMain)
                    Text("total spots")
                        .font(.caption2)
                        .foregroundColor(GC.textFaint)
                }
            }
            .padding(.top, 12)

            if leaderboardEntries.isEmpty {
                Text("No one's scored yet — go spot something!")
                    .font(.caption)
                    .foregroundColor(GC.textFaint)
                    .padding(.top, 14)
            } else {
                Divider().background(GC.border).padding(.top, 14)
                VStack(spacing: 0) {
                    ForEach(topEntries.indices, id: \.self) { i in
                        LeaderboardRow(entry: topEntries[i], onTapAvatar: onTapAvatar)
                        if i < topEntries.count - 1 {
                            Divider().background(GC.border)
                        }
                    }
                    if let currentUserEntry, !currentUserVisibleInTop {
                        Divider().background(GC.border)
                        LeaderboardRow(entry: currentUserEntry, onTapAvatar: onTapAvatar)
                    }
                }
            }

            if let onSeeFullLeaderboard {
                Button(action: onSeeFullLeaderboard) {
                    HStack {
                        Text("View full leaderboard")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(GC.orange)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(GC.orange)
                    }
                    .padding(.top, 14)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(GC.raised)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(GC.border, lineWidth: 1)
        )
    }
}

#Preview {
    SpotRaceActiveGameCard(
        game: Game(
            id: UUID(), creatorID: UUID(), groupID: nil, title: "Weekend Spot Race",
            gameType: .spotRace, winCondition: .mostPointsByEndTime, status: .active,
            visibility: .private, startsAt: .now, endsAt: .now.addingTimeInterval(3600 * 4),
            targetPoints: nil, targetRarityTier: nil, targetCarMake: nil, targetCarModel: nil,
            winnerUserID: nil, completedAt: nil, createdAt: .now, updatedAt: .now
        ),
        leaderboardEntries: [
            LeaderboardEntry(rank: 1, name: "You", spots: 4, isCurrentUser: true),
            LeaderboardEntry(rank: 2, name: "rownald", spots: 2, isCurrentUser: false),
        ],
        onSeeFullLeaderboard: {}
    )
    .padding(16)
    .background(GC.bg)
}
