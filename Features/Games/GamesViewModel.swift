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

    var featuredGame: Game? { activeGames.first }

    func load() async {
        isLoading = true
        do {
            activeGames = try await gameService.fetchActiveGamesForCurrentUser()
            if let featured = featuredGame {
                featuredLeaderboard = try await gameService.fetchGameLeaderboard(gameID: featured.id)
            } else {
                featuredLeaderboard = []
            }
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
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
                isCurrentUser: entry.userID == currentUserID
            )
        }
    }
}
