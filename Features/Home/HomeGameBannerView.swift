//
//  HomeGameBannerView.swift
//  Apex
//
//  Home's game status banner: an Empty state prompting the user to start a
//  Spot Race, or — when one's already active — a Live state summarizing it
//  with a mini-leaderboard. Replaces the old weekly-challenge `ChallengeCard`.
//

import SwiftUI
import Combine

struct HomeGameBannerView: View {
    let game: Game?
    /// Already ranked/mapped by `HomeViewModel` the same way
    /// `GamesViewModel.asLeaderboardEntries` maps the Games tab's — only
    /// the top rows are rendered here to keep the banner compact.
    let leaderboard: [LeaderboardEntry]

    @EnvironmentObject private var router: AppRouter

    var body: some View {
        if let game {
            LiveGameBanner(game: game, leaderboard: leaderboard) {
                router.showGame(game.id)
            }
        } else {
            EmptyGameBanner {
                router.selectedTab = .games
            }
        }
    }
}

// MARK: - Empty state

private struct EmptyGameBanner: View {
    let onStartGame: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(AppColor.raised)
                        .frame(width: 44, height: 44)
                    Image(systemName: "flag.checkered")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(AppColor.textFaint)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text("No active game")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColor.textMain)
                    Text("Challenge friends to a car spotting race.")
                        .font(.caption)
                        .foregroundStyle(AppColor.textMuted)
                }
                Spacer()
            }

            Button(action: onStartGame) {
                Text("Start a new game")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(AppColor.brakeOrange)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(AppColor.border, lineWidth: 1)
        )
    }
}

// MARK: - Live state

private struct LiveGameBanner: View {
    let game: Game
    let leaderboard: [LeaderboardEntry]
    let onTap: () -> Void

    /// Top 2-3 only — this is a banner, not the full leaderboard (that's
    /// `LeaderboardCard` on the Games tab / Active Game screen).
    private var topEntries: [LeaderboardEntry] {
        Array(leaderboard.prefix(3))
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(game.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppColor.textMain)
                        Text("Spot Race · Live")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AppColor.brakeOrange)
                    }
                    Spacer()
                    if let timeRemainingLabel = game.timeRemainingLabel {
                        Text(timeRemainingLabel)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(AppColor.amber)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppColor.textFaint)
                }

                if !topEntries.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(topEntries.indices, id: \.self) { i in
                            LeaderboardRow(entry: topEntries[i])
                            if i < topEntries.count - 1 {
                                Divider().background(AppColor.border)
                            }
                        }
                    }
                }
            }
            .padding(16)
            .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(AppColor.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }
}

#Preview("Empty") {
    HomeGameBannerView(game: nil, leaderboard: [])
        .environmentObject(AppRouter())
        .padding()
        .background(AppColor.background)
}

#Preview("Live") {
    HomeGameBannerView(
        game: Game(
            id: UUID(), creatorID: UUID(), groupID: nil, title: "Weekend Spot Race",
            gameType: .spotRace, winCondition: .mostPointsByEndTime, status: .active,
            visibility: .private, startsAt: .now, endsAt: .now.addingTimeInterval(3600 * 5),
            targetPoints: nil, targetRarityTier: nil, targetCarMake: nil, targetCarModel: nil,
            winnerUserID: nil, completedAt: nil, createdAt: .now, updatedAt: .now
        ),
        leaderboard: GamesMockData.leaderboard
    )
    .environmentObject(AppRouter())
    .padding()
    .background(AppColor.background)
}
