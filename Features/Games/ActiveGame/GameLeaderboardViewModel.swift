import Foundation
import Combine
import Supabase

/// Backs `GameLeaderboardView` — deliberately independent of
/// `ActiveGameViewModel` (its own fetch, not reused parent state), since
/// this page can be reached fresh and the chart's entrance animation needs
/// an explicit "not loaded yet" → "just loaded" transition to trigger off.
@MainActor
final class GameLeaderboardViewModel: ObservableObject {
    let gameID: UUID

    @Published private(set) var game: Game?
    @Published private(set) var leaderboard: [GameLeaderboardEntry] = []
    @Published private(set) var history: [GamePointsHistoryEntry] = []
    @Published private(set) var currentUserID: UUID?
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?
    /// `true` only after the first successful load completes — the chart's
    /// entrance/"sprouting up" animation gates on this rather than on
    /// `onAppear`, per "only start animation once you have retrieved the
    /// data."
    @Published private(set) var hasLoadedOnce = false

    private let gameService = GameService()

    init(gameID: UUID) {
        self.gameID = gameID
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        currentUserID = try? await supabase.auth.session.user.id
        do {
            async let gameFetch = gameService.fetchGame(gameID: gameID)
            async let leaderboardFetch = gameService.fetchGameLeaderboard(gameID: gameID)
            async let historyFetch = gameService.fetchGamePointsHistory(gameID: gameID)
            game = try await gameFetch
            leaderboard = try await leaderboardFetch
            history = try await historyFetch
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
        hasLoadedOnce = true
    }
}
