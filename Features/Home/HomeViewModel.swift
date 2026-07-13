import Foundation
import Realtime
import Combine
import Supabase

@MainActor
final class HomeViewModel: ObservableObject {
    @Published var friendActivities: [ActivityItem] = []
    /// Like state for every spot in `friendActivities`, keyed by
    /// `car_spots.id` — populated alongside the feed, updated optimistically
    /// by `toggleLike`. See `SpotActivityCard`'s heart button.
    @Published private(set) var likeSummaries: [UUID: SpotLikeSummary] = [:]
    /// Comment count per spot activity, keyed by the `activities` row id
    /// (matches `CommentsSheetView`'s `activityID`, not `car_spots.id`) —
    /// populated alongside the feed. Kept in sync afterward by
    /// `setCommentCount`, called from `CommentsSheetView` as comments are
    /// posted/deleted, so the footer badge doesn't go stale until the next
    /// full feed reload.
    @Published private(set) var commentCounts: [UUID: Int] = [:]
    /// The signed-in user's most recently created active Spot Race game, if
    /// any — drives the Home game banner's Live state. `nil` means the
    /// banner falls back to its Empty state (see `HomeGameBannerView`).
    @Published private(set) var activeGame: Game?
    /// Top rows of `activeGame`'s leaderboard, already mapped to the shape
    /// `LeaderboardRow`/`LeaderboardCard` render — same mapping
    /// `GamesViewModel.asLeaderboardEntries` uses for the Games tab.
    @Published private(set) var activeGameLeaderboard: [LeaderboardEntry] = []
    /// The signed-in user's own profile — powers the header avatar. `nil`
    /// while loading or on a load failure (avatar falls back to a plain
    /// placeholder, never a fake name/initial).
    @Published private(set) var profile: Profile?
    /// The user's daily driver, resolved from `profile.dailyDriverCarID`
    /// against their owned cars. `nil` means no daily driver is set (or
    /// the lookup failed) — `HomeView` hides the strip entirely rather
    /// than showing a placeholder car.
    @Published private(set) var dailyDriverCar: GarageCar?
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let activityService  = ActivityService()
    private let userService      = UserService()
    private let garageService    = GarageService()
    private let gameService      = GameService()
    private let spotLikeService  = SpotLikeService()
    private let commentService   = CommentService()

    private var activitiesChannel: RealtimeChannelV2?

    /// The in-flight `loadHomeFeed()` call, if any — cancelled before a new one
    /// starts so `.task` (on appear), pull-to-refresh, and the realtime callback
    /// racing each other can't interleave and overwrite state out of order.
    private var loadTask: Task<Void, Never>?

    deinit {
        if let channel = activitiesChannel {
            Task { await supabase.removeChannel(channel) }
        }
    }

    // MARK: - Lifecycle (called by HomeView)

    func start() async {
        await loadHomeFeed()
        await subscribeToActivities()
    }

    func stop() async {
        guard let channel = activitiesChannel else { return }
        await supabase.removeChannel(channel)
        activitiesChannel = nil
    }

    // MARK: - Load

