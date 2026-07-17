import SwiftUI
import NukeUI
import Nuke

struct ActiveGameView: View {
    @StateObject private var viewModel: ActiveGameViewModel
    @State private var previewedUserID: UUID?
    @State private var previewedSpot: SpotActivity?
    @State private var showActionConfirmation = false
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
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        header(details.game)

                        if details.game.status == .completed {
                            completedBanner(details.game)
                        }

                        if viewModel.needsToJoin {
                            joinBanner
                        }

                        if let myEntry = viewModel.myLeaderboardEntry {
                            yourProgressCard(myEntry, game: details.game)
                        }

                        leaderboardSection(details.leaderboard)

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
        .navigationTitle(viewModel.details?.game.title ?? "Game")
        .navigationBarTitleDisplayMode(.inline)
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
                        .foregroundColor(GC.textFaint)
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
        .background(GC.raised)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.border, lineWidth: 1))
    }

    // MARK: - Your progress

    private func yourProgressCard(_ entry: GameLeaderboardEntry, game: Game) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Your progress")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(GC.textFaint)
                    .textCase(.uppercase)
                    .kerning(0.4)
                Spacer()
                if let timeRemainingLabel = game.timeRemainingLabel {
                    Text("Ends in \(timeRemainingLabel)")
                        .font(.caption.weight(.medium))
                        .foregroundColor(GC.amber)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(entry.totalPoints)")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundColor(GC.orange)
                Text("pts")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(GC.textMuted)
            }

            if let endsAt = game.endsAt {
                Divider().background(GC.border)
                Text("Ends \(endsAt.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundColor(GC.textFaint)
            }
        }
        .padding(16)
        .background(GC.raised)
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(GC.border, lineWidth: 1))
    }

    /// Its own fully separate card, not nested inside `yourProgressCard` —
    /// an earlier pass made this a tiny caption-sized row buried in that
    /// card specifically to stay minimal, which ended up reading as too
    /// easy to miss entirely. Orange-tinted (this app's own primary-
    /// action color, already used for buttons/live badges elsewhere in
    /// Games) so it reads as a real, tappable destination rather than
    /// another stat line. The full, sortable list still lives on its own
    /// screen (`MySpotsView`), not expanded inline — that part's unchanged,
    /// it's just the entry point into it that needed to be louder.
    private func mySpotsEntryCard(_ entry: GameLeaderboardEntry, game: Game) -> some View {
        NavigationLink {
            MySpotsView(gameID: game.id)
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(GC.orange.opacity(0.16))
                        .frame(width: 44, height: 44)
                    Image(systemName: "car.2.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(GC.orangeText)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Game Spots")
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(GC.textMain)
                    Text("\(entry.qualifyingSpotCount) car\(entry.qualifyingSpotCount == 1 ? "" : "s") claimed")
                        .font(.caption)
                        .foregroundColor(GC.textMuted)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(GC.orangeText)
            }
            .padding(16)
            .background(GC.orange.opacity(0.10))
            .cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(GC.orange.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Leaderboard

    private func leaderboardSection(_ entries: [GameLeaderboardEntry]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Leaderboard")
            VStack(spacing: 8) {
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    gameLeaderboardRow(entry, rank: index + 1)
                }
                if entries.isEmpty {
                    Text("No participants yet.")
                        .font(.caption)
                        .foregroundColor(GC.textFaint)
                        .padding(.vertical, 8)
                }
            }
        }
    }

    private func gameLeaderboardRow(_ entry: GameLeaderboardEntry, rank: Int) -> some View {
        let isMe = entry.userID == viewModel.currentUserID
        return HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(rank == 1 ? GC.gold : GC.surface)
                    .frame(width: 28, height: 28)
                Text("\(rank)")
                    .font(.caption.weight(.bold))
                    .foregroundColor(rank == 1 ? GC.goldText : GC.textFaint)
            }
            AvatarView(
                displayName: entry.displayName,
                username: entry.username,
                avatarURL: entry.avatarURL,
                size: 32,
                onTap: { previewedUserID = entry.userID }
            )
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
            Text("\(entry.totalPoints)")
                .font(.title3.weight(.bold))
                .foregroundColor(GC.textMain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(rank == 1 ? GC.orange.opacity(0.14) : GC.raised)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(rank == 1 ? GC.orange.opacity(0.35) : GC.border, lineWidth: 1))
    }

    // MARK: - Recent qualifying spots

    private func recentSpotsSection(_ spots: [GameQualifyingSpot]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionTitle("Recent qualifying spots")
            if spots.isEmpty {
                emptySpotsCard("No qualifying spots yet. Go spot something!")
            } else {
                VStack(spacing: 10) {
                    ForEach(spots.prefix(5)) { spot in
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
            .background(GC.raised)
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(GC.border, lineWidth: 1))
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
    /// This view otherwise has no spotter avatar/note/rarity-stats data
    /// (the game view was never joined for those), so the card falls back
    /// to its own built-in placeholders (initials badge, "No notes added,"
    /// no stats block) for those — none of that is a crash risk, see
    /// `ActivityCarSpotCard`'s own nil-handling.
    private func spotActivity(for spot: GameQualifyingSpot) -> SpotActivity {
        SpotActivity(
            id: viewModel.activityIDsBySpot[spot.spotID] ?? spot.spotID,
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

    @ViewBuilder
    private func spotThumbnail(_ spot: GameQualifyingSpot) -> some View {
        let size: CGFloat = 56
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(GC.surface)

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
            .background(GC.raised)
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(GC.border, lineWidth: 1))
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

    private var actionButton: some View {
        Button {
            showActionConfirmation = true
        } label: {
            if viewModel.isLeavingOrDeleting {
                ProgressView().tint(GC.bg)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(GC.orange)
                    .cornerRadius(12)
            } else {
                Text(viewModel.isOwner ? "Delete Game" : "Leave Game")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(GC.bg)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(GC.orange)
                    .cornerRadius(12)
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
                    .background(GC.raised)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(GC.border, lineWidth: 1))
                }

                if overflowCount > 0 {
                    Text("+\(overflowCount) more")
                        .font(.caption.weight(.medium))
                        .foregroundColor(GC.textFaint)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(GC.surface)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(GC.border, lineWidth: 1))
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
