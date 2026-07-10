import Foundation
import Combine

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

/// A pending (`status == .invited`) `game_participants` row for the
/// signed-in user, with just enough of the game/inviter/group joined in
/// (via PostgREST embeds) to render an invite card — see
/// `GameService.fetchPendingInvites` and `GamesView`'s invite sheet.
struct GameInvite: Decodable, Identifiable, Sendable {
    let id: UUID
    let gameID: UUID
    let createdAt: Date
    let game: GameSummary
    let inviter: InviterProfile?

    enum CodingKeys: String, CodingKey {
        case id, game, inviter
        case gameID = "game_id"
        case createdAt = "created_at"
    }

    /// Just the game columns an invite card needs — not a full `Game` row
    /// (which requires several non-optional columns this query doesn't
    /// select, like `creator_id`/`status`/`starts_at`).
    struct GameSummary: Decodable, Sendable {
        let title: String
        let winCondition: GameWinCondition
        let endsAt: Date?
        let targetCarMake: String?
        let targetCarModel: String?
        let group: GroupSummary?

        enum CodingKeys: String, CodingKey {
            case title, group
            case winCondition = "win_condition"
            case endsAt = "ends_at"
            case targetCarMake = "target_car_make"
            case targetCarModel = "target_car_model"
        }

        /// Mirrors `Game.winConditionTargetLabel` — kept as its own small
        /// copy here since `GameSummary` only carries the columns an
        /// invite card needs, not a full `Game`.
        var winConditionSummary: String {
            switch winCondition {
            case .mostPointsByEndTime:
                return "Ends " + (endsAt.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "—")
            case .firstToSpecificCar:
                return "First to spot a \(targetCarMake ?? "") \(targetCarModel ?? "")"
            }
        }
    }

    struct GroupSummary: Decodable, Sendable {
        let name: String
    }

    struct InviterProfile: Decodable, Sendable {
        let displayName: String?
        let username: String?

        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case username
        }

        var label: String { displayName ?? username ?? "Someone" }
    }
}
