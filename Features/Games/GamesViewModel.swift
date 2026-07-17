import Foundation
import Combine
import Supabase
import Nuke

/// Backs the Games page's real "Spot Race" system. `featuredGame` (the
/// user's one allowed active game — see `GameService.createSpotRaceGame`'s
/// one-game guard) drives the active-game hero whenever one exists;
/// otherwise the page shows the "start one" hero plus `completedGames`.
@MainActor
final class GamesViewModel: ObservableObject {
    @Published private(set) var activeGames: [Game] = []
    @Published private(set) var featuredLeaderboard: [GameLeaderboardEntry] = []
    /// Real recent qualifying spots for the featured game, newest first —
    /// what the Now Playing card's "latest spot" section shows.
    @Published private(set) var featuredRecentSpots: [GameQualifyingSpot] = []
    /// Keyed by `car_spots.id` → its `car_spotted` activity row id, for the
    /// one spot `MostRecentSpotCard` shows — same purpose and
    /// fallback-to-spot-id-on-miss reasoning as
    /// `ActiveGameViewModel.activityIDsBySpot`. Only resolved for
    /// `latestKnownLocationSpot`, since that's the only spot this page
    /// ever renders a detail sheet for.
    @Published private(set) var activityIDsBySpot: [UUID: UUID] = [:]

    /// The most recent qualifying spot with a real location — skips any
    /// with no `locationLabel` (would otherwise show as "Unknown area" on
    /// `MostRecentSpotCard`). Display-only: a location-less spot still
    /// exists, still counts for points, and still shows up in the Game
    /// Spots collection page — it just isn't picked for this one card.
    var latestKnownLocationSpot: GameQualifyingSpot? {
        featuredRecentSpots.first { !($0.locationLabel?.isEmpty ?? true) }
    }
    /// The signed-in user's pending game invites — rendered as inline
    /// cards at the top of `GamesView`, always visible (no bell/sheet).
    @Published private(set) var pendingInvites: [GameInvite] = []
    /// Completed games the user played in, newest-completed first —
    /// backs the Past Games section.
    @Published private(set) var completedGames: [PastGame] = []
    /// The signed-in user's own profile — powers the header avatar.
    @Published private(set) var profile: Profile?
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

    private let gameService = GameService()
    private let userService = UserService()
    private let activityService = ActivityService()

    /// In-flight `load()` call, if any — cancelled before a new one starts so
    /// the initial `.task` and the post-game-creation `Task { load() }` call
    /// site can't race and interleave.
    private var loadTask: Task<Void, Never>?

    /// Egress + layout guard for the appear/tab-switch path — same rationale
    /// as `HomeViewModel.lastFetchTime` / `GarageViewModel.lastFetchTime`.
    /// The Games tab's `.task` re-fires every time the tab is re-selected,
    /// but this `@StateObject` instance (and thus this timestamp) survives
    /// across switches. `loadIfStale()` (the appear path) skips the reload
    /// within `appearRefreshCooldown`, leaving the featured game, leaderboard,
    /// and past games untouched instead of flashing the "Loading…" spinner
    /// over the card on every tab round-trip. Stamped by `performLoad` on
    /// every fetch, so the invite-accept/post-game-creation call sites
    /// (which call `load()` directly, ungated) also reset the clock.
    /// Settings-dismiss goes through `loadIfStale()` instead, same as the
    /// initial tab appear — Settings doesn't change anything this page
    /// renders, so there's no reason to force a reload there. First
    /// appearance (`lastFetchTime == nil`) always loads.
    private var lastFetchTime: Date?
    private static let appearRefreshCooldown: TimeInterval = 5 * 60

    /// Warms Nuke's cache for leaderboard avatars and qualifying-spot
    /// photos — same purpose as `HomeViewModel.imagePrefetcher`.
    private let imagePrefetcher = ImagePrefetcher()

    var featuredGame: Game? { activeGames.first }

    init() {
        // Off the main thread and non-blocking — see `hydrateFromCache()`.
        Task { [weak self] in
            await self?.hydrateFromCache()
        }
    }

    /// Reads the last-saved `FeaturedGameSnapshot` (if any) — same stale-
    /// while-revalidate pattern as `HomeViewModel.hydrateFromCache()`.
    /// `loadIfStale()` (via `GamesView`'s `.task`) may race ahead of this
    /// disk read and finish first; the emptiness guard makes that safe
    /// either way.
    private func hydrateFromCache() async {
        guard let userID = try? await supabase.auth.session.user.id,
              let snapshot = await FeaturedGameSnapshot.load(userID: userID)
        else { return }
        // Never stomp a network load that already landed — see
        // `HomeViewModel.hydrateFromCache()`'s same guard.
        guard activeGames.isEmpty else { return }
        if let game = snapshot.game {
            activeGames = [game]
        }
        featuredLeaderboard = snapshot.leaderboard
        featuredRecentSpots = snapshot.recentSpots
        activityIDsBySpot = snapshot.activityIDsBySpot
        preheatImages()
    }

