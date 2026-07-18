import SwiftUI

/// The featured "has an active game" hero — matches the "Featured
/// leaderboard" block in `Games Screen.dc.html` exactly (LIVE badge,
/// title, total spots, top-3 leaderboard, "View full leaderboard").
///
/// Row/badge highlighting is by *rank*, not by current-user identity —
/// the reference hardcodes gold badge + orange row tint on position 0
/// regardless of who's there, so rank 1 gets that treatment here too.
/// Real data throughout: `game.title`, `game.timeRemainingLabel`, and
/// `leaderboardEntries` (`GamesViewModel.asLeaderboardEntries`) — never
/// mock data.
struct SpotRaceActiveGameCard: View {
    let game: Game
    let leaderboardEntries: [LeaderboardEntry]
    var onTapAvatar: ((UUID) -> Void)? = nil
    /// Tapping anywhere on the card except an avatar or the "View full
    /// leaderboard" row — opens the regular active-game page.
    var onTapCard: (() -> Void)? = nil
    /// Its own nested tap target (a real `Button`, see `cardContent`) —
    /// opens the chart leaderboard page instead of the regular active-game
    /// page `onTapCard` opens. SwiftUI resolves the more specific inner
    /// button's taps first, so the outer tap gesture only fires for taps
    /// elsewhere on the card.
    var onSeeFullLeaderboard: (() -> Void)? = nil

    @State private var pulseExpanded = false

    private var totalPoints: Int {
        leaderboardEntries.reduce(0) { $0 + $1.points }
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
        cardContent
            .contentShape(Rectangle())
            .onTapGesture { onTapCard?() }
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                HStack(spacing: 8) {
                    liveDot
                    Text("LIVE")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundColor(GC.orangeText)
                        .kerning(0.8)
                }
                Spacer()
                if let timeRemainingLabel = game.timeRemainingLabel {
                    Text("Ends in \(timeRemainingLabel)")
                        .font(.system(size: 13))
                        .foregroundColor(GC.textOnDark(0.45))
                }
            }

            HStack(alignment: .bottom) {
                Text(game.title)
                    .font(.system(size: 21, weight: .heavy))
                    .foregroundColor(GC.textMain)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("\(totalPoints)")
                        .font(.system(size: 26, weight: .heavy))
                        .foregroundColor(GC.orange)
                    Text("total points")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(GC.textOnDark(0.45))
                }
            }
            .padding(.top, 10)

            if leaderboardEntries.isEmpty {
                Text("No one's scored yet, so go spot something!")
                    .font(.caption)
                    .foregroundColor(GC.textOnDark(0.45))
                    .padding(.top, 18)
            } else {
                VStack(spacing: 8) {
                    ForEach(topEntries.indices, id: \.self) { i in
                        leaderRow(topEntries[i], rank: i + 1)
                    }
                    if let currentUserEntry, !currentUserVisibleInTop {
                        leaderRow(currentUserEntry, rank: leaderboardEntries.firstIndex { $0.userID == currentUserEntry.userID }.map { $0 + 1 } ?? 0)
                    }
                }
                .padding(.top, 18)
            }

            if let onSeeFullLeaderboard {
                Button(action: onSeeFullLeaderboard) {
                    HStack(spacing: 5) {
                        Text("View full leaderboard")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .bold))
                    }
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(GC.orangeText)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 14)
                    .overlay(Divider().background(GC.overlay(0.07)), alignment: .top)
                    .padding(.top, 16)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(20)
        .background(Color(hex: "16110D"))
        .cornerRadius(26)
        .overlay(RoundedRectangle(cornerRadius: 26).stroke(GC.overlay(0.08), lineWidth: 1))
    }

    private var liveDot: some View {
        ZStack {
            Circle()
                .stroke(GC.orange.opacity(0.55), lineWidth: 3)
                .frame(width: 8, height: 8)
                .scaleEffect(pulseExpanded ? 2.4 : 1)
                .opacity(pulseExpanded ? 0 : 1)
            Circle()
                .fill(GC.orange)
                .frame(width: 8, height: 8)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 2).repeatForever(autoreverses: false)) {
                pulseExpanded = true
            }
        }
    }

    private func leaderRow(_ entry: LeaderboardEntry, rank: Int) -> some View {
        let isFirst = rank == 1
        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(isFirst ? GC.gold : GC.overlay(0.12))
                    .frame(width: 26, height: 26)
                Text("\(rank)")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundColor(isFirst ? GC.goldText : GC.textOnDark(0.8))
            }
            AvatarView(
                displayName: entry.name,
                username: nil,
                avatarURL: nil,
                size: 30,
                onTap: entry.userID.map { id in { onTapAvatar?(id) } }
            )
            Text(entry.name)
                .font(.system(size: 15, weight: isFirst ? .heavy : .semibold))
                .foregroundColor(GC.textMain)
            Spacer()
            Text("\(entry.points)")
                .font(.system(size: 15, weight: .heavy))
                .foregroundColor(GC.textMain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(isFirst ? GC.orange.opacity(0.12) : Color.clear)
        .cornerRadius(14)
    }
}

#Preview {
    SpotRaceActiveGameCard(
        game: Game(
            id: UUID(), creatorID: UUID(), groupID: nil, title: "Spot Race",
            gameType: .spotRace, winCondition: .mostPointsByEndTime, repeatPolicy: .perUser, status: .active,
            visibility: .private, startsAt: .now, endsAt: .now.addingTimeInterval(3600 * 4),
            targetPoints: nil, targetRarityTier: nil, targetCarMake: nil, targetCarModel: nil,
            winnerUserID: nil, completedAt: nil, createdAt: .now, updatedAt: .now
        ),
        leaderboardEntries: [
            LeaderboardEntry(rank: 1, name: "You", points: 40, isCurrentUser: true),
            LeaderboardEntry(rank: 2, name: "rownald", points: 20, isCurrentUser: false),
            LeaderboardEntry(rank: 3, name: "sam", points: 10, isCurrentUser: false),
        ],
        onTapCard: {},
        onSeeFullLeaderboard: {}
    )
    .padding(16)
    .background(GC.bg)
}
