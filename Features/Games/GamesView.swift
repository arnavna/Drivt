import SwiftUI
import Supabase

/// A second `navigationPath` destination type alongside the plain `UUID`
/// one (→ `ActiveGameView`) — lets "View full leaderboard" push
/// `GameLeaderboardView` directly on the same `NavigationStack` without
/// disturbing every other `navigationPath.append(gameID)` call site (invite
/// acceptance, starting a game, deep links), which all still mean "open the
/// active game page."
struct LeaderboardRoute: Hashable {
    let gameID: UUID
}

struct GamesView: View {
    @EnvironmentObject private var router: AppRouter
    @StateObject private var gamesViewModel = GamesViewModel()
    @StateObject private var groupsViewModel = GroupsViewModel()

    @State private var isShowingStartGame = false
    @State private var navigationPath = NavigationPath()
    @State private var currentUserID: UUID?
    @State private var previewedUserID: UUID?
    @State private var previewedSpot: SpotActivity?
    @State private var selectedGroup: GroupDisplayItem?
    @State private var showCreateGroup = false
    @State private var showSettings = false

    var body: some View {
        NavigationStack(path: $navigationPath) {
            ZStack {
                GC.bg.ignoresSafeArea()

                ScrollView {
                    // No shared inter-section spacing — each block below owns
                    // its own top padding, matching that block's exact
                    // margin-top in the reference, rather than one uniform
                    // gap approximating several different spec values.
                    VStack(alignment: .leading, spacing: 0) {

                        // Header — no bell: nothing real for it to open once
                        // invites live inline below (see NotificationService,
                        // which only ever writes rows today, never reads them).
                        HStack {
                            Text("Games")
                                .font(.system(size: 32, weight: .heavy))
                                .tracking(-0.6)
                                .foregroundColor(GC.textMain)
                            Spacer()
                            Button {
                                showSettings = true
                            } label: {
                                Image(systemName: "gearshape")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundColor(GC.textMuted)
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.top, 6)
                        .padding(.bottom, 20)

                        // Pending game invites — always visible above
                        // everything else, never buried behind a tap. Not
                        // part of the reference (no backing state to show
                        // it), so there's no spec gap to match here.
                        if !gamesViewModel.pendingInvites.isEmpty {
                            VStack(spacing: 10) {
                                ForEach(gamesViewModel.pendingInvites) { invite in
                                    GameInviteCard(
                                        invite: invite,
                                        onAccept: { Task { await gamesViewModel.acceptInvite(invite) } },
                                        onDecline: { Task { await gamesViewModel.declineInvite(invite) } }
                                    )
                                }
                            }
                            .padding(.horizontal, 20)
                            .padding(.bottom, 20)
                        }

                        // Featured/no-game hero — margin-top: 4px in the reference.
                        nowPlayingSection
                            .padding(.horizontal, 20)
                            .padding(.top, 4)

                        if !groupsViewModel.groupInvites.isEmpty {
                            GroupInviteSection(
                                invites:   groupsViewModel.groupInvites,
                                onAccept:  { i in Task { await groupsViewModel.acceptGroupInvite(i) } },
                                onDecline: { i in Task { await groupsViewModel.declineGroupInvite(i) } }
                            )
                            .padding(.horizontal, 20)
                            .padding(.top, 22)
                        }

                        // "Your Groups" label — margin-top: 26px in the reference.
                        GroupsSection(
                            items:    groupsViewModel.groups,
                            onTap:    { selectedGroup = $0 },
                            onCreate: { showCreateGroup = true }
                        )
                        .padding(.horizontal, 20)
                        .padding(.top, 26)

                        Spacer(minLength: 40)
                    }
                    .padding(.vertical, 8)
                }
            }
            .navigationDestination(for: UUID.self) { gameID in
                ActiveGameView(gameID: gameID)
            }
            .navigationDestination(for: LeaderboardRoute.self) { route in
                GameLeaderboardView(gameID: route.gameID)
            }
        }
        .task {
            currentUserID = try? await supabase.auth.session.user.id
            async let gamesTask: () = gamesViewModel.loadIfStale()
            async let groupsTask: () = groupsViewModel.loadIfStale()
            _ = await (gamesTask, groupsTask)
        }
        .onChange(of: router.pendingGameID) { _, gameID in
            guard let gameID else { return }
            navigationPath.append(gameID)
            router.pendingGameID = nil
        }
        .onChange(of: router.pendingLeaderboardGameID) { _, gameID in
            guard let gameID else { return }
            navigationPath.append(LeaderboardRoute(gameID: gameID))
            router.pendingLeaderboardGameID = nil
        }
        .onAppear {
            if let gameID = router.pendingGameID {
                navigationPath.append(gameID)
                router.pendingGameID = nil
            }
            if let gameID = router.pendingLeaderboardGameID {
                navigationPath.append(LeaderboardRoute(gameID: gameID))
                router.pendingLeaderboardGameID = nil
            }
        }
        .sheet(isPresented: $isShowingStartGame) {
            StartGameFlowView { game in
                isShowingStartGame = false
                Task { await gamesViewModel.load() }
                navigationPath.append(game.id)
            }
        }
        .sheet(item: $previewedUserID) { userID in
            ProfilePreviewView(userID: userID)
        }
        .sheet(item: $previewedSpot) { spotActivity in
            GameSpotDetailSheet(spotActivity: spotActivity)
        }
        .sheet(isPresented: $showCreateGroup) {
            CreateGroupView(
                friends:  groupsViewModel.acceptedFriends,
                onCreate: { name, ids in Task { await groupsViewModel.createGroup(name: name, inviteFriendIDs: ids) } }
            )
        }
        .sheet(item: $selectedGroup, onDismiss: {
            Task { await groupsViewModel.load() }
        }) { item in
            NavigationStack {
                GroupDetailView(group: item.group, userRole: item.role)
            }
        }
        .sheet(isPresented: $showSettings, onDismiss: {
            // `loadIfStale()`, not `load()` — Settings changes nothing this
            // page actually renders (no profile/avatar shown here), so an
            // unconditional reload was just forcing an unnecessary network
            // round-trip (and, via the `nowPlayingSection` gate above, a
            // full spinner takeover) on every single dismiss. Respecting
            // the cooldown here still catches the rare case where a fresh
            // reload actually is due.
            Task { await gamesViewModel.loadIfStale() }
        }) {
            SettingsView()
        }
        .alert("Error", isPresented: Binding(
            get:  { gamesViewModel.errorMessage != nil },
            set:  { if !$0 { gamesViewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { gamesViewModel.errorMessage = nil }
        } message: {
            Text(gamesViewModel.errorMessage ?? "")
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

    /// Strictly binary, matching `Games Screen.dc.html`: has an active
    /// Spot Race game, or doesn't. The old weekly-Challenge fallback
    /// (`ChallengeViewModel`/`NowPlayingCard`/`ChallengeStatusCard`) no
    /// longer shows here — the reference has no room for a third state,
    /// and product decision was to drop it from this page rather than
    /// force it in. Those files are untouched, just no longer referenced.
    @ViewBuilder
    private var nowPlayingSection: some View {
        // Gated on having nothing to show yet, not just `isLoading` — a
        // background revalidation (`loadIfStale()`/Settings-dismiss) also
        // sets `isLoading`, and blanking already-painted cached content
        // back to a spinner on every one of those would defeat the whole
        // point of `GamesCache`'s stale-while-revalidate pattern (same
        // fix as `CrewMapView.isMapLoading`).
        if gamesViewModel.isLoading && gamesViewModel.featuredGame == nil && gamesViewModel.completedGames.isEmpty {
            AppSpinner(size: 44, message: "Loading…")
                .frame(maxWidth: .infinity)
                .padding(.vertical, 20)

        } else if let featured = gamesViewModel.featuredGame {
            // 26pt gap — "Most Recent Spot" label's own margin-top in the reference.
            VStack(spacing: 26) {
                SpotRaceActiveGameCard(
                    game: featured,
                    leaderboardEntries: gamesViewModel.asLeaderboardEntries(currentUserID: currentUserID),
                    onTapAvatar: { previewedUserID = $0 },
                    onTapCard: { navigationPath.append(featured.id) },
                    onSeeFullLeaderboard: { navigationPath.append(LeaderboardRoute(gameID: featured.id)) }
                )
                if let latestSpot = gamesViewModel.latestKnownLocationSpot {
                    Button {
                        previewedSpot = spotActivity(for: latestSpot)
                    } label: {
                        MostRecentSpotCard(spot: latestSpot)
                    }
                    .buttonStyle(.plain)
                }
            }

        } else {
            // Same nesting as the reference: Past Games lives directly
            // under the "start one" hero, only in the no-active-game state.
            VStack(alignment: .leading, spacing: 22) {
                StartSpotRaceCard(onStart: { isShowingStartGame = true })
                if !gamesViewModel.completedGames.isEmpty {
                    PastGamesSection(
                        games: gamesViewModel.completedGames,
                        currentUserID: currentUserID,
                        onExpand: { gameID in await gamesViewModel.fetchPastGameLeaderboard(gameID: gameID) }
                    )
                }
            }
        }
    }

    /// Builds a `SpotActivity` from `GameQualifyingSpot`'s own fields, for
    /// `MostRecentSpotCard`'s detail sheet — same conversion and same
    /// reasoning as `ActiveGameView.spotActivity(for:)`: `id` must be the
    /// spot's real `activities.id` (from `gamesViewModel.activityIDsBySpot`),
    /// not `spot.spotID`, or comments silently break.
    private func spotActivity(for spot: GameQualifyingSpot) -> SpotActivity {
        SpotActivity(
            id: gamesViewModel.activityIDsBySpot[spot.spotID] ?? spot.spotID,
            spot: Spot(
                id: spot.spotID, spotterID: spot.userID, make: spot.make, model: spot.model,
                year: spot.year, imageURL: spot.imageURL, locationLabel: spot.locationLabel,
                spottedAt: spot.createdAt
            ),
            actorID: spot.userID,
            personName: spot.spotterLabel,
            avatarURL: nil,
            timeAgo: timeAgoLabel(spot.createdAt)
        )
    }

    private func timeAgoLabel(_ date: Date) -> String {
        let seconds = max(0, Date().timeIntervalSince(date))
        let minutes = Int(seconds / 60)
        let hours = minutes / 60
        let days = hours / 24
        if days > 0 { return "\(days)d ago" }
        if hours > 0 { return "\(hours)h ago" }
        if minutes > 0 { return "\(minutes)m ago" }
        return "just now"
    }
}

// MARK: - Section Header

private struct SectionHeader: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .bold))
            .foregroundColor(GC.textOnDark(0.4))
            .textCase(.uppercase)
            .kerning(0.6)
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
                    .foregroundColor(GC.teal)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(GC.teal.opacity(0.15))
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
                        Divider().background(GC.overlay(0.07)).padding(.leading, 54)
                    }
                }
            }
            .background(GC.overlay(0.035))
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(GC.overlay(0.07), lineWidth: 1))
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
                Circle().fill(GC.overlay(0.06)).frame(width: 36, height: 36)
                Image(systemName: "person.2.fill")
                    .font(.system(.caption))
                    .foregroundColor(GC.teal)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(invite.group?.name ?? "Group")
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundColor(GC.textMain)
                Text("Invited by \(invite.inviter?.label ?? "someone")")
                    .font(.system(.caption))
                    .foregroundColor(GC.textOnDark(0.4))
                    .lineLimit(1)
            }
            Spacer()
            HStack(spacing: 8) {
                Button(action: onDecline) {
                    Text("Decline")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundColor(GC.textOnDark(0.4))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(GC.overlay(0.06))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Button(action: onAccept) {
                    Text("Join")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundColor(GC.bg)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(GC.teal)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 12)
    }
}

