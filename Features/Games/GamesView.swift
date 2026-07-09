import SwiftUI
import Supabase

struct GamesView: View {
    @StateObject private var viewModel = ChallengeViewModel()
    @StateObject private var gamesViewModel = GamesViewModel()

    @State private var isShowingStartGame = false
    @State private var navigationPath = NavigationPath()
    @State private var currentUserID: UUID?
    @State private var previewedUserID: UUID?
    @State private var showInvites = false

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ZStack {
                GC.bg.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {

                        // Header
                        HStack {
                            Text("Games")
                                .font(.title2.bold())
                                .foregroundColor(GC.textMain)
                            Spacer()
                            HStack(spacing: 14) {
                                Button {
                                    showInvites = true
                                } label: {
                                    ZStack(alignment: .topTrailing) {
                                        Image(systemName: "bell")
                                            .font(.system(size: 17))
                                            .foregroundColor(GC.textMuted)
                                        if !gamesViewModel.pendingInvites.isEmpty {
                                            Circle()
                                                .fill(GC.orange)
                                                .frame(width: 8, height: 8)
                                                .offset(x: 5, y: -3)
                                        }
                                    }
                                }
                                .buttonStyle(.plain)

                                AvatarView(
                                    displayName: gamesViewModel.profile?.displayName,
                                    username: gamesViewModel.profile?.username,
                                    avatarURL: gamesViewModel.profile?.avatarURL,
                                    size: 30
                                )
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 6)

                        // Real Spot Race games this user is playing.
                        if !gamesViewModel.activeGames.isEmpty {
                            yourGamesSection
                                .padding(.horizontal, 16)
                        }

                        // Active challenge section (older weekly-challenge system).
                        nowPlayingSection
                            .padding(.horizontal, 16)

                        // Leaderboard — only shown when there's a real
                        // featured Spot Race game to rank; no placeholder.
                        if let featured = gamesViewModel.featuredGame {
                            LeaderboardCard(
                                entries: gamesViewModel.asLeaderboardEntries(currentUserID: currentUserID),
                                group: featured.title,
                                onTapAvatar: { previewedUserID = $0 },
                                onSeeFullLeaderboard: { navigationPath.append(featured.id) }
                            )
                            .padding(.horizontal, 16)
                        }

                        StartGameSection(options: GamesMockData.gameOptions) { option in
                            guard option.name == "Spot Race" else { return }
                            isShowingStartGame = true
                        }
                        .padding(.horizontal, 16)

                        Spacer(minLength: 40)
                    }
                    .padding(.vertical, 8)
                }
            }
            .navigationDestination(for: UUID.self) { gameID in
                ActiveGameView(gameID: gameID)
            }
        }
        .task {
            currentUserID = try? await supabase.auth.session.user.id
            await viewModel.loadActiveChallenge()
            await gamesViewModel.load()
        }
        .sheet(isPresented: $isShowingStartGame) {
            StartGameFlowView { game in
                Task { await gamesViewModel.load() }
                navigationPath.append(game.id)
            }
        }
        .sheet(item: $previewedUserID) { userID in
            ProfilePreviewView(userID: userID)
        }
        .sheet(isPresented: $showInvites) {
            GameInvitesSheet(viewModel: gamesViewModel)
        }
        .alert("Error", isPresented: Binding(
            get:  { viewModel.errorMessage != nil },
            set:  { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    private var yourGamesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your Spot Race games")
                .font(.subheadline.bold())
                .foregroundColor(GC.textMain)

            ForEach(gamesViewModel.activeGames) { game in
                NavigationLink(value: game.id) {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(game.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(GC.textMain)
                            Text(game.winConditionTargetLabel)
                                .font(.caption)
                                .foregroundColor(GC.textMuted)
                        }
                        Spacer()
                        if let timeRemainingLabel = game.timeRemainingLabel {
                            Text(timeRemainingLabel)
                                .font(.caption.weight(.medium))
                                .foregroundColor(GC.amber)
                        }
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(GC.textFaint)
                    }
                    .padding(14)
                    .background(GC.raised)
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder
    private var leaderboardSection: some View {
        if viewModel.isLoadingLeaderboard {
            HStack(spacing: 10) {
                ProgressView().tint(GC.textFaint)
                Text("Loading leaderboard…")
                    .font(.subheadline)
                    .foregroundColor(GC.textFaint)
            }
            .padding(.vertical, 16)

        } else if let err = viewModel.leaderboardError {
            ChallengeStatusCard(
                icon: "exclamationmark.triangle",
                title: "Couldn't load leaderboard",
                subtitle: err
            )

        } else if viewModel.leaderboardEntries.isEmpty {
            ChallengeStatusCard(
                icon: "list.number",
                title: "No scores yet",
                subtitle: "Be the first to spot a car and get on the board."
            )

        } else {
            LeaderboardCard(entries: viewModel.leaderboardEntries, group: "All Players")
        }
    }

    @ViewBuilder
    private var nowPlayingSection: some View {
        if viewModel.isLoading || gamesViewModel.isLoading {
            HStack(spacing: 10) {
                ProgressView().tint(GC.textFaint)
                Text("Loading…")
                    .font(.subheadline)
                    .foregroundColor(GC.textFaint)
            }
            .padding(.vertical, 20)

        } else if let featured = gamesViewModel.featuredGame {
            // A real Spot Race game takes priority over the older
            // weekly-challenge card when one is active.
            SpotRaceNowPlayingCard(
                game: featured,
                myEntry: gamesViewModel.myFeaturedEntry(currentUserID: currentUserID),
                latestSpot: gamesViewModel.featuredRecentSpots.first
            )

        } else if let game = viewModel.asActiveGame {
            NowPlayingCard(game: game)

        } else if let challenge = viewModel.activeChallenge, challenge.isExpired {
            ChallengeStatusCard(
                icon: "flag.checkered",
                title: "Challenge ended",
                subtitle: "\(challenge.title) wrapped up. New one coming soon."
            )

        } else {
            ChallengeStatusCard(
                icon: "clock",
                title: "No active game",
                subtitle: "Start a car spotting game to begin."
            )
        }
    }
}

// MARK: - Empty / expired state card

private struct ChallengeStatusCard: View {
    let icon: String
    let title: String
    let subtitle: String

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 22))
                .foregroundColor(GC.textFaint)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(GC.textMain)
                Text(subtitle)
                    .font(.caption)
                    .foregroundColor(GC.textMuted)
            }
            Spacer()
        }
        .padding(16)
        .background(GC.raised)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.border, lineWidth: 1))
    }
}

