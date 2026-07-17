import SwiftUI
import NukeUI
import Nuke
import UIKit

struct ActiveGameView: View {
    @StateObject private var viewModel: ActiveGameViewModel
    @State private var previewedUserID: UUID?
    @State private var previewedSpot: SpotActivity?
    @State private var showActionConfirmation = false
    @State private var liveDotPulse = false
    /// Last-seen `totalPoints` per user — diffed against each new
    /// `leaderboard` snapshot to drive the score-delta flash. Refresh-
    /// triggered only (page open / pull-to-refresh / after logging your own
    /// spot), not live — there's no Realtime subscription on this screen.
    @State private var previousPoints: [UUID: Int] = [:]
    /// Users whose score just increased — cleared 1.5s after being added,
    /// see `handleLeaderboardChange`.
    @State private var flashingUserIDs: Set<UUID> = []
    /// Which podium ranks (1/2/3) have played their entrance yet — see
    /// `triggerPodiumEntrance`.
    @State private var revealedRanks: Set<Int> = []
    /// Guards `triggerPodiumEntrance` so it plays once per time this screen
    /// is opened, not on every pull-to-refresh.
    @State private var hasAnimatedPodiumEntrance = false
    @Environment(\.dismiss) private var dismiss

    init(gameID: UUID) {
        _viewModel = StateObject(wrappedValue: ActiveGameViewModel(gameID: gameID))
    }

