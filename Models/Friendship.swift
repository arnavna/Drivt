import Foundation
import Combine

/// Matches the `friendship_status` enum in `friendships`.
enum FriendshipStatus: String, Codable, Sendable {
    case pending
    case accepted
    case declined
    case blocked
}

/// A row in `friendships` — one table handles both requests and accepted
/// friendships, distinguished by `status`. The requester is whoever initiated;
/// the addressee is whoever received it.
struct Friendship: Codable, Identifiable, Sendable {
    let id: UUID
    let requesterID: UUID
    let addresseeID: UUID
    var status: FriendshipStatus
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case requesterID = "requester_id"
        case addresseeID = "addressee_id"
        case status
        case createdAt   = "created_at"
    }
}

/// View-layer composition: a pending incoming friendship row paired with
/// the requester's profile, ready for the Crew UI to render.
struct IncomingRequest: Codable, Identifiable {
    let friendship: Friendship
    let requester: Profile
    var id: UUID { friendship.id }
}

/// View-layer composition: an accepted friend's profile paired with the
/// friendship row id (needed to remove it — see `FriendService.removeFriendship`).
struct FriendEntry: Identifiable {
    let friendshipID: UUID
    let profile: Profile
    var id: UUID { friendshipID }
}
