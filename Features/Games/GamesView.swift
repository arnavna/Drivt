import SwiftUI
import Supabase

struct GamesView: View {
    @EnvironmentObject private var router: AppRouter
    @StateObject private var viewModel = ChallengeViewModel()
    @StateObject private var gamesViewModel = GamesViewModel()
    @StateObject private var groupsViewModel = GroupsViewModel()

    @State private var isShowingStartGame = false
    @State private var navigationPath = NavigationPath()
    @State private var currentUserID: UUID?
    @State private var previewedUserID: UUID?
    @State private var selectedGroup: GroupDisplayItem?
    @State private var showCreateGroup = false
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

                        if !groupsViewModel.groupInvites.isEmpty {
                            GroupInviteSection(
                                invites:   groupsViewModel.groupInvites,
                                onAccept:  { i in Task { await groupsViewModel.acceptGroupInvite(i) } },
                                onDecline: { i in Task { await groupsViewModel.declineGroupInvite(i) } }
                            )
                            .padding(.horizontal, 16)
                        }

                        GroupsSection(
                            items:       groupsViewModel.groups,
                            friendCount: groupsViewModel.acceptedFriends.count,
                            onTap:       { selectedGroup = $0 },
                            onCreate:    { showCreateGroup = true }
                        )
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
            async let challengeTask: () = viewModel.loadActiveChallenge()
            async let gamesTask: () = gamesViewModel.load()
            async let groupsTask: () = groupsViewModel.load()
            _ = await (challengeTask, gamesTask, groupsTask)
        }
        .onChange(of: router.pendingGameID) { _, gameID in
            guard let gameID else { return }
            navigationPath.append(gameID)
            router.pendingGameID = nil
        }
        .onAppear {
            if let gameID = router.pendingGameID {
                navigationPath.append(gameID)
                router.pendingGameID = nil
            }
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
        .sheet(isPresented: $showCreateGroup) {
            CreateGroupView(
                friends:  groupsViewModel.acceptedFriends,
                onCreate: { name, ids in Task { await groupsViewModel.createGroup(name: name, inviteFriendIDs: ids) } }
            )
        }
        .sheet(item: $selectedGroup) { item in
            NavigationStack {
                GroupDetailView(group: item.group, userRole: item.role)
            }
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
        .alert("Error", isPresented: Binding(
            get:  { groupsViewModel.errorMessage != nil },
            set:  { if !$0 { groupsViewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { groupsViewModel.errorMessage = nil }
        } message: {
            Text(groupsViewModel.errorMessage ?? "")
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

// MARK: - Section Header

private struct SectionHeader: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.system(.headline, weight: .semibold))
            .foregroundColor(AppColor.textMain)
    }
}

// MARK: - Group invite section

private struct GroupInviteSection: View {
    let invites:   [GroupInvite]
    let onAccept:  (GroupInvite) -> Void
    let onDecline: (GroupInvite) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                SectionHeader(title: "Group Invites")
                Text("\(invites.count)")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundColor(AppColor.teal)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(AppColor.teal.opacity(0.15))
                    .clipShape(Capsule())
            }

            VStack(spacing: 0) {
                ForEach(Array(invites.enumerated()), id: \.element.id) { index, invite in
                    GroupInviteRow(
                        invite:    invite,
                        onAccept:  { onAccept(invite) },
                        onDecline: { onDecline(invite) }
                    )
                    if index < invites.count - 1 {
                        Divider().background(AppColor.border).padding(.leading, 54)
                    }
                }
            }
            .background(AppColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
        }
    }
}

private struct GroupInviteRow: View {
    let invite:    GroupInvite
    let onAccept:  () -> Void
    let onDecline: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(AppColor.raised).frame(width: 36, height: 36)
                Image(systemName: "person.3.fill")
                    .font(.system(.caption))
                    .foregroundColor(AppColor.teal)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(invite.group?.name ?? "Group")
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundColor(AppColor.textMain)
                Text("Invited by \(invite.inviter?.label ?? "someone")")
                    .font(.system(.caption))
                    .foregroundColor(AppColor.textFaint)
                    .lineLimit(1)
            }
            Spacer()
            HStack(spacing: 8) {
                Button(action: onDecline) {
                    Text("Decline")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundColor(AppColor.textFaint)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(AppColor.raised)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Button(action: onAccept) {
                    Text("Join")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundColor(AppColor.background)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(AppColor.teal)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 12)
    }
}

// MARK: - Groups section (real data)

private struct GroupsSection: View {
    let items:       [GroupDisplayItem]
    let friendCount: Int
    let onTap:       (GroupDisplayItem) -> Void
    let onCreate:    () -> Void

    private var hasFriends: Bool { friendCount > 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Your Groups")

            if items.isEmpty {
                groupsEmptyState
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        GroupRow(item: item)
                            .contentShape(Rectangle())
                            .onTapGesture { onTap(item) }
                        if index < items.count - 1 {
                            Divider().background(AppColor.border).padding(.leading, 54)
                        }
                    }
                }
                .background(AppColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
            }

            Button(action: onCreate) {
                HStack(spacing: 8) {
                    Image(systemName: "plus").font(.system(.subheadline, weight: .semibold))
                    Text("Create New Group").font(.system(.subheadline, weight: .semibold))
                }
                .foregroundColor(AppColor.brakeOrange)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(AppColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.brakeOrange.opacity(0.3), lineWidth: 1))
            }
        }
    }

    private var groupsEmptyState: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(hasFriends ? AppColor.teal.opacity(0.12) : AppColor.raised)
                    .frame(width: 52, height: 52)
                Image(systemName: "person.3.fill")
                    .font(.system(.headline))
                    .foregroundColor(hasFriends ? AppColor.teal : AppColor.textFaint)
            }
            VStack(spacing: 4) {
                Text(hasFriends ? "Start a Group" : "Groups")
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundColor(AppColor.textMain)
                Text(hasFriends
                    ? "You have \(friendCount) friend\(friendCount == 1 ? "" : "s") on Apex. Create a group to run challenges and share activity together."
                    : "Add some friends first, then create a group to run challenges and track activity together.")
                    .font(.caption)
                    .foregroundColor(AppColor.textFaint)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .padding(.horizontal, 16)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(hasFriends ? AppColor.teal.opacity(0.25) : AppColor.border, lineWidth: 1)
        )
    }
}

private struct GroupRow: View {
    let item: GroupDisplayItem

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(AppColor.raised).frame(width: 36, height: 36)
                Image(systemName: "person.3.fill").font(.system(.caption)).foregroundColor(AppColor.textMuted)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.group.name)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundColor(AppColor.textMain)
                Text("\(item.memberCount) member\(item.memberCount == 1 ? "" : "s")")
                    .font(.system(.caption))
                    .foregroundColor(AppColor.textFaint)
                    .lineLimit(1)
            }
            Spacer()
            if item.role == .owner {
                Text("Owner")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(AppColor.brakeOrange)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(AppColor.brakeOrange.opacity(0.12))
                    .cornerRadius(4)
            }
            Image(systemName: "chevron.right").font(.system(.caption, weight: .medium)).foregroundColor(AppColor.textFaint)
        }
        .padding(.horizontal, 12).padding(.vertical, 12)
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
        .environmentObject(AppRouter())
}
