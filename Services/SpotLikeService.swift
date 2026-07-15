import Foundation
import Supabase

/// Reads/writes `spot_likes` — friends-only likes on a Garage "Spotted"
/// entry. RLS enforces the friends-only rule (self or an accepted friend of
/// the spotter — see the `spot_likes` migration); this just shapes requests
/// around it, same division of responsibility as `SpotService`.
struct SpotLikeService {

    private let notificationService = NotificationService()

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    /// One summary per spot in `spotIDs` — total like count plus whether the
    /// signed-in user is one of the likers. Two flat queries (all likes for
    /// these spots, folded client-side) rather than a query per spot, so a
    /// grid of any size costs one round trip.
    func fetchLikeSummaries(spotIDs: [UUID]) async throws -> [UUID: SpotLikeSummary] {
        guard !spotIDs.isEmpty else { return [:] }
        let userID = try await requireUserID()

        struct LikeRow: Decodable { let spot_id: UUID; let user_id: UUID }
        let rows: [LikeRow] = try await supabase
            .from("spot_likes")
            .select("spot_id, user_id")
            .in("spot_id", values: spotIDs.map { $0.uuidString.lowercased() })
            .execute()
            .value

        var summaries: [UUID: SpotLikeSummary] = [:]
        for row in rows {
            var summary = summaries[row.spot_id, default: SpotLikeSummary(count: 0, likedByMe: false)]
            summary.count += 1
            if row.user_id == userID { summary.likedByMe = true }
            summaries[row.spot_id] = summary
        }
        return summaries
    }

    func like(spotID: UUID) async throws {
        let userID = try await requireUserID()
        struct NewLike: Encodable { let spot_id: UUID; let user_id: UUID }
        try await supabase
            .from("spot_likes")
            .insert(NewLike(spot_id: spotID, user_id: userID))
            .execute()

        try? await notifySpotOwner(spotID: spotID, likerID: userID)
    }

    /// `spot_likes` only stores `spot_id`, not the spot's owner — looked
    /// up here to build the notification payload. Best-effort: a failed
    /// lookup here shouldn't undo an already-successful like.
    private func notifySpotOwner(spotID: UUID, likerID: UUID) async throws {
        struct SpotRow: Decodable {
            let spotterID: UUID
            let make: String
            let model: String
            enum CodingKeys: String, CodingKey { case spotterID = "spotter_id"; case make; case model }
        }
        let spot: SpotRow = try await supabase
            .from("car_spots")
            .select("spotter_id, make, model")
            .eq("id", value: spotID)
            .single()
            .execute()
            .value
        try await notificationService.notifySpotLiked(
            spotOwnerID: spot.spotterID, carSpotID: spotID, likerID: likerID,
            carName: "\(spot.make) \(spot.model)"
        )
    }

    func unlike(spotID: UUID) async throws {
        let userID = try await requireUserID()
        try await supabase
            .from("spot_likes")
            .delete()
            .eq("spot_id", value: spotID)
            .eq("user_id", value: userID)
            .execute()
    }
}