// MARK: - Invites sheet

private struct GameInvitesSheet: View {
    @ObservedObject var viewModel: GamesViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                GC.bg.ignoresSafeArea()

                if viewModel.pendingInvites.isEmpty {
                    Text("No pending invites.")
                        .font(.subheadline)
                        .foregroundColor(GC.textFaint)
                } else {
                    ScrollView {
                        VStack(spacing: 12) {
                            ForEach(viewModel.pendingInvites) { invite in
                                GameInviteCard(
                                    invite: invite,
                                    onAccept: { Task { await viewModel.acceptInvite(invite) } },
                                    onDecline: { Task { await viewModel.declineInvite(invite) } }
                                )
                            }
                        }
                        .padding(16)
                    }
                }
            }
            .navigationTitle("Game Invites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct GameInviteCard: View {
    let invite: GameInvite
    let onAccept: () -> Void
    let onDecline: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(invite.game.title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(GC.textMain)

            Text(subtitle)
                .font(.caption)
                .foregroundColor(GC.textMuted)

            Text(invite.game.winConditionSummary)
                .font(.caption.weight(.medium))
                .foregroundColor(GC.amber)

            HStack(spacing: 10) {
                Button(action: onDecline) {
                    Text("Decline")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(GC.textFaint)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(GC.bg)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Button(action: onAccept) {
                    Text("Accept")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(GC.bg)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(GC.orange)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(GC.raised)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.border, lineWidth: 1))
    }

    private var subtitle: String {
        var parts: [String] = []
        if let inviter = invite.inviter?.label { parts.append("Invited by \(inviter)") }
        if let group = invite.game.group?.name { parts.append("via \(group)") }
        return parts.isEmpty ? "You've been invited" : parts.joined(separator: " · ")
    }
}

#Preview {
    GamesView()
}