    /// Warms the image pipeline for every leaderboard avatar and qualifying-
    /// spot photo currently loaded — called after both a cache hydration and
    /// a fresh `performLoad()`.
    private func preheatImages() {
        let urls = (featuredLeaderboard.compactMap(\.avatarURL) + featuredRecentSpots.compactMap(\.imageURL))
            .compactMap(URL.init)
        imagePrefetcher.startPrefetching(with: urls)
    }

    /// Appear/tab-switch entry point (called by `GamesView`'s `.task`).
    /// Skips the reload on a quick tab round-trip within `appearRefreshCooldown`
    /// so the featured card and leaderboard stay untouched — see
    /// `lastFetchTime`. Every other call site calls `load()` directly instead,
    /// so those explicit triggers always reload.
    func loadIfStale() async {
        let withinCooldown = lastFetchTime.map { Date().timeIntervalSince($0) < Self.appearRefreshCooldown } ?? false
        guard !withinCooldown else { return }
        await load()
    }

    func load() async {
        loadTask?.cancel()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoad()
        }
        loadTask = task
        await task.value
    }

    private func performLoad() async {
        isLoading = true
        // Stamped up front (like `GarageViewModel.performLoad`) so the appear
        // cooldown measures from when a fetch starts, and repeated failed
        // reloads can't hammer the backend — see `lastFetchTime`.
        lastFetchTime = Date()
        defer { isLoading = false }
        await runCatchingCancellation {
            async let gamesTask   = gameService.fetchActiveGamesForCurrentUser()
            async let invitesTask = gameService.fetchPendingInvites()
            async let profileTask = userService.fetchProfile()

            let (games, invites, profile) = try await (gamesTask, invitesTask, profileTask)
            activeGames = games
            pendingInvites = invites
            self.profile = profile

            // Fetched only *after* `gamesTask` resolves, not in parallel with
            // it: that call has a side effect (`completeIfTimeExpired`) that
            // can flip a `most_points_by_end_time` game to `completed` the
            // instant its time runs out. Fetching Past Games concurrently
            // would race that write — the game might not show up here until
            // a second reload. `try?` because Past Games is secondary
            // content; a failure here shouldn't block the rest of the page.
            completedGames = (try? await gameService.fetchCompletedGamesForCurrentUser()) ?? []

            if let featured = featuredGame {
                let details = try await gameService.fetchGameDetails(gameID: featured.id)
                featuredLeaderboard = details.leaderboard
                featuredRecentSpots = details.recentSpots

                // Best-effort, same reasoning as ActiveGameViewModel's own
                // version of this fetch — a hiccup here just leaves
                // activityIDsBySpot empty, and the detail sheet falls back
                // to the spot's own id (comments show 0 / can't post)
                // rather than blocking the rest of the page.
                if let latestSpotID = latestKnownLocationSpot?.spotID {
                    activityIDsBySpot = (try? await activityService.fetchActivityIDs(
                        forSpotIDs: [latestSpotID]
                    )) ?? [:]
                } else {
                    activityIDsBySpot = [:]
                }
            } else {
                featuredLeaderboard = []
                featuredRecentSpots = []
                activityIDsBySpot = [:]
            }
            errorMessage = nil

            if let userID = try? await supabase.auth.session.user.id {
                FeaturedGameSnapshot(
                    game: featuredGame,
                    leaderboard: featuredLeaderboard,
                    recentSpots: featuredRecentSpots,
                    activityIDsBySpot: activityIDsBySpot
                ).save(userID: userID)
            }
            preheatImages()
        } onError: { message in
            self.errorMessage = message
        }
    }

    // MARK: - Invites

    /// Joins the invited game and does a full reload so it moves into
    /// `activeGames`/Now Playing immediately, not just out of the invite list.
    func acceptInvite(_ invite: GameInvite) async {
        do {
            try await gameService.joinGame(gameID: invite.gameID)
            pendingInvites.removeAll { $0.id == invite.id }
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func declineInvite(_ invite: GameInvite) async {
        do {
            try await gameService.declineInvite(gameID: invite.gameID)
            pendingInvites.removeAll { $0.id == invite.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Past games

    /// Best-effort on-demand fetch for a past game's leaderboard, used when
    /// a `PastGamesSection` row is expanded — failures just show an empty
    /// summary rather than surfacing `errorMessage` for a secondary view.
    func fetchPastGameLeaderboard(gameID: UUID) async -> [GameLeaderboardEntry] {
        (try? await gameService.fetchGameLeaderboard(gameID: gameID)) ?? []
    }

    /// Maps the featured game's real leaderboard into the plain
    /// `LeaderboardEntry` shape `SpotRaceActiveGameCard` renders. Rank and
    /// the count shown both follow the real point ordering
    /// (`featuredLeaderboard` is already sorted by `total_points` desc),
    /// matching the point totals shown on the Active Game screen.
    func asLeaderboardEntries(currentUserID: UUID?) -> [LeaderboardEntry] {
        featuredLeaderboard.enumerated().map { index, entry in
            LeaderboardEntry(
                rank: index + 1,
                name: entry.userID == currentUserID ? "You" : entry.displayLabel,
                points: entry.totalPoints,
                isCurrentUser: entry.userID == currentUserID,
                userID: entry.userID
            )
        }
    }
}
