import Foundation
import Realtime
import Combine
import Supabase
import Nuke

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
    @Published var isLoadingMore = false
    /// True until the very first `loadHomeFeed()` completes. `HomeView`
    /// mirrors this into `AppRouter.isHomeDataLoaded`, which `RootView` uses
    /// to hold its startup splash up through Home's first load. Unlike
    /// `isLoading` (which flips on every reload, including pull-to-refresh),
    /// this only ever goes true → false, once.
    @Published var isLoadingData = true

    /// True as long as the most recently loaded page came back full — see
    /// `NotificationCenterViewModel.hasMorePages` for the same pattern.
    /// Reset implicitly on every fresh `loadHomeFeed()` since a pull-to-
    /// refresh (or the realtime callback) restarts pagination from page 0.
    @Published private(set) var hasMorePages = true

    /// Next page to fetch — `0`-indexed, matching
    /// `ActivityService.fetchHomeFeed(actorIDs:page:)`.
    private var nextPage = 0

    /// Accepted-friend + self actor ids resolved once per `loadHomeFeed()` —
    /// reused by `loadMoreFriendActivities()` so paging through later pages
    /// doesn't re-run the friendship queries on every "load more".
    private var homeFeedActorIDs: [UUID] = []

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

    /// Egress + layout guard for the appear/tab-switch path. `start()` fires
    /// every time the Home tab is re-selected — the tab's view disappears
    /// (`stop()`) and reappears, re-running `.task` — but the `HomeViewModel`
    /// `@StateObject` instance (and thus this timestamp) survives across those
    /// switches. A quick tab round-trip within `appearRefreshCooldown` skips
    /// the reload entirely, leaving `friendActivities`, the already-loaded
    /// pages, and the scroll position completely untouched instead of
    /// collapsing back to page 0. First appearance (`lastFetchTime == nil`)
    /// always loads. Stamped by `performLoadHomeFeed` on every fetch —
    /// initial, pull-to-refresh, and the realtime reload — so the clock
    /// measures time since the last actual fetch of any kind. Pull-to-refresh
    /// (an explicit gesture) bypasses this gate and always reloads.
    private var lastFetchTime: Date?
    private static let appearRefreshCooldown: TimeInterval = 5 * 60

    /// Fast-fail deadline for the background revalidation network calls —
    /// see `withTimeout`'s doc comment for why this needs to be much
    /// shorter than URLSession's own default timeout.
    private static let revalidationTimeout: TimeInterval = 8

    /// Warms Nuke's memory + disk cache for feed/avatar images as soon as
    /// their URLs are known (cache hydration or a fresh network load) so the
    /// images are already local by the time the feed scrolls into view —
    /// see `preheatImages(for:)`.
    private let imagePrefetcher = ImagePrefetcher()

    init() {
        // Off the main thread and non-blocking — see `hydrateFromCache()`.
        // `start()` (via `HomeView`'s `.task`) races this independently;
        // the emptiness guard inside `hydrateFromCache()` makes the order
        // safe either way.
        Task { [weak self] in
            await self?.hydrateFromCache()
        }
    }

    deinit {
        if let channel = activitiesChannel {
            Task { await supabase.removeChannel(channel) }
        }
    }

    // MARK: - Lifecycle (called by HomeView)

    func start() async {
        // Only auto-refresh on (re)appear if it's the first load or the
        // cooldown has elapsed — see `lastFetchTime`. A quick tab switch back
        // keeps the current feed + scroll position untouched. Re-subscribing
        // to realtime is unconditional since `stop()` tears the channel down
        // on disappear.
        let withinCooldown = lastFetchTime.map { Date().timeIntervalSince($0) < Self.appearRefreshCooldown } ?? false
        if !withinCooldown {
            await loadHomeFeed()
        }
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
        // Stamped up front (like the initial fetch itself) so the appear
        // cooldown measures from when a fetch *starts*, and a burst of failed
        // reloads can't hammer the backend — see `lastFetchTime`.
        lastFetchTime = Date()
        defer {
            isLoading = false
            isLoadingData = false
        }
        await runCatchingCancellation {
            // Both fast-failed at `revalidationTimeout` — a "technically
            // connected but effectively dead" link (severe congestion, a
            // dropping cellular route) still reports `NetworkMonitor.isConnected
            // == true`, so it wouldn't hit any offline-specific guard; it
            // would just silently ride out URLSession's much longer default
            // timeout (~60s) with the cached content frozen behind a spinner.
            // A `TimeoutError` here is caught below like any other error —
            // `friendActivities` stays at whatever cache/previous state it
            // already had (never wiped), and the `defer` above still flips
            // `isLoading`/`isLoadingData` false either way.
            let actorIDs = try await withTimeout(seconds: Self.revalidationTimeout) { [activityService] in
                try await activityService.fetchHomeFeedActorIDs()
            }
            try Task.checkCancellation()
            homeFeedActorIDs = actorIDs

            async let feedTask: [ActivityFeedEntry] = withTimeout(seconds: Self.revalidationTimeout) { [activityService] in
                try await activityService.fetchHomeFeed(actorIDs: actorIDs, page: 0)
            }
            async let profileTask: Profile = withTimeout(seconds: Self.revalidationTimeout) { [userService] in
                try await userService.fetchProfile()
            }
            // Best-effort — the daily-driver strip is secondary to the feed
            // itself, so a hiccup here shouldn't fail the whole Home load.
            async let carsTask: [GarageCar] = (try? await withTimeout(seconds: Self.revalidationTimeout) { [garageService] in
                try await garageService.fetchCars()
            }) ?? []
            // Best-effort, same reasoning — the game banner falls back to
            // its Empty state rather than failing the whole Home load.
            async let gamesTask: [Game] = (try? await withTimeout(seconds: Self.revalidationTimeout) { [gameService] in
                try await gameService.fetchActiveGamesForCurrentUser()
            }) ?? []

            let (entries, profile, cars, games) = try await (feedTask, profileTask, carsTask, gamesTask)
            try Task.checkCancellation()
            friendActivities = entries.compactMap { toItem($0) }
            nextPage = 1
            hasMorePages = entries.count == ActivityService.homeFeedPageSize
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
                        points: entry.totalPoints,
                        isCurrentUser: entry.userID == profile.id,
                        userID: entry.userID
                    )
                }
            } else {
                activeGameLeaderboard = []
            }
            errorMessage = nil

            if let userID = try? await supabase.auth.session.user.id {
                HomeFeedSnapshot(
                    activities: friendActivities.map(HomeFeedSnapshot.CachedActivityItem.init),
                    profile: profile,
                    dailyDriverCar: dailyDriverCar,
                    activeGame: activeGame,
                    activeGameLeaderboard: activeGameLeaderboard.map(HomeFeedSnapshot.CachedLeaderboardEntry.init)
                ).save(userID: userID)
            }
            preheatImages(for: friendActivities)
        } onError: { message in
            self.errorMessage = message
        }
    }

    /// Reads the last-saved `HomeFeedSnapshot` (if any) synchronously at
    /// init, so `HomeView`/`RootView` can paint last-known feed content on
    /// frame 1 instead of holding the startup splash for a full network
    /// round-trip — see `isLoadingData`. `performLoadHomeFeed()` still runs
    /// immediately after via `HomeView`'s `.task`/`start()` and overwrites
    /// this with fresh data once it resolves (stale-while-revalidate).
    private func hydrateFromCache() async {
        guard let userID = try? await supabase.auth.session.user.id,
              let snapshot = await HomeFeedSnapshot.load(userID: userID)
        else { return }
        // `start()`'s network load may have already resolved (or be about
        // to, faster than this disk read) — never stomp real data with a
        // stale cache read that lands late.
        guard friendActivities.isEmpty else { return }
        friendActivities = snapshot.activities.map { $0.toActivityItem() }
        profile = snapshot.profile
        dailyDriverCar = snapshot.dailyDriverCar
        activeGame = snapshot.activeGame
        activeGameLeaderboard = snapshot.activeGameLeaderboard.map { $0.toLeaderboardEntry() }
        isLoadingData = false
        preheatImages(for: friendActivities)
    }

    /// Warms `ImagePipeline.shared`'s memory + disk cache for every spot
    /// photo and actor avatar in `items` — called after both a cache
    /// hydration and a fresh network load, so images are already local by
    /// the time the feed scrolls into view. No-op for URLs already cached
    /// (Nuke's `DataCache` de-dupes by URL — see `ImagePipelineConfig`).
    private func preheatImages(for items: [ActivityItem]) {
        let urls: [URL] = items.flatMap { item -> [String?] in
            switch item {
            case .spot(let activity): return [activity.spot.imageURL, activity.avatarURL]
            case .gameWin(let activity): return [activity.winner.avatarURL] + activity.otherPlayers.map(\.avatarURL)
            }
        }.compactMap { $0 }.compactMap(URL.init)
        imagePrefetcher.startPrefetching(with: urls)
    }

    func refresh() async {
        await loadHomeFeed()
    }

    /// Fetches the next page (`ActivityService.homeFeedPageSize` rows) and
    /// appends it — called when the feed's trailing row/footer appears, same
    /// pattern as `NotificationCenterViewModel.loadMoreNotifications()`.
    /// Merges (rather than replaces) `likeSummaries`/`commentCounts` for the
    /// newly appended rows so already-loaded entries keep their state.
    func loadMoreFriendActivities() async {
        // Bail if: no more pages, a page fetch is already in flight, the
        // initial load hasn't finished (would race page 0), or pagination
        // hasn't been seeded yet (`nextPage == 0` means `loadHomeFeed()`
        // never ran).
        guard hasMorePages, !isLoadingMore, !isLoading, nextPage > 0 else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let entries = try await activityService.fetchHomeFeed(actorIDs: homeFeedActorIDs, page: nextPage)
            let items = entries.compactMap { toItem($0) }
            friendActivities.append(contentsOf: items)
            nextPage += 1
            hasMorePages = entries.count == ActivityService.homeFeedPageSize

            // Best-effort, same reasoning as the initial load — a hiccup
            // here just leaves the newly appended spots at an untouched
            // 0/unliked, 0-comment state until the next full reload.
            let spotIDs = items.compactMap { item -> UUID? in
                if case .spot(let spot) = item { return spot.spotID }
                return nil
            }
            if !spotIDs.isEmpty, let newLikes = try? await spotLikeService.fetchLikeSummaries(spotIDs: spotIDs) {
                for (key, value) in newLikes { likeSummaries[key] = value }
            }
            let activityIDs = items.map(\.id)
            if !activityIDs.isEmpty, let newCounts = try? await commentService.fetchCommentCounts(activityIDs: activityIDs) {
                for (key, value) in newCounts { commentCounts[key] = value }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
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
