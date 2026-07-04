import Foundation

/// Matches `game_participants.status`. The creator is inserted directly as
/// `.joined` (they're in from the moment the game exists); everyone else
/// starts `.invited` and becomes `.joined` via `GameService.joinGame`.
/// `joined_at` — not `created_at` — is the cutoff for which of a
/// participant's spots count (see `GameProgressService`), so a late
/// joiner never gets retroactive credit for spots made before they joined.
enum GameParticipantStatus: String, Codable, Sendable, Equatable {
    case invited
    case accepted
    case declined
    case joined
}

/// A row in `game_participants`.
struct GameParticipant: Codable, Identifiable, Sendable, Equatable {
    let id: UUID
    let gameID: UUID
    let userID: UUID
    var status: GameParticipantStatus
    var joinedAt: Date?
    var invitedBy: UUID?
    let createdAt: Date
    var updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case gameID = "game_id"
        case userID = "user_id"
        case status
        case joinedAt = "joined_at"
        case invitedBy = "invited_by"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

/// View-layer composition: a participant row with its profile, ready for
/// the Active Game screen's participant list. Not `Equatable` — `Profile`
/// itself isn't, and there's no need to diff these beyond identity.
struct GameParticipantProfile: Identifiable {
    let participant: GameParticipant
    let profile: Profile
    var id: UUID { participant.id }

    var displayLabel: String { profile.displayName ?? profile.username ?? "Player" }
}
