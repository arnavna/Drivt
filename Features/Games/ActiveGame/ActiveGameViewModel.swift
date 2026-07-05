import Foundation
import Combine
import Supabase

@MainActor
final class ActiveGameViewModel: ObservableObject {
    let gameID: UUID

    @Published private(set) var details: GameDetails?
    @Published private(set) var currentUserID: UUID?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published private(set) var isJoining = false

    private let gameService = GameService()

    init(gameID: UUID) {
        self.gameID = gameID
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            currentUserID = try? await supabase.auth.session.user.id
            details = try await gameService.fetchGameDetails(gameID: gameID)
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }
    }

    var myParticipant: GameParticipantProfile? {
        guard let currentUserID else { return nil }
        return details?.participants.first { $0.participant.userID == currentUserID }
    }

    /// Shown as a "Join game" banner — invited but hasn't joined yet.
    var needsToJoin: Bool {
        myParticipant?.participant.status == .invited
    }

    var myLeaderboardEntry: GameLeaderboardEntry? {
        guard let currentUserID else { return nil }
        return details?.leaderboard.first { $0.userID == currentUserID }
    }

    func join() async {
        isJoining = true
        defer { isJoining = false }
        do {
            try await gameService.joinGame(gameID: gameID)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
