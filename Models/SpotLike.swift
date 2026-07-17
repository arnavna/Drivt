import Foundation

/// A single (spot, liker) row — see the `spot_likes` migration. Only used
/// for inserts; reads go through `SpotLikeService.fetchLikeSummaries`
/// (aggregated count + "did I like this") instead of decoding raw rows.
struct SpotLike: Codable, Identifiable, Sendable, Equatable {
    let id: UUID
    let spotID: UUID
    let userID: UUID
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case spotID = "spot_id"
        case userID = "user_id"
        case createdAt = "created_at"
    }
}

/// Aggregated like state for one spot — the shape the Garage UI actually
/// needs (total count + whether the signed-in user is one of the likers),
/// rather than the raw row list.
struct SpotLikeSummary: Sendable, Equatable, Codable {
    var count: Int
    var likedByMe: Bool
}