    var body: some View {
        ZStack {
            GC.bg.ignoresSafeArea()

            if viewModel.isLoading && viewModel.details == nil {
                loadingOverlay
            } else if let details = viewModel.details {
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        backButton

                        header(details.game)

                        if details.game.status == .completed {
                            completedBanner(details.game)
                        }

                        if viewModel.needsToJoin {
                            joinBanner
                        }

                        if let myEntry = viewModel.myLeaderboardEntry {
                            progressAndLeaderboardCard(myEntry, game: details.game, leaderboard: details.leaderboard)
                        }

                        if let myEntry = viewModel.myLeaderboardEntry {
                            mySpotsEntryCard(myEntry, game: details.game)
                        }

                        recentSpotsSection(details.recentSpots)
                        participantsSection(details.participants)

                        if let errorMessage = viewModel.errorMessage {
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundColor(GC.orange)
                        }

                        if let participant = viewModel.myParticipant,
                           participant.participant.status == .joined {
                            actionButton
                        }

                        Spacer(minLength: 24)
                    }
                    .padding(16)
                }
            } else if let errorMessage = viewModel.errorMessage {
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundColor(GC.textMuted)
                    .padding(24)
            }
        }
        // The entire nav bar is hidden, not just its title — the system
        // back chevron is fixed chrome too (iOS 26's own circular glass
        // button, not custom code here), and the whole point of this pass
        // was nothing stays pinned while scrolling. `backButton` below is
        // the in-content replacement — it scrolls away like everything
        // else. Edge-swipe-to-go-back still works either way; that gesture
        // belongs to the navigation controller, not the bar's visibility.
        .toolbar(.hidden, for: .navigationBar)
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
        .sheet(item: $previewedUserID) { userID in
            ProfilePreviewView(userID: userID)
        }
        .sheet(item: $previewedSpot) { spotActivity in
            GameSpotDetailSheet(spotActivity: spotActivity)
        }
        .onChange(of: viewModel.didLeaveOrDeleteGame) { _, didLeaveOrDelete in
            if didLeaveOrDelete { dismiss() }
        }
    }

    /// Shown while the initial `fetchGameDetails` round-trip (players,
    /// leaderboard, recent qualifying spots) is still in flight — joining
    /// a lobby fetches noticeably more than a typical screen, so this
    /// leans on a full-screen dark blur + a labeled spinner rather than a
    /// bare `ProgressView`, to read as "working on it" instead of a stall.
    private var loadingOverlay: some View {
        ZStack {
            Rectangle()
                .fill(.thinMaterial)
                .ignoresSafeArea()
            Color.black.opacity(0.35)
                .ignoresSafeArea()
            AppSpinner(size: 52, message: "Syncing lobby details…")
        }
    }

    // MARK: - Back button

    /// In-content replacement for the hidden system back button — see the
    /// `.toolbar(.hidden, for: .navigationBar)` comment in `body`.
    /// Approximates iOS 26's own circular glass back-button look so it
    /// reads as "the same button, just not pinned" rather than a different
    /// control.
    private var backButton: some View {
        Button {
            dismiss()
        } label: {
            Image(systemName: "chevron.left")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(GC.textMain)
                .frame(width: 36, height: 36)
                .background(.thinMaterial, in: Circle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Header

    private func header(_ game: Game) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(game.title)
                    .font(.largeTitle.bold())
                    .foregroundColor(GC.textMain)
                // Very minimal on purpose — just enough that a joining
                // player knows which mode they're in. Repeat policy is
                // meaningless for "first to a rarity" games (see
                // GameRepeatPolicy's doc comment), so this only shows for
                // the win condition it actually applies to.
                if game.winCondition == .mostPointsByEndTime {
                    Text("\(game.repeatPolicy.displayName) Mode")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(GC.orangeText)
                }
            }
            Spacer()
            if game.status == .active {
                liveBadge
            }
        }
    }

    private var liveBadge: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(GC.orange)
                .frame(width: 7, height: 7)
                .opacity(liveDotPulse ? 0.4 : 1)
                .onAppear {
                    withAnimation(.easeInOut(duration: 0.75).repeatForever(autoreverses: true)) {
                        liveDotPulse = true
                    }
                }
            Text("LIVE")
                .font(.caption.weight(.bold))
                .foregroundColor(GC.textMain)
                .kerning(0.4)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(GC.orange.opacity(0.16))
        .clipShape(Capsule())
        .overlay(Capsule().stroke(GC.orange.opacity(0.4), lineWidth: 1))
    }

    private func completedBanner(_ game: Game) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Game over")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(GC.textMain)
            if let winnerName = winnerDisplayName(game) {
                Text("\(winnerName) won.")
                    .font(.caption)
                    .foregroundColor(GC.textMuted)
            } else {
                Text("Nobody scored before this one ended.")
                    .font(.caption)
                    .foregroundColor(GC.textMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(GC.orange.opacity(0.12))
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.orange.opacity(0.4), lineWidth: 1))
    }

    private func winnerDisplayName(_ game: Game) -> String? {
        guard let winnerID = game.winnerUserID else { return nil }
        return viewModel.details?.participants.first { $0.participant.userID == winnerID }?.displayLabel
    }

    private var joinBanner: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("You're invited")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(GC.textMain)
            Text("Join to start scoring — spots you've already logged won't count, only ones from the moment you join.")
                .font(.caption)
                .foregroundColor(GC.textMuted)

            Button {
                Task { await viewModel.join() }
            } label: {
                if viewModel.isJoining {
                    ProgressView().tint(GC.bg)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(GC.orange)
                        .cornerRadius(8)
                } else {
                    Text("Join game")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(GC.bg)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(GC.orange)
                        .cornerRadius(8)
                }
            }
            .disabled(viewModel.isJoining)
        }
        .padding(14)
        .background(GC.bg)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.orange.opacity(0.3), lineWidth: 1))
    }

    // MARK: - Progress + Leaderboard (merged)

    /// "Your progress" and "Leaderboard" used to be two separately-bordered
    /// cards stacked on top of each other — merged into one seamless card
    /// (single outer bezel, a thin divider between sections instead of a
    /// second card boundary). The interactive points-over-time chart that
    /// used to live here has moved entirely to `GameLeaderboardView`
    /// (reached via "View full leaderboard" below) — this card only shows
    /// the live point count and the top of the leaderboard now.
    private func progressAndLeaderboardCard(
        _ entry: GameLeaderboardEntry, game: Game, leaderboard: [GameLeaderboardEntry]
    ) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Your progress")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(GC.green)
                    .textCase(.uppercase)
                    .kerning(0.4)
                Spacer()
                countdownRow(game)
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                CountUpNumberText(
                    value: entry.totalPoints,
                    font: .system(size: 40, weight: .bold).monospacedDigit(),
                    color: GC.orange
                )
                Text("pts")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(GC.textMuted)
            }

            if let endsAt = game.endsAt {
                Text("Ends \(endsAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundColor(GC.textFaint)
            }

            Divider().background(GC.orange.opacity(0.2))

            sectionTitle("Leaderboard")

            if leaderboard.isEmpty {
                Text("No participants yet.")
                    .font(.caption)
                    .foregroundColor(GC.textFaint)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(leaderboard.prefix(3).enumerated()), id: \.element.id) { index, rowEntry in
                        podiumRow(rowEntry, rank: index + 1)
                    }

                    if let myRank = leaderboard.firstIndex(where: { $0.userID == entry.userID }), myRank >= 3 {
                        Divider().background(GC.orange.opacity(0.2)).padding(.vertical, 2)
                        pinnedRankRow(entry, rank: myRank + 1)
                    }
                }
            }

            viewFullLeaderboardButton(game: game)
        }
        .padding(18)
        .background(GC.bg)
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(
                    LinearGradient(
                        colors: [GC.orange.opacity(0.75), GC.orange.opacity(0.35), GC.orange.opacity(0.75)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ),
                    lineWidth: 2
                )
        )
        .onChange(of: leaderboard) { _, newValue in handleLeaderboardChange(newValue) }
        .onAppear {
            handleLeaderboardChange(leaderboard)
            triggerPodiumEntrance()
        }
    }

    /// Always shown, regardless of participant count — the full ranked
    /// list (real 1st/2nd/3rd emphasis, a highlighted "you" row, and the
    /// interactive points chart) lives entirely on `GameLeaderboardView`
    /// now; this is just the doorway to it.
    private func viewFullLeaderboardButton(game: Game) -> some View {
        NavigationLink {
            GameLeaderboardView(gameID: game.id)
        } label: {
            HStack(spacing: 8) {
                Text("View full leaderboard")
                    .font(.subheadline.weight(.bold))
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
            }
            .foregroundColor(GC.bg)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(GC.orange.opacity(0.85))
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
    }

    /// The countdown ring + "Ends in Xd Yh" text, sharing one `TimelineView`
    /// tick so both stay in lockstep (a red ring with an amber-colored
    /// label reading the same countdown would look like a bug). `nil` for
    /// non-timed games (`endsAt == nil`), matching the existing guard this
    /// row replaces.
    @ViewBuilder
    private func countdownRow(_ game: Game) -> some View {
        if let endsAt = game.endsAt {
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let totalDuration = max(endsAt.timeIntervalSince(game.startsAt), 1)
                let remaining = endsAt.timeIntervalSince(context.date)
                let fraction = min(max(remaining / totalDuration, 0), 1)
                let isUrgent = remaining < 3600

                HStack(spacing: 6) {
                    RingCountdownGauge(fraction: fraction, isUrgent: isUrgent)
                    if let timeRemainingLabel = game.timeRemainingLabel {
                        Text("Ends in \(timeRemainingLabel)")
                            .font(.caption.weight(.medium))
                            .foregroundColor(isUrgent ? GC.red : GC.amber)
                    }
                }
            }
        }
    }

    /// Its own fully separate card, not nested inside
    /// `progressAndLeaderboardCard` — an earlier pass made this a tiny
    /// caption-sized row buried in that card specifically to stay minimal,
    /// which ended up reading as too easy to miss entirely. See
    /// `GameSpotsTile` for the tile itself (fanned silhouette chips +
    /// dominant claimed-car stat) — this just supplies the entry's live
    /// count. The full, sortable list still lives on its own screen
    /// (`MySpotsView`), not expanded inline.
    private func mySpotsEntryCard(_ entry: GameLeaderboardEntry, game: Game) -> some View {
        GameSpotsTile(game: game, qualifyingSpotCount: entry.qualifyingSpotCount)
    }

    // MARK: - Leaderboard

    /// Diffs each entry's `totalPoints` against the last-seen value in
    /// `previousPoints` and flags an increase for the score-delta flash —
    /// refresh-triggered only (see `flashingUserIDs`'s doc comment), and a
    /// no-op (no flash) the first time a user is ever seen, since there's
    /// no prior value to compare against.
    private func handleLeaderboardChange(_ entries: [GameLeaderboardEntry]) {
        for entry in entries {
            if let prior = previousPoints[entry.userID], entry.totalPoints > prior {
                let userID = entry.userID
                flashingUserIDs.insert(userID)
                Task {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    flashingUserIDs.remove(userID)
                }
            }
            previousPoints[entry.userID] = entry.totalPoints
        }
    }

    /// Plays the podium's entrance once per screen-open: 3rd, then 2nd,
    /// then 1st slide in from the trailing edge (~0.4s each, ~0.5s apart —
    /// "counting up to the winner"), each row's own `CountUpNumberText`
    /// handling its points count-up at the same time, plus a light haptic
    /// tick as each one lands. Guarded by `hasAnimatedPodiumEntrance` so
    /// pull-to-refresh doesn't replay it.
    private func triggerPodiumEntrance() {
        guard !hasAnimatedPodiumEntrance else { return }
        hasAnimatedPodiumEntrance = true
        for (step, rank) in [3, 2, 1].enumerated() {
            Task {
                try? await Task.sleep(nanoseconds: UInt64(step) * 500_000_000)
                withAnimation(.easeOut(duration: 0.4)) {
                    revealedRanks.insert(rank)
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
            }
        }
    }

    /// Top-3 podium row — rank conveyed by an orange ring around the
    /// avatar (full brightness/thicker for 1st, progressively dimmer for
    /// 2nd/3rd) instead of a numbered chip. Orange is used ONLY for rank
    /// here, never rarity. No ambient animation on the rank-1 row itself.
    /// Slides in from the trailing edge on first appearance — see
    /// `triggerPodiumEntrance`.
    private func podiumRow(_ entry: GameLeaderboardEntry, rank: Int) -> some View {
        let isMe = entry.userID == viewModel.currentUserID
        let isFlashing = flashingUserIDs.contains(entry.userID)
        let ringOpacity: Double = rank == 1 ? 1.0 : (rank == 2 ? 0.55 : 0.3)
        let ringWidth: CGFloat = rank == 1 ? 3 : 2
        let isRevealed = revealedRanks.contains(rank)

        return HStack(spacing: 12) {
            AvatarView(
                displayName: entry.displayName,
                username: entry.username,
                avatarURL: entry.avatarURL,
                size: 32,
                onTap: { previewedUserID = entry.userID }
            )
            .overlay(
                Circle()
                    .stroke(GC.orange.opacity(ringOpacity), lineWidth: ringWidth)
                    .frame(width: 38, height: 38)
            )
            // Kills `AvatarView`'s own internal image-load crossfade
            // (`.animation(.easeInOut(duration: 0.25))` on its `LazyImage`)
            // for just this instance, without touching that shared
            // component. Without this, an avatar whose photo hadn't
            // finished loading yet would slide in as the initials badge and
            // then separately crossfade to the real photo moments later —
            // reading as "the photo pops into the slot" instead of
            // traveling with the row. Scoped to this subtree only, so the
            // row's own `.offset`/`.opacity` slide (applied further down
            // this same chain) is unaffected.
            .transaction { $0.animation = nil }
            HStack(spacing: 4) {
                Text(entry.displayLabel)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(GC.textMain)
                if isMe {
                    Text("You")
                        .font(.caption.weight(.medium))
                        .foregroundColor(GC.textFaint)
                }
                if entry.participantStatus == .invited {
                    Text("invited")
                        .font(.caption2.weight(.medium))
                        .foregroundColor(GC.textFaint)
                }
            }
            Spacer()
            HStack(spacing: 4) {
                // `isRevealed ? entry.totalPoints : 0` — `CountUpNumberText`
                // already animates on `value` changes, so flipping 0→real
                // value the instant `isRevealed` goes true (via
                // `revealedRanks`'s stagger) starts the count-up in lockstep
                // with the slide-in, no separate trigger needed.
                CountUpNumberText(
                    value: isRevealed ? entry.totalPoints : 0,
                    font: .title3.weight(.bold),
                    color: isFlashing ? GC.orange : GC.textMain,
                    duration: 0.4
                )
                if isFlashing {
                    Image(systemName: "arrow.up")
                        .font(.caption.weight(.bold))
                        .foregroundColor(GC.orange)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 1.5), value: isFlashing)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(rank == 1 ? GC.orange.opacity(0.14) : GC.bg)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.orange.opacity(rank == 1 ? 0.4 : 0.25), lineWidth: 1))
        .opacity(isRevealed ? 1 : 0)
        .offset(x: isRevealed ? 0 : 48)
    }

    /// The current user's own rank/score, pinned below the podium when
    /// they're outside the top 3 — a single compact line ("7 · arnav ·
    /// 412"), not a full row, so it stays visible without competing with
    /// the podium for attention.
    private func pinnedRankRow(_ entry: GameLeaderboardEntry, rank: Int) -> some View {
        HStack(spacing: 6) {
            Text("\(rank)")
                .font(.subheadline.weight(.bold))
                .foregroundColor(GC.textFaint)
            Text("·")
                .foregroundColor(GC.textFaint)
            Text(entry.displayLabel)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(GC.textMain)
            Text("·")
                .foregroundColor(GC.textFaint)
            Text("\(entry.totalPoints)")
                .font(.subheadline.weight(.bold))
                .foregroundColor(GC.orange)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
    }

    // MARK: - Recent qualifying spots

    /// Spots with no known location ("Unknown area" in `qualifyingSpotRow`'s
    /// own text) are filtered out here specifically — display-only, not a
    /// data change: the spot still exists, still counts for points, and
    /// still shows up in the Game Spots collection page. Filtering *before*
    /// `.prefix(5)`, not after, so an unknown-location spot never silently
    /// shrinks this list below 5 rows when more known-location ones exist
    /// further back in the already-fetched buffer.
    private func recentSpotsSection(_ spots: [GameQualifyingSpot]) -> some View {
        let knownLocationSpots = spots.filter { !($0.locationLabel?.isEmpty ?? true) }
        return VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Recent qualifying spots")
            if knownLocationSpots.isEmpty {
                emptySpotsCard("No qualifying spots yet. Go spot something!")
            } else {
                VStack(spacing: 10) {
                    ForEach(knownLocationSpots.prefix(5)) { spot in
                        qualifyingSpotRow(spot)
                    }
                }
            }
        }
    }

    private func qualifyingSpotRow(_ spot: GameQualifyingSpot) -> some View {
        Button {
            previewedSpot = spotActivity(for: spot)
        } label: {
            HStack(spacing: 12) {
                spotThumbnail(spot)

                VStack(alignment: .leading, spacing: 4) {
                    Text("+\(spot.pointsCounted) POINT\(spot.pointsCounted == 1 ? "" : "S")")
                        .font(.caption2.weight(.bold))
                        .foregroundColor(GC.green)
                        .kerning(0.3)
                    HStack(spacing: 6) {
                        Text(spot.displayTitle)
                            .font(.headline.weight(.semibold))
                            .foregroundColor(GC.textMain)
                            .lineLimit(1)
                        if let tier = spot.rarityTier {
                            Text(tier.displayName.uppercased())
                                .font(.caption2.weight(.bold))
                                .foregroundColor(tier.badgeColor)
                                .kerning(0.3)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(tier.badgeColor.opacity(0.16))
                                .clipShape(Capsule())
                        }
                    }
                    Text("Spotted by \(spot.spotterLabel) · \(timeAgoLabel(spot.createdAt)) · \(spot.locationLabel ?? "Unknown area")")
                        .font(.caption)
                        .foregroundColor(GC.textFaint)
                }

                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(GC.textFaint)
            }
            .padding(12)
            .padding(.leading, 4)
            .background(GC.bg)
            .overlay(alignment: .leading) { RarityStripe(tier: spot.rarityTier) }
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.orange.opacity(0.3), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    /// Builds a `SpotActivity` from `GameQualifyingSpot`'s own fields, for
    /// `ActivityCarSpotCard`'s detail sheet. `id` must be the spot's real
    /// `activities.id`, not `spot.entryID` (a `game_spot_entries.id`) or
    /// `spot.spotID` — comments key off `activities.id` specifically, and
    /// `ActivityCarSpotCard`'s detail layout always wires up a live,
    /// writable comment thread against whatever id it's given; a fabricated
    /// id doesn't crash, but it would silently show zero comments and fail
    /// to post new ones (the `activity_comments.activity_id` foreign key
    /// requires a real row). `viewModel.activityIDsBySpot` is the same
    /// batched-lookup-with-graceful-fallback pattern
    /// `GarageViewModel.activityIDsBySpot` already uses for exactly this.
    /// This view has no spotter avatar (the game view was never joined for
    /// one), so the card falls back to its own initials badge for that —
    /// not a crash risk, see `ActivityCarSpotCard`'s own nil-handling.
    /// Caption and rarity/year/top-speed stats *are* available now (see
    /// `game_qualifying_spots`'s `note`/`production_start_year`/
    /// `top_speed_mph` columns), so those render for real instead of
    /// falling back to placeholders.
    private func spotActivity(for spot: GameQualifyingSpot) -> SpotActivity {
        SpotActivity(
            id: viewModel.activityIDsBySpot[spot.spotID] ?? spot.spotID,
            spot: Spot(
                id: spot.spotID, spotterID: spot.userID, make: spot.make, model: spot.model,
                year: spot.year, imageURL: spot.imageURL, locationLabel: spot.locationLabel,
                note: spot.note, spottedAt: spot.createdAt,
                carDefinition: spot.rarityTier.map {
                    SpotCarDefinitionSummary(
                        rarityTier: $0,
                        productionStartYear: spot.productionStartYear,
                        topSpeedMph: spot.topSpeedMph
                    )
                }
            ),
            actorID: spot.userID,
            personName: spot.spotterLabel,
            avatarURL: nil,
            timeAgo: timeAgoLabel(spot.createdAt)
        )
    }

    @ViewBuilder
    private func spotThumbnail(_ spot: GameQualifyingSpot) -> some View {
        let size: CGFloat = 56
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(GC.bg)

            if let urlString = spot.imageURL,
               let url = URL(string: urlString)?.supabaseThumbnail(width: Int(size), height: Int(size)) {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                    } else {
                        Image(systemName: "car.fill")
                            .foregroundColor(GC.textFaint)
                    }
                }
                .processors([ImageProcessors.Resize(size: CGSize(width: size * 2, height: size * 2))])
                .animation(.easeInOut(duration: 0.2))
            } else {
                Image(systemName: "car.fill")
                    .foregroundColor(GC.textFaint)
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(spot.rarityTier?.badgeColor ?? GC.orange.opacity(0.3), lineWidth: spot.rarityTier != nil ? 1.5 : 1)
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

    private func emptySpotsCard(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundColor(GC.textFaint)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(GC.bg)
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(GC.orange.opacity(0.3), lineWidth: 1))
    }

    // MARK: - Participants

    private func participantsSection(_ participants: [GameParticipantProfile]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Participants · \(participants.count)")
            ParticipantsRow(participants: participants) { userID in
                previewedUserID = userID
            }
        }
    }

    // MARK: - Action button

    /// Ghost/outline treatment (red border, transparent fill, red text) for
    /// both the owner's Delete and non-owner's Leave — a destructive,
    /// rarely-used action shouldn't visually compete with the points card
    /// for "most eye-catching element on the page," which the old filled-
    /// orange block did.
    private var actionButton: some View {
        Button {
            showActionConfirmation = true
        } label: {
            if viewModel.isLeavingOrDeleting {
                ProgressView().tint(GC.red)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.red.opacity(0.5), lineWidth: 1))
            } else {
                Text(viewModel.isOwner ? "Delete Game" : "Leave Game")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(GC.red)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.red.opacity(0.5), lineWidth: 1))
            }
        }
        .disabled(viewModel.isLeavingOrDeleting)
        .alert(
            viewModel.isOwner ? "Delete this game?" : "Leave this game?",
            isPresented: $showActionConfirmation
        ) {
            Button("Cancel", role: .cancel) {}
            Button(viewModel.isOwner ? "Delete" : "Leave", role: .destructive) {
                Task {
                    if viewModel.isOwner {
                        await viewModel.deleteGame()
                    } else {
                        await viewModel.leaveGame()
                    }
                }
            }
        } message: {
            Text(viewModel.isOwner
                 ? "This deletes the game for everyone and can't be undone."
                 : "You'll stop appearing on the leaderboard and can't rejoin.")
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.bold())
            .foregroundColor(GC.textMain)
    }
}

