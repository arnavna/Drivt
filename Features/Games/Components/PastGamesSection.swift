import SwiftUI

/// "Past Games" — matches the "Game history" block in
/// `Games Screen.dc.html` exactly. Only shown when the user has no active
/// game (same nesting as the reference). Each row is collapsed by
/// default; tapping one lazily fetches and shows the real top-3
/// leaderboard inline. Fed entirely from `PastGame`/
/// `GamesViewModel.fetchPastGameLeaderboard`, never mock data — the
/// winner pill is omitted (not faked) when a game has no winner.
struct PastGamesSection: View {
    let games: [PastGame]
    let currentUserID: UUID?
    let onExpand: (UUID) async -> [GameLeaderboardEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Past Games")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(GC.textOnDark(0.4))
                .textCase(.uppercase)
                .kerning(0.6)

            VStack(spacing: 0) {
                ForEach(Array(games.enumerated()), id: \.element.id) { index, game in
                    PastGameRow(game: game, currentUserID: currentUserID, onExpand: onExpand)
                    if index < games.count - 1 {
                        Divider().background(GC.overlay(0.05))
                    }
                }
            }
            .background(GC.overlay(0.035))
            .cornerRadius(18)
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(GC.overlay(0.07), lineWidth: 1))
        }
    }
}

private struct PastGameRow: View {
    let game: PastGame
    let currentUserID: UUID?
    let onExpand: (UUID) async -> [GameLeaderboardEntry]

    @State private var isExpanded = false
    @State private var isLoading = false
    @State private var leaderboard: [GameLeaderboardEntry]?

    private var winnerLabel: String? {
        guard let winner = game.winner else { return nil }
        return game.winnerUserID == currentUserID ? "You" : winner.label
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { isExpanded.toggle() }
                if isExpanded && leaderboard == nil {
                    // Set synchronously, not inside the Task — `Task { }`
                    // schedules for the next run loop turn, so setting this
                    // there left a one-frame gap where `isExpanded` was
                    // already true but `isLoading` was still false, flashing
                    // "No one scored in this game" before the spinner.
                    isLoading = true
                    Task {
                        leaderboard = await onExpand(game.id)
                        isLoading = false
                    }
                }
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(GC.overlay(0.06))
                            .frame(width: 34, height: 34)
                        Image(systemName: "flag.fill")
                            .font(.system(size: 13))
                            .foregroundColor(GC.textOnDark(0.7))
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(game.title)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundColor(GC.textMain)
                        if let completedAt = game.completedAt {
                            Text(completedAt.formatted(.relative(presentation: .named)))
                                .font(.system(size: 12.5))
                                .foregroundColor(GC.textOnDark(0.4))
                        }
                    }

                    Spacer(minLength: 8)

                    if let winnerLabel {
                        HStack(spacing: 5) {
                            Text(winnerLabel)
                            Image(systemName: "trophy.fill")
                                .font(.system(size: 11))
                        }
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(GC.orangeText)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(GC.orange.opacity(0.12))
                        .clipShape(Capsule())
                        .fixedSize()
                    }

                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(GC.textOnDark(0.4))
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 13)
            }
            .buttonStyle(.plain)

            if isExpanded {
                expandedContent
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
                    .padding(.top, 4)
            }
        }
    }

    @ViewBuilder
    private var expandedContent: some View {
        if isLoading {
            HStack {
                Spacer()
                ProgressView().tint(GC.textOnDark(0.5))
                Spacer()
            }
            .padding(.vertical, 8)
        } else if let leaderboard, !leaderboard.isEmpty {
            VStack(spacing: 6) {
                ForEach(Array(leaderboard.prefix(3).enumerated()), id: \.element.id) { index, entry in
                    let isFirst = index == 0
                    HStack(spacing: 10) {
                        ZStack {
                            Circle()
                                .fill(isFirst ? GC.gold : GC.overlay(0.12))
                                .frame(width: 22, height: 22)
                            Text("\(index + 1)")
                                .font(.system(size: 11, weight: .heavy))
                                .foregroundColor(isFirst ? GC.goldText : GC.textOnDark(0.8))
                        }
                        AvatarView(
                            displayName: entry.userID == currentUserID ? "You" : entry.displayLabel,
                            username: nil, avatarURL: nil, size: 26
                        )
                        Text(entry.userID == currentUserID ? "You" : entry.displayLabel)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(GC.textOnDark(0.85))
                        Spacer()
                        Text("\(entry.totalPoints)")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundColor(GC.textOnDark(0.85))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(GC.overlay(0.03))
                    .cornerRadius(12)
                }
            }
        } else {
            Text("No one scored in this game.")
                .font(.caption)
                .foregroundColor(GC.textOnDark(0.4))
                .padding(.vertical, 4)
        }
    }
}

#Preview {
    PastGamesSection(
        games: [
            PastGame(
                id: UUID(), title: "Spot Race", completedAt: .now.addingTimeInterval(-86400 * 14),
                winnerUserID: UUID(), winner: .init(displayName: "Declan", username: nil)
            ),
            PastGame(
                id: UUID(), title: "Spot Race", completedAt: .now.addingTimeInterval(-86400 * 30),
                winnerUserID: nil, winner: nil
            ),
        ],
        currentUserID: nil,
        onExpand: { _ in [] }
    )
    .padding(16)
    .background(GC.bg)
}
