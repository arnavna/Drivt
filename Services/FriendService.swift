import Foundation
import Supabase

/// Reads and writes the `friendships` table (one table for both requests
/// and accepted friends) and reads `profiles` for friend discovery.
///
/// Sending a request INSERTs a `pending` row; accepting/declining UPDATEs
/// that same row's `status`. No separate friendships table exists —
/// the status column is the source of truth.
final class FriendService {

    // MARK: - Auth helper

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    // MARK: - Suggested friends

    /// Returns profiles who share no existing friendship row (in either
    /// direction) with the current user. Filtering happens client-side
    /// since PostgREST can't easily express a NOT IN across two columns.
    func fetchSuggestedFriends() async throws -> [Profile] {
        let userID = try await requireUserID()

        // All rows the current user is part of, in either seat.
        async let sent: [Friendship] = supabase
            .from("friendships")
            .select()
            .eq("requester_id", value: userID)
            .execute()
            .value

        async let received: [Friendship] = supabase
            .from("friendships")
            .select()
            .eq("addressee_id", value: userID)
            .execute()
            .value

        let (sentRows, receivedRows) = try await (sent, received)

        let excluded = Set(
            sentRows.map(\.addresseeID) +
            receivedRows.map(\.requesterID) +
            [userID]
        )

        let all: [Profile] = try await supabase
            .from("profiles")
            .select()
            .execute()
            .value

        return all.filter { !excluded.contains($0.id) }
    }

    // MARK: - Send request

    /// Inserts a `pending` friendship row. The unique constraint on
    /// (requester_id, addressee_id) prevents duplicates at the DB level.
    func sendFriendRequest(to addresseeID: UUID) async throws {
        let userID = try await requireUserID()
        guard userID != addresseeID else { return }

        struct NewFriendship: Encodable {
            let requester_id: UUID
            let addressee_id: UUID
            let status: String
        }

        try await supabase
            .from("friendships")
            .insert(NewFriendship(
                requester_id: userID,
                addressee_id: addresseeID,
                status: FriendshipStatus.pending.rawValue
            ))
            .execute()
    }

    // MARK: - Incoming requests

    /// Returns pending rows where the current user is the addressee,
    /// each paired with the requester's profile.
    func fetchIncomingRequests() async throws -> [IncomingRequest] {
        let userID = try await requireUserID()

        let rows: [Friendship] = try await supabase
            .from("friendships")
            .select()
            .eq("addressee_id", value: userID)
            .eq("status", value: FriendshipStatus.pending.rawValue)
            .execute()
            .value

        var result: [IncomingRequest] = []
        for row in rows {
            if let requester = try? await fetchProfile(id: row.requesterID) {
                result.append(IncomingRequest(friendship: row, requester: requester))
            }
        }
        return result
    }

    // MARK: - Accept

    /// Updates the friendship row's status to `accepted`. No separate
    /// row is inserted — the same row is reused for the full lifecycle.
    func acceptRequest(_ friendship: Friendship) async throws {
        struct StatusUpdate: Encodable { let status: String }
        try await supabase
            .from("friendships")
            .update(StatusUpdate(status: FriendshipStatus.accepted.rawValue))
            .eq("id", value: friendship.id)
            .execute()
    }

    // MARK: - Decline

    func declineRequest(_ friendship: Friendship) async throws {
        struct StatusUpdate: Encodable { let status: String }
        try await supabase
            .from("friendships")
            .update(StatusUpdate(status: FriendshipStatus.declined.rawValue))
            .eq("id", value: friendship.id)
            .execute()
    }

    // MARK: - Friends list

    /// Returns accepted friends' profiles, resolving whichever seat
    /// (requester/addressee) isn't the current user.
    func listFriends() async throws -> [Profile] {
        let userID = try await requireUserID()

        async let sent: [Friendship] = supabase
            .from("friendships")
            .select()
            .eq("requester_id", value: userID)
            .eq("status", value: FriendshipStatus.accepted.rawValue)
            .execute()
            .value

        async let received: [Friendship] = supabase
            .from("friendships")
            .select()
            .eq("addressee_id", value: userID)
            .eq("status", value: FriendshipStatus.accepted.rawValue)
            .execute()
            .value

        let (sentRows, receivedRows) = try await (sent, received)

        let friendIDs = Set(
            sentRows.map(\.addresseeID) +
            receivedRows.map(\.requesterID)
        )

        guard !friendIDs.isEmpty else { return [] }

        return try await supabase
            .from("profiles")
            .select()
            .in("id", values: Array(friendIDs))
            .execute()
            .value
    }

    // MARK: - Search

    /// Case-insensitive prefix search on `username`, excluding the current user.
    func searchUsers(byUsername query: String) async throws -> [Profile] {
        let userID = try await requireUserID()
        guard !query.isEmpty else { return [] }

        return try await supabase
            .from("profiles")
            .select()
            .ilike("username", value: "\(query)%")
            .neq("id", value: userID)
            .limit(20)
            .execute()
            .value
    }

    // MARK: - Private helpers

    private func fetchProfile(id: UUID) async throws -> Profile {
        try await supabase
            .from("profiles")
            .select()
            .eq("id", value: id)
            .single()
            .execute()
            .value
    }
}
