import Foundation
import Combine

/// A row in `game_spot_entries` — an append-only record that a specific
/// spot counted toward a specific game. One spot can have at most one row
/// per game (unique on `game_id, spot_id`), but many rows across
/// different games it qualified for simultaneously — see
/// `GameProgressService.recordSpotAgainstActiveGames`.
struct GameSpotEntry: Codable, Identifiable, Sendable, Equatable {
    let id: UUID
    let gameID: UUID
    let spotID: UUID
    let userID: UUID
    var pointsCounted: Int
    var qualifiesForWinCondition: Bool
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case gameID = "game_id"
        case spotID = "spot_id"
        case userID = "user_id"
        case pointsCounted = "points_counted"
        case qualifiesForWinCondition = "qualifies_for_win_condition"
        case createdAt = "created_at"
    }
}
