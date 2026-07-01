import Foundation

enum FriendRequestStatus: String, Codable {
    case pending
    case accepted
    case declined
}

struct FriendRequest: Codable, Identifiable {
    let id: UUID
    let senderId: UUID
    let receiverId: UUID
    let status: FriendRequestStatus
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case senderId   = "sender_id"
        case receiverId = "receiver_id"
        case status
        case createdAt  = "created_at"
    }
}

// Composed type used by FriendService and CrewViewModel.
struct IncomingRequest: Identifiable {
    let request: FriendRequest
    let sender: UserProfile
    var id: UUID { request.id }
}
