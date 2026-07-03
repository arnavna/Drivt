import Foundation
import Supabase

/// Reads the active challenge and the current user's progress against it.
/// All progress is authoritative from the DB — spot count is always re-fetched,
/// never derived from local state.
struct ChallengeService {

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    // MARK: - Read

    /// Returns the single active challenge, or nil if none is live right now.
    func fetchActiveChallenge() async throws -> Challenge? {
        let rows: [Challenge] = try await supabase
            .from("challenges")
            .select()
            .eq("is_active", value: true)
            .order("starts_at", ascending: false)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    /// Fetches all spots the current user has submitted for `challenge`, derives
    /// the count from those rows, and returns a `ChallengeProgress`.
    /// Fetching rows instead of a raw COUNT keeps this compatible with the
    /// supabase-swift SDK and returns the latest spot for display in the UI.
    func fetchUserProgress(for challenge: Challenge) async throws -> ChallengeProgress {
        let userID = try await requireUserID()
        let spots: [Spot] = try await supabase
            .from("car_spots")
            .select()
            .eq("challenge_id", value: challenge.id)
            .eq("spotter_id", value: userID)
            .order("spotted_at", ascending: false)
            .execute()
            .value
        return ChallengeProgress(
            challengeID: challenge.id,
            spotCount: spots.count,
            latestSpot: spots.first,
            goalCount: challenge.effectiveGoal
        )
    }

    // MARK: - Write

    /// Inserts a car_spots row linked to `challengeID`.
    /// Used by ChallengeViewModel.submitChallengeSpot() for non-camera submissions.
    /// The camera flow writes spots via SpotService (which accepts an optional challengeID).
    @discardableResult
    func submitSpot(
        make: String,
        model: String,
        year: Int?,
        imageURL: String?,
        latitude: Double?,
        longitude: Double?,
        locationLabel: String?,
        note: String?,
        challengeID: UUID
    ) async throws -> Spot {
        let userID = try await requireUserID()
        struct NewSpot: Encodable {
            let spotter_id: UUID
            let challenge_id: UUID
            let make: String
            let model: String
            let year: Int?
            let image_url: String?
            let latitude: Double?
            let longitude: Double?
            let location_label: String?
            let note: String?
        }
        let payload = NewSpot(
            spotter_id: userID,
            challenge_id: challengeID,
            make: make, model: model, year: year,
            image_url: imageURL,
            latitude: latitude, longitude: longitude,
            location_label: locationLabel,
            note: note
        )
        return try await supabase
            .from("car_spots")
            .insert(payload)
            .select()
            .single()
            .execute()
            .value
    }
}