/// Participant chips (avatar + name) for the Participants section — a
/// tight horizontal row of small, uniform capsules. Only the first 3 are
/// shown; anything past that collapses into a single non-interactive
/// "+X more" capsule rather than letting the row grow unbounded.
private struct ParticipantsRow: View {
    let participants: [GameParticipantProfile]
    let onTapAvatar: (UUID) -> Void

    private let visibleLimit = 3

    private var visible: [GameParticipantProfile] { Array(participants.prefix(visibleLimit)) }
    private var overflowCount: Int { max(0, participants.count - visibleLimit) }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(visible) { participant in
                    HStack(spacing: 6) {
                        AvatarView(
                            displayName: participant.profile.displayName,
                            username: participant.profile.username,
                            avatarURL: participant.profile.avatarURL,
                            size: 20,
                            onTap: { onTapAvatar(participant.participant.userID) }
                        )
                        Text(participant.displayLabel)
                            .font(.caption.weight(.medium))
                            .foregroundColor(GC.textMuted)
                            .lineLimit(1)
                        if participant.participant.status == .invited {
                            Text("invited")
                                .font(.caption2.weight(.medium))
                                .foregroundColor(GC.textFaint)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(GC.bg)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(GC.orange.opacity(0.3), lineWidth: 1))
                }

                if overflowCount > 0 {
                    Text("+\(overflowCount) more")
                        .font(.caption.weight(.medium))
                        .foregroundColor(GC.textFaint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(GC.bg)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(GC.orange.opacity(0.3), lineWidth: 1))
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        ActiveGameView(gameID: UUID())
    }
}