    func loadHomeFeed() async {
        loadTask?.cancel()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoadHomeFeed()
        }
        loadTask = task
        await task.value
    }

    private func performLoadHomeFeed() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            async let feedTask      = activityService.fetchHomeFeed()
            async let profileTask   = userService.fetchProfile()
            // Best-effort — the daily-driver strip is secondary to the feed
            // itself, so a hiccup here shouldn't fail the whole Home load.
            async let carsTask: [GarageCar] = (try? await garageService.fetchCars()) ?? []
            // Best-effort, same reasoning — the game banner falls back to
            // its Empty state rather than failing the whole Home load.
            async let gamesTask: [Game] = (try? await gameService.fetchActiveGamesForCurrentUser()) ?? []

            let (entries, profile, cars, games) = try await (feedTask, profileTask, carsTask, gamesTask)
            try Task.checkCancellation()
            friendActivities = entries.compactMap { toItem($0) }
            self.profile = profile
            dailyDriverCar = cars.first { $0.id == profile.dailyDriverCarID }

            // Best-effort — a like-summary hiccup shouldn't fail the whole
            // Home load; spots just start at an untouched 0/unliked state
            // (still fully tappable — see `toggleLike`) until the next load.
            let spotIDs = friendActivities.compactMap { item -> UUID? in
                if case .spot(let spot) = item { return spot.spotID }
                return nil
            }
            likeSummaries = (try? await spotLikeService.fetchLikeSummaries(spotIDs: spotIDs)) ?? [:]

            // Best-effort, same reasoning — a comment-count hiccup shouldn't
            // fail the whole Home load; the footer badge just starts blank
            // until the next load. Keyed by activity id (spot.id), not
            // spotID, since that's what `activity_comments.activity_id`
            // actually references.
            let activityIDs = friendActivities.map(\.id)
            commentCounts = (try? await commentService.fetchCommentCounts(activityIDs: activityIDs)) ?? [:]

            // Most recently created active game — same "featured" pick
            // `GamesViewModel.featuredGame` uses (fetch is already newest-first).
            activeGame = games.first
            if let activeGame {
                let leaderboard = (try? await gameService.fetchGameLeaderboard(gameID: activeGame.id)) ?? []
                activeGameLeaderboard = leaderboard.enumerated().map { index, entry in
                    LeaderboardEntry(
                        rank: index + 1,
                        name: entry.userID == profile.id ? "You" : entry.displayLabel,
                        spots: entry.qualifyingSpotCount,
                        isCurrentUser: entry.userID == profile.id,
                        userID: entry.userID
                    )
                }
            } else {
                activeGameLeaderboard = []
            }
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }
    }

    func refresh() async {
        await loadHomeFeed()
    }

    // MARK: - Likes

    /// Optimistic flip of one spot's like state, reverted if the write
    /// fails — same pattern as `GarageViewModel.toggleLike`.
    func toggleLike(spotID: UUID) async {
        let previous = likeSummaries[spotID] ?? SpotLikeSummary(count: 0, likedByMe: false)
        let wasLiked = previous.likedByMe
        likeSummaries[spotID] = SpotLikeSummary(count: previous.count + (wasLiked ? -1 : 1), likedByMe: !wasLiked)
        do {
            if wasLiked {
                try await spotLikeService.unlike(spotID: spotID)
            } else {
                try await spotLikeService.like(spotID: spotID)
            }
        } catch {
            likeSummaries[spotID] = previous
        }
    }

    // MARK: - Comments

    /// Called by `CommentsSheetView` (via `ActivityCarSpotCard`) whenever
    /// its comment list changes, so the feed's footer badge reflects a
    /// post/delete immediately instead of waiting for the next full reload.
    func setCommentCount(activityID: UUID, count: Int) {
        commentCounts[activityID] = count
    }

    // MARK: - Realtime

    private func subscribeToActivities() async {
        guard let myID = try? await supabase.auth.session.user.id else { return }

        let channel = activityService.makeActivitiesChannel(userID: myID) {
            Task { @MainActor [weak self] in
                guard let self, !self.isLoading else { return }
                await self.loadHomeFeed()
            }
        }

        await channel.subscribe()
        activitiesChannel = channel
    }

    // MARK: - Mapping

    /// `fetchHomeFeed()` already restricts the query to `car_spotted` and
    /// `game_won` rows — this only has to shape those two into their card
    /// models. Returns `nil` if the row's required join is missing (e.g. the
    /// referenced spot/game was deleted after the activity was logged).
    private func toItem(_ entry: ActivityFeedEntry) -> ActivityItem? {
        let name = entry.actor?.label ?? "Someone"
        let avatarURL = entry.actor?.avatarURL
        let time = entry.createdAt.relativeLabel()

        switch entry.type {
        case .carSpotted:
            guard var spot = entry.spot else { return nil }
            // Only show the (already-vague, never-exact) location if the
            // actor has opted in via Settings → Activity location — scrub
            // it out of the joined Spot itself so nothing downstream (the
            // card, or a tap into CarDetailView) can leak it by accident.
            // `latitude`/`longitude` were never selected by the query in
            // the first place (see fetchHomeFeed), so they're already nil
            // regardless of this flag.
            let showsLocation = entry.actor?.activityLocationEnabled == true
            if !showsLocation { spot.locationLabel = nil }
            return .spot(SpotActivity(
                id: entry.id,
                spot: spot,
                actorID: entry.actorID,
                personName: name,
                avatarURL: avatarURL,
                timeAgo: time
            ))
        case .gameWon:
            guard let game = entry.game else { return nil }
            let others = game.participants
                .filter { $0.userID != entry.actorID && ($0.status == "accepted" || $0.status == "joined") }
                .map { PersonRef(id: $0.userID, name: $0.profile?.label ?? "Someone", avatarURL: $0.profile?.avatarURL) }
            return .gameWin(GameWinActivity(
                id: entry.id,
                winner: PersonRef(id: entry.actorID, name: name, avatarURL: avatarURL),
                otherPlayers: others,
                timeAgo: time
            ))
        case .carAdded, .driveLogged, .friendAccepted, .gameProgress, .modificationAdded:
            // Minor notifications — the server-side query already excludes
            // these types, but keep the guard so a future query change
            // fails closed (dropped row) rather than crashing the mapping.
            return nil
        }
    }
}

// MARK: - Date helper (local)

private extension Date {
    func relativeLabel() -> String {
        let s = -timeIntervalSinceNow
        if s < 60     { return "Just now" }
        if s < 3600   { return "\(Int(s / 60))m" }
        if s < 86400  { return "\(Int(s / 3600))h" }
        if s < 172800 { return "Yesterday" }
        return "\(Int(s / 86400))d"
    }
}
