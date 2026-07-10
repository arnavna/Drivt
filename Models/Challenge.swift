import Foundation
import Combine

enum ChallengeType: String, Codable, Sendable {
    case carSpotting = "car_spotting"
}

struct Challenge: Codable, Identifiable, Sendable {
    let id: UUID
    let type: ChallengeType
    let title: String
    let startsAt: Date
    let endsAt: Date
    let isActive: Bool
    let goalCount: Int?    // added by challenge_goal_migration.sql; decodes nil until then
    let groupID: UUID?     // added by group_migration.sql; nil for global challenges
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, type, title
        case startsAt  = "starts_at"
        case endsAt    = "ends_at"
        case isActive  = "is_active"
        case goalCount = "goal_count"
        case groupID   = "group_id"
        case createdAt = "created_at"
    }

    var effectiveGoal: Int { goalCount ?? 15 }

    var timeLeftLabel: String {
        let secs = endsAt.timeIntervalSinceNow
        guard secs > 0 else { return "Ended" }
        let h = Int(secs) / 3600
        let m = (Int(secs) % 3600) / 60
        if h >= 24 { return "\(h / 24)d" }
        if h > 0   { return "\(h)h \(m)m" }
        return "\(m)m"
    }

    var isExpired: Bool { endsAt < Date() }
}

/// Derived from a COUNT of car_spots linked to a challenge for the current user.
/// Progress always comes from the backend — never from local UI state.
struct ChallengeProgress: Sendable {
    let challengeID: UUID
    let spotCount: Int
    let latestSpot: Spot?
    let goalCount: Int

    var isComplete: Bool { spotCount >= goalCount }
}
