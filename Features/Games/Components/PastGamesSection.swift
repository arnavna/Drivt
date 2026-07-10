import SwiftUI

/// "Past Games" section — real completed games the user played in, newest
/// first. Each row is collapsed by default; tapping one lazily fetches and
/// shows a short real leaderboard summary inline. Fed entirely from
/// `PastGame`/`GamesViewModel.fetchPastGameLeaderboard`, never mock data.
struct PastGamesSection: View {
    let games: [PastGame]
    let currentUserID: UUID?
    let onExpand: (UUID) async -> [GameLeaderboardEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Past Games")
                .font(.subheadline.bold())
                .foregroundColor(GC.textMain)

            VStack(spacing: 10) {
                ForEach(games) { game in
                    PastGameRow(game: game, currentUserID: currentUserID, onExpand: onExpand)
                }
            }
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
        if game.winnerUserID == currentUserID { return "You won" }
        return "\(winner.label) won"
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
                        Circle().fill(GC.surface).frame(width: 36, height: 36)
                        Image(systemName: "flag.checkered")
                            .font(.system(size: 14))
                            .foregroundColor(GC.textFaint)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(game.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(GC.textMain)
                        HStack(spacing: 6) {
                            if let completedAt = game.completedAt {
                                Text(completedAt.formatted(.relative(presentation: .named)))
                                    .font(.caption)
                                    .foregroundColor(GC.textMuted)
                            }
                            if let winnerLabel {
                                Text("·").font(.caption).foregroundColor(GC.textFaint)
                                HStack(spacing: 3) {
                                    Image(systemName: "trophy.fill")
                                        .font(.system(size: 9))
                                    Text(winnerLabel)
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundColor(GC.amber)
                            }
                        }
                    }

                    Spacer()

                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(GC.textFaint)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
            }
            .buttonStyle(.plain)

            if isExpanded {
                expandedContent
                    .padding(.top, 12)
            }
        }
        .padding(14)
        .background(GC.raised)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.border, lineWidth: 1))
    }

    @ViewBuilder
    private var expandedContent: some View {
        if isLoading {
            HStack {
                Spacer()
                ProgressView().tint(GC.textFaint)
                Spacer()
            }
            .padding(.vertical, 8)
        } else if let leaderboard, !leaderboard.isEmpty {
            VStack(spacing: 0) {
                Divider().background(GC.border).padding(.bottom, 6)
                ForEach(Array(leaderboard.prefix(3).enumerated()), id: \.element.id) { index, entry in
                    HStack(spacing: 10) {
                        Text("\(index + 1)")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(index == 0 ? GC.amber : GC.textFaint)
                            .frame(width: 16, alignment: .center)
                        Text(entry.userID == currentUserID ? "You" : entry.displayLabel)
                            .font(.caption.weight(entry.userID == currentUserID ? .semibold : .regular))
                            .foregroundColor(entry.userID == currentUserID ? GC.textMain : GC.textMuted)
                        Spacer()
                        Text("\(entry.totalPoints) pts")
                            .font(.caption.weight(.medium))
                            .foregroundColor(GC.textMuted)
                    }
                    .padding(.vertical, 4)
                }
            }
        } else {
            Text("No one scored in this game.")
                .font(.caption)
                .foregroundColor(GC.textFaint)
                .padding(.vertical, 4)
        }
    }
}

#Preview {
    PastGamesSection(
        games: [
            PastGame(
                id: UUID(), title: "Weekend Spot Race", completedAt: .now.addingTimeInterval(-86400 * 14),
                winnerUserID: UUID(), winner: .init(displayName: "Declan", username: nil)
            ),
            PastGame(
                id: UUID(), title: "Downtown Rally", completedAt: .now.addingTimeInterval(-86400 * 30),
                winnerUserID: nil, winner: nil
            ),
        ],
        currentUserID: nil,
        onExpand: { _ in [] }
    )
    .padding(16)
    .background(GC.bg)
}
