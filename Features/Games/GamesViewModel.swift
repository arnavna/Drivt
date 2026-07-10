import Foundation
import Combine

/// Backs the real "Spot Race" games section of the Games page.
/// `featuredGame` (the most recently created active game) drives the Now
/// Playing card and the Leaderboard card whenever one exists — the older
/// `ChallengeViewModel`-driven weekly-challenge card only shows as a
/// fallback when the signed-in user has no active Spot Race game.
@MainActor
final class GamesViewModel: ObservableObject {
    @Published private(set) var activeGames: [Game] = []
    @Published private(set) var featuredLeaderboard: [GameLeaderboardEntry] = []
    /// Real recent qualifying spots for the featured game, newest first —
    /// what the Now Playing card's "latest spot" section shows.
    @Published private(set) var featuredRecentSpots: [GameQualifyingSpot] = []
    /// The signed-in user's pending game invites — drives the bell badge
    /// and invite sheet on `GamesView`.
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

    /// In-flight `load()` call, if any — cancelled before a new one starts so
    /// the initial `.task` and the post-game-creation `Task { load() }` call
    /// site can't race and interleave.
    private var loadTask: Task<Void, Never>?

    var featuredGame: Game? { activeGames.first }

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
            } else {
                featuredLeaderboard = []
                featuredRecentSpots = []
            }
            errorMessage = nil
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
    /// `LeaderboardEntry` shape `LeaderboardCard` already renders — no
    /// changes needed to that component to show real data. Rank follows
    /// the real point ordering (`featuredLeaderboard` is already sorted
    /// by `total_points` desc); the count shown is qualifying *spots*,
    /// not points, since `LeaderboardRow`'s copy is hardcoded to "X
    /// spots" — full point totals are on the Active Game screen instead.
    func asLeaderboardEntries(currentUserID: UUID?) -> [LeaderboardEntry] {
        featuredLeaderboard.enumerated().map { index, entry in
            LeaderboardEntry(
                rank: index + 1,
                name: entry.userID == currentUserID ? "You" : entry.displayLabel,
                spots: entry.qualifyingSpotCount,
                isCurrentUser: entry.userID == currentUserID,
                userID: entry.userID
            )
        }
    }
}
