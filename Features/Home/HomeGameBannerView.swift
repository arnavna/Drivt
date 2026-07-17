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
            LiveGameBanner(
                game: game,
                leaderboard: leaderboard,
                onTap: { router.showGame(game.id) },
                onViewFullLeaderboard: { router.showGameLeaderboard(game.id) }
            )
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
                    LinearGradient(
                        colors: [AppColor.brakeOrange, Color(hex: 0xB5372B)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    Image(systemName: "flag.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text("Hop Into a Match")
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundStyle(AppColor.textMain)
                    Text("Challenge your friends today!")
                        .font(.caption)
                        .foregroundStyle(AppColor.textMuted)
                }
                Spacer()
            }

            Button(action: onStartGame) {
                HStack(spacing: 8) {
                    Text("Launch Game")
                        .font(.system(size: 15, weight: .heavy))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(AppColor.brakeOrange)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background {
            ZStack {
                Color(hex: 0x17110C)
                LinearGradient(
                    colors: [AppColor.brakeOrange.opacity(0.22), Color.white.opacity(0.02)],
                    startPoint: .topLeading, endPoint: .bottom
                )
                Circle()
                    .fill(AppColor.brakeOrange)
                    .frame(width: 160, height: 160)
                    .blur(radius: 46)
                    .opacity(0.3)
                    .offset(x: 90, y: -60)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AppColor.border, lineWidth: 1)
        )
    }
}

// MARK: - Live state

/// Gold rank-1 accent — mirrors `GC.gold`/`GC.goldText` from the Games tab's
/// `SpotRaceActiveGameCard` so the two premium leaderboard treatments match,
/// without pulling the Games-only `GC` palette into the Home feature.
private enum HomeGameAccent {
    static let gold     = Color(hex: 0xFFC94A)
    static let goldText = Color(hex: 0x3A2200)
}

private struct LiveGameBanner: View {
    let game: Game
    let leaderboard: [LeaderboardEntry]
    let onTap: () -> Void
    /// "View full leaderboard" is its own nested tap target (a real
    /// `Button`), routing to `GameLeaderboardView` instead of the full
    /// active-game page `onTap` opens — SwiftUI resolves the more specific
    /// inner button's taps first, so the outer `.onTapGesture` (see `body`)
    /// only fires for taps elsewhere on the banner.
    let onViewFullLeaderboard: () -> Void

    @State private var pulseExpanded = false

    /// "First Place vs. You" — always exactly the leader and the current
    /// user, in that order. If the current user *is* the leader, the second
    /// slot falls back to the closest rival (rank 2) so the banner still
    /// reads as a head-to-head rather than a solo victory lap.
    private var showdownEntries: [LeaderboardEntry] {
        let sorted = leaderboard.sorted { $0.rank < $1.rank }
        guard let leader = sorted.first else { return [] }
        if leader.isCurrentUser {
            return sorted.dropFirst().first.map { [leader, $0] } ?? [leader]
        }
        if let currentUser = sorted.first(where: { $0.isCurrentUser }) {
            return [leader, currentUser]
        }
        return Array(sorted.prefix(2))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                liveDot
                Text("LIVE")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundColor(AppColor.brakeOrange)
                    .kerning(0.8)
                Spacer()
                if let timeRemainingLabel = game.timeRemainingLabel {
                    Text(timeRemainingLabel)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppColor.amber)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(AppColor.textFaint)
            }

            Text(game.title)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(AppColor.textMain)

            if !showdownEntries.isEmpty {
                VStack(spacing: 6) {
                    ForEach(showdownEntries.indices, id: \.self) { i in
                        showdownRow(showdownEntries[i], rank: showdownEntries[i].rank)
                    }
                }
                .padding(.top, 2)
            }

            Button(action: onViewFullLeaderboard) {
                HStack(spacing: 4) {
                    Spacer()
                    Text("View full leaderboard")
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                }
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(AppColor.brakeOrange)
                .padding(.top, 2)
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(AppColor.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AppColor.border, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
    }

    private var liveDot: some View {
        ZStack {
            Circle()
                .stroke(AppColor.brakeOrange.opacity(0.55), lineWidth: 3)
                .frame(width: 7, height: 7)
                .scaleEffect(pulseExpanded ? 2.4 : 1)
                .opacity(pulseExpanded ? 0 : 1)
            Circle()
                .fill(AppColor.brakeOrange)
                .frame(width: 7, height: 7)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 2).repeatForever(autoreverses: false)) {
                pulseExpanded = true
            }
        }
    }

    private func showdownRow(_ entry: LeaderboardEntry, rank: Int) -> some View {
        let isFirst = rank == 1
        return HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(isFirst ? HomeGameAccent.gold : Color.white.opacity(0.12))
                    .frame(width: 22, height: 22)
                Text("\(rank)")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundColor(isFirst ? HomeGameAccent.goldText : AppColor.textMain.opacity(0.8))
            }
            AvatarView(
                displayName: entry.name,
                username: nil,
                avatarURL: nil,
                size: 26
            )
            Text(entry.isCurrentUser ? "You" : entry.name)
                .font(.system(size: 14, weight: isFirst ? .heavy : .semibold))
                .foregroundColor(AppColor.textMain)
            Spacer()
            Text("\(entry.points)")
                .font(.system(size: 14, weight: .heavy))
                .foregroundColor(AppColor.textMain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(isFirst ? AppColor.brakeOrange.opacity(0.12) : Color.clear)
        .cornerRadius(12)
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
            gameType: .spotRace, winCondition: .mostPointsByEndTime, repeatPolicy: .perUser, status: .active,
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
