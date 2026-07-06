import Foundation
import Combine

/// Backs the real "Spot Race" games section of the Games page — separate
/// from `ChallengeViewModel`, which still owns the older weekly-challenge
/// "Now Playing" card. `featuredGame` (the most recently created active
/// game) also supplies the Leaderboard card's data when one exists.
@MainActor
final class GamesViewModel: ObservableObject {
    @Published private(set) var activeGames: [Game] = []
    @Published private(set) var featuredLeaderboard: [GameLeaderboardEntry] = []
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

    private let gameService = GameService()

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
            activeGames = try await gameService.fetchActiveGamesForCurrentUser()
            if let featured = featuredGame {
                featuredLeaderboard = try await gameService.fetchGameLeaderboard(gameID: featured.id)
            } else {
                featuredLeaderboard = []
            }
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }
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
