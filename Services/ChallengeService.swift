import Foundation
import Supabase

/// One row returned by the get_challenge_leaderboard RPC.
struct LeaderboardRankEntry: Decodable, Sendable {
    let userID: UUID
    let displayName: String
    let spotCount: Int
    let rank: Int

    enum CodingKeys: String, CodingKey {
        case userID      = "user_id"
        case displayName = "display_name"
        case spotCount   = "spot_count"
        case rank
    }
}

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

    /// Returns the most recently ended challenge — used to show the leaderboard
    /// when no challenge is currently active.
    func fetchMostRecentChallenge() async throws -> Challenge? {
        let rows: [Challenge] = try await supabase
            .from("challenges")
            .select()
            .order("ends_at", ascending: false)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    /// Calls the `get_challenge_leaderboard` Postgres RPC and returns ranked rows.
    /// Uses DENSE_RANK so tied users share a rank (requires leaderboard_rpc_migration.sql).
    func fetchLeaderboard(for challengeID: UUID) async throws -> [LeaderboardRankEntry] {
        struct Params: Encodable { let p_challenge_id: UUID }
        return try await supabase
            .rpc("get_challenge_leaderboard", params: Params(p_challenge_id: challengeID))
            .execute()
            .value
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

    // MARK: - Realtime

    /// Creates a configured (but not yet subscribed) channel that calls `onChange`
    /// whenever a car_spots row is inserted for `challengeID` — i.e., any player
    /// makes a valid submission for the active challenge.
    /// Progress and leaderboard should be re-fetched inside `onChange` so scores
    /// always come from the database.
    ///
    /// Caller must:
    ///   1. `await channel.subscribe()` to start receiving events.
    ///   2. `await supabase.removeChannel(channel)` when done.
    func makeSpotsChannel(
        challengeID: UUID,
        onChange: @escaping @Sendable () -> Void
    ) -> RealtimeChannelV2 {
        let id = challengeID.uuidString.lowercased()
        let channel = supabase.channel("car-spots-challenge-\(id)")
        channel.onPostgresChange(
            InsertAction.self, schema: "public", table: "car_spots",
            filter: "challenge_id=eq.\(id)"
        ) { _ in onChange() }
        return channel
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
