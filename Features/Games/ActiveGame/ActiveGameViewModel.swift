import Foundation
import Combine
import Supabase

enum GameLoadError: LocalizedError {
    case gameNotFound

    var errorDescription: String? {
        "This game no longer exists. It may have been deleted."
    }
}

@MainActor
final class ActiveGameViewModel: ObservableObject {
    let gameID: UUID

    @Published private(set) var details: GameDetails?
    @Published private(set) var currentUserID: UUID?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published private(set) var isJoining = false
    @Published private(set) var isLeavingOrDeleting = false
    /// Flipped to `true` once a delete/leave call succeeds — the view
    /// observes this to pop itself, since the game record (or this
    /// user's participant row) is gone and there's nothing left to show.
    @Published private(set) var didLeaveOrDeleteGame = false

    private let gameService = GameService()

    init(gameID: UUID) {
        self.gameID = gameID
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            currentUserID = try? await supabase.auth.session.user.id
            do {
                details = try await gameService.fetchGameDetails(gameID: gameID)
            } catch let error as PostgrestError where error.code == "PGRST116" {
                // `.single()` on a game that's been deleted (e.g. the owner
                // deleted it between the invite being sent and the invitee
                // opening/accepting it) surfaces as PostgREST's raw "no rows
                // returned" — swap in a message that actually explains what
                // happened instead of a JSON-shaped error string.
                throw GameLoadError.gameNotFound
            }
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

    /// Drives the bottom action button's label/behavior — the creator
    /// deletes the whole game, everyone else just leaves it.
    var isOwner: Bool {
        guard let currentUserID, let details else { return false }
        return details.game.creatorID == currentUserID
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

    func deleteGame() async {
        isLeavingOrDeleting = true
        defer { isLeavingOrDeleting = false }
        do {
            try await gameService.deleteGame(gameID: gameID)
            didLeaveOrDeleteGame = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func leaveGame() async {
        isLeavingOrDeleting = true
        defer { isLeavingOrDeleting = false }
        do {
            try await gameService.leaveGame(gameID: gameID)
            didLeaveOrDeleteGame = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