// MARK: - Groups section (real data) — matches "Your Groups" in the reference

private struct GroupsSection: View {
    let items:    [GroupDisplayItem]
    let onTap:    (GroupDisplayItem) -> Void
    let onCreate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Your Groups")

            ForEach(items) { item in
                GroupRow(item: item)
                    .contentShape(Rectangle())
                    .onTapGesture { onTap(item) }
            }

            Button(action: onCreate) {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(GC.orange.opacity(0.14))
                            .frame(width: 40, height: 40)
                        Image(systemName: "plus")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(GC.orangeText)
                    }
                    Text("Create New Group")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(GC.orangeText)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .frame(height: 52)
                .background(GC.overlay(0.035))
                .cornerRadius(18)
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(GC.overlay(0.07), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }
}

private struct GroupRow: View {
    let item: GroupDisplayItem

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12)
                    .fill(GC.overlay(0.06))
                    .frame(width: 40, height: 40)
                Image(systemName: "person.2.fill")
                    .font(.system(size: 16))
                    .foregroundColor(GC.textOnDark(0.6))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.group.name)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(GC.textMain)
                Text("\(item.memberCount) member\(item.memberCount == 1 ? "" : "s")")
                    .font(.system(size: 13))
                    .foregroundColor(GC.textOnDark(0.5))
                    .lineLimit(1)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(GC.textOnDark(0.3))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(GC.overlay(0.035))
        .cornerRadius(18)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(GC.overlay(0.07), lineWidth: 1))
    }
}

// MARK: - Invite card (rendered inline at the top of the page)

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
                .foregroundColor(GC.textOnDark(0.5))

            Text(invite.game.winConditionSummary)
                .font(.caption.weight(.medium))
                .foregroundColor(GC.orangeText)

            HStack(spacing: 10) {
                Button(action: onDecline) {
                    Text("Decline")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(GC.textOnDark(0.4))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(GC.bg)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Button(action: onAccept) {
                    Text("Accept")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(GC.orange)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .background(GC.overlay(0.035))
        .cornerRadius(18)
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(GC.overlay(0.07), lineWidth: 1))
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
