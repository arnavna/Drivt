import Supabase
import Foundation

enum FriendServiceError: LocalizedError {
    case notAuthenticated
    case userNotFound

    var errorDescription: String? {
        switch self {
        case .notAuthenticated: return "You must be signed in to do that."
        case .userNotFound:     return "User not found."
        }
    }
}

final class FriendService {

    // MARK: - Auth helper

    private func currentUserId() async throws -> UUID {
        let session = try await supabase.auth.session
        return session.user.id
    }

    // MARK: - Suggested friends

    /// Returns users who are not the current user and have no existing request in either direction.
    func fetchSuggestedFriends() async throws -> [UserProfile] {
        let userId = try await currentUserId()

        async let sent: [FriendRequest] = supabase
            .from("friend_requests")
            .select()
            .eq("sender_id", value: userId.uuidString)
            .execute()
            .value

        async let received: [FriendRequest] = supabase
            .from("friend_requests")
            .select()
            .eq("receiver_id", value: userId.uuidString)
            .execute()
            .value

        let (sentRequests, receivedRequests) = try await (sent, received)

        let excluded = Set(
            sentRequests.map(\.receiverId) +
            receivedRequests.map(\.senderId) +
            [userId]
        )

        let all: [UserProfile] = try await supabase
            .from("users")
            .select()
            .execute()
            .value

        return all.filter { !excluded.contains($0.id) }
    }

    // MARK: - Send request

    func sendFriendRequest(to receiverId: UUID) async throws {
        let userId = try await currentUserId()
        guard userId != receiverId else { return }

        struct Insert: Encodable {
            let sender_id: String
            let receiver_id: String
            let status: String
        }

        try await supabase
            .from("friend_requests")
            .insert(Insert(
                sender_id: userId.uuidString,
                receiver_id: receiverId.uuidString,
                status: FriendRequestStatus.pending.rawValue
            ))
            .execute()
    }

    // MARK: - Incoming requests

    func fetchIncomingRequests() async throws -> [IncomingRequest] {
        let userId = try await currentUserId()

        let requests: [FriendRequest] = try await supabase
            .from("friend_requests")
            .select()
            .eq("receiver_id", value: userId.uuidString)
            .eq("status", value: FriendRequestStatus.pending.rawValue)
            .execute()
            .value

        var result: [IncomingRequest] = []
        for req in requests {
            if let sender = try? await fetchUser(id: req.senderId) {
                result.append(IncomingRequest(request: req, sender: sender))
            }
        }
        return result
    }

    // MARK: - Accept

    func acceptFriendRequest(_ request: FriendRequest) async throws {
        let userId = try await currentUserId()

        struct StatusUpdate: Encodable { let status: String }

        // 1. Mark accepted
        try await supabase
            .from("friend_requests")
            .update(StatusUpdate(status: FriendRequestStatus.accepted.rawValue))
            .eq("id", value: request.id.uuidString)
            .execute()

        // 2. Create friendship with consistent ordering to prevent duplicates
        struct FriendshipInsert: Encodable {
            let user_id_1: String
            let user_id_2: String
        }
        let a = request.senderId.uuidString
        let b = request.receiverId.uuidString
        try await supabase
            .from("friendships")
            .insert(FriendshipInsert(
                user_id_1: a < b ? a : b,
                user_id_2: a < b ? b : a
            ))
            .execute()

        // 3. Log activity
        struct ActivityPayload: Encodable { let friend_id: String }
        struct ActivityInsert: Encodable {
            let user_id: String
            let type: String
            let payload: ActivityPayload
        }
        try await supabase
            .from("activities")
            .insert(ActivityInsert(
                user_id: userId.uuidString,
                type: "friend_added",
                payload: ActivityPayload(friend_id: request.senderId.uuidString)
            ))
            .execute()
    }

    // MARK: - Decline

    func declineFriendRequest(_ request: FriendRequest) async throws {
        struct StatusUpdate: Encodable { let status: String }

        try await supabase
            .from("friend_requests")
            .update(StatusUpdate(status: FriendRequestStatus.declined.rawValue))
            .eq("id", value: request.id.uuidString)
            .execute()
    }

    // MARK: - Private helpers

    private func fetchUser(id: UUID) async throws -> UserProfile {
        let users: [UserProfile] = try await supabase
            .from("users")
            .select()
            .eq("id", value: id.uuidString)
            .limit(1)
            .execute()
            .value

        guard let user = users.first else { throw FriendServiceError.userNotFound }
        return user
    }
}
