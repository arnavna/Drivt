import Foundation
import Supabase
import Combine

/// Creates in-app notifications when a car is spotted. Recipient targeting
/// is intentionally simple: notify the spotter's accepted friends, reusing
/// the existing `friendships` table rather than building new group logic.
///
/// Requires the `notifications` table added by
/// `garage_spotting_migration.sql` — inserts here no-op-fail gracefully
/// (the caller just logs/ignores the error) until that migration is run.
struct NotificationService {

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    /// Notifies the signed-in user's accepted friends that they spotted a car.
    func notifyFriendsOfSpot(carSpotID: UUID) async throws {
        let userID = try await requireUserID()
        let friendIDs = try await acceptedFriendIDs(of: userID)
        guard !friendIDs.isEmpty else { return }

        struct NewNotification: Encodable {
            let user_id: UUID
            let actor_id: UUID
            let type: String
            let car_spot_id: UUID
        }
        let payloads = friendIDs.map {
            NewNotification(user_id: $0, actor_id: userID, type: "car_spotted", car_spot_id: carSpotID)
        }
        try await supabase.from("notifications").insert(payloads).execute()
    }

    private func acceptedFriendIDs(of userID: UUID) async throws -> [UUID] {
        struct FriendshipRow: Decodable {
            let requesterID: UUID
            let addresseeID: UUID
            enum CodingKeys: String, CodingKey {
                case requesterID = "requester_id"
                case addresseeID = "addressee_id"
            }
        }
        let rows: [FriendshipRow] = try await supabase
            .from("friendships")
            .select("requester_id, addressee_id")
            .eq("status", value: "accepted")
            .or("requester_id.eq.\(userID),addressee_id.eq.\(userID)")
            .execute()
            .value

        return rows.map { $0.requesterID == userID ? $0.addresseeID : $0.requesterID }
    }
}
