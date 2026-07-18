import Foundation
import Supabase

/// Reads and writes the `friendships` table (one table for both requests
/// and accepted friends) and reads `profiles` for friend discovery.
///
/// Sending a request INSERTs a `pending` row; accepting/declining UPDATEs
/// that same row's `status`. No separate friendships table exists —
/// the status column is the source of truth.
final class FriendService {

    private let notificationService = NotificationService()

    // MARK: - Auth helper

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    // MARK: - Suggested friends

    /// Returns profiles with no active (pending/accepted/blocked) friendship
    /// row, in either direction, with the current user. A `declined` row is
    /// NOT excluded — declining a request is a soft "not right now", not a
    /// permanent ban from ever being suggested again. Filtering happens
    /// client-side since PostgREST can't easily express a NOT IN across two
    /// columns.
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

        let blockingRows = (sentRows + receivedRows).filter { $0.status != .declined }
        let excluded = Set(
            blockingRows.map { $0.requesterID == userID ? $0.addresseeID : $0.requesterID } +
            [userID]
        )

        let all: [Profile] = try await supabase
            .from("profiles")
            .select()
            .execute()
            .value

        return all.filter { !excluded.contains($0.id) }
    }

    // MARK: - Accepted friends

    /// Every profile the current user has an `accepted` friendship with,
    /// in either direction. Centralizes a query pattern that was
    /// otherwise duplicated ad hoc in `NotificationService` and
    /// `ActivityService` — those aren't changed to use this (out of scope
    /// here), but new callers (e.g. the game invite picker) should.
    func fetchAcceptedFriends() async throws -> [Profile] {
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
        let friendIDs = sentRows.map(\.addresseeID) + receivedRows.map(\.requesterID)
        guard !friendIDs.isEmpty else { return [] }

        return try await supabase
            .from("profiles")
            .select()
            .in("id", values: friendIDs)
            .execute()
            .value
    }

    // MARK: - Send request

    /// Upserts a `pending` friendship row, keyed on (requester_id,
    /// addressee_id). A plain INSERT would violate the unique constraint on
    /// that pair if this user already sent (and had declined) a request to
    /// the same addressee — `declineRequest` only flips `status`, it never
    /// deletes the row, and `fetchSuggestedFriends`/`hasPendingRequest`
    /// deliberately still surface a declined target as available to
    /// re-request. Upserting resets that row back to `pending` instead of
    /// colliding with it.
    func sendFriendRequest(to addresseeID: UUID) async throws {
        let userID = try await requireUserID()
        guard userID != addresseeID else { return }

        // Checked before the upsert so a repeat call against an
        // already-pending request (e.g. a mis-tap loop on "Add Friend")
        // still resets/no-ops the row as before, but doesn't re-trigger
        // notifyFriendRequest on every tap.
        let alreadyPending = try await hasPendingRequest(to: addresseeID)

        struct NewFriendship: Encodable {
            let requester_id: UUID
            let addressee_id: UUID
            let status: String
        }

        try await supabase
            .from("friendships")
            .upsert(
                NewFriendship(
                    requester_id: userID,
                    addressee_id: addresseeID,
                    status: FriendshipStatus.pending.rawValue
                ),
                onConflict: "requester_id,addressee_id"
            )
            .execute()

        guard !alreadyPending else { return }
        try? await notificationService.notifyFriendRequest(to: addresseeID)
    }

    /// Whether the signed-in user has already sent `addresseeID` a pending
    /// friend request — lets a profile's "Add Friend" button show "Pending"
    /// on load instead of only after tapping. Covered by the "read own"
    /// policy (the caller is always the requester of the row being checked).
    func hasPendingRequest(to addresseeID: UUID) async throws -> Bool {
        let userID = try await requireUserID()
        guard userID != addresseeID else { return false }

        let rows: [Friendship] = try await supabase
            .from("friendships")
            .select()
            .eq("requester_id", value: userID)
            .eq("addressee_id", value: addresseeID)
            .eq("status", value: FriendshipStatus.pending.rawValue)
            .execute()
            .value
        return !rows.isEmpty
    }

    /// Returns the set of user IDs to whom the current user has sent a
    /// still-pending friend request. Used for bulk per-row status lookups
    /// in friends list views without N+1 individual `hasPendingRequest` calls.
    func fetchSentPendingRecipientIDs() async throws -> Set<UUID> {
        let myID = try await requireUserID()
        struct Row: Decodable { let addresseeID: UUID
            enum CodingKeys: String, CodingKey { case addresseeID = "addressee_id" }
        }
        let rows: [Row] = try await supabase
            .from("friendships")
            .select("addressee_id")
            .eq("requester_id", value: myID)
            .eq("status", value: FriendshipStatus.pending.rawValue)
            .execute()
            .value
        return Set(rows.map(\.addresseeID))
    }

    /// The signed-in user's own ID. Exposed so callers outside the service
    /// layer can resolve "is this row me?" without raw Supabase access.
    func currentUserID() async throws -> UUID {
        try await requireUserID()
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

        try? await notificationService.notifyFriendRequestAccepted(to: friendship.requesterID)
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

    // MARK: - Realtime

    /// Creates a configured (but not yet subscribed) channel that calls `onChange`
    /// whenever a friendship row is inserted or updated where the current user is
    /// the addressee — i.e., a new incoming request or a status change on one.
    ///
    /// Caller must:
    ///   1. `await channel.subscribe()` to start receiving events.
    ///   2. `await supabase.removeChannel(channel)` when done.
    func makeIncomingRequestsChannel(
        userID: UUID,
        onChange: @escaping @Sendable () -> Void
    ) -> RealtimeChannelV2 {
        let id = userID.uuidString.lowercased()
        let channel = supabase.channel("friendships-incoming-\(id)")
        channel.onPostgresChange(
            InsertAction.self, schema: "public", table: "friendships",
            filter: "addressee_id=eq.\(id)"
        ) { _ in onChange() }
        channel.onPostgresChange(
            UpdateAction.self, schema: "public", table: "friendships",
            filter: "addressee_id=eq.\(id)"
        ) { _ in onChange() }
        return channel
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

    /// Like `listFriends`, but pairs each profile with the friendship row id
    /// (needed to call `removeFriendship`, which deletes by that id rather
    /// than by the friend's user id).
    func fetchFriendEntries() async throws -> [FriendEntry] {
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
        let rows = sentRows + receivedRows

        let friendIDByFriendshipID = Dictionary(uniqueKeysWithValues: rows.map {
            ($0.id, $0.requesterID == userID ? $0.addresseeID : $0.requesterID)
        })
        let friendIDs = Array(Set(friendIDByFriendshipID.values))
        guard !friendIDs.isEmpty else { return [] }

        let profiles: [Profile] = try await supabase
            .from("profiles")
            .select()
            .in("id", values: friendIDs)
            .execute()
            .value
        let profileByID = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, $0) })

        return friendIDByFriendshipID.compactMap { friendshipID, friendID in
            guard let profile = profileByID[friendID] else { return nil }
            return FriendEntry(friendshipID: friendshipID, profile: profile)
        }
    }

    /// Read-only: `userID`'s accepted friends, for browsing someone else's
    /// public friends list (profile preview). Relies on the
    /// "friendships: read if either party has public stats" policy (see the
    /// `20260707000000_stats_privacy` migration) — callers are expected to
    /// have already checked `userID`'s `stats_private` flag before showing
    /// this, since RLS only makes the rows readable, it doesn't hide the
    /// entry point.
    func fetchFriends(userID: UUID) async throws -> [Profile] {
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

    /// Whether the current user has an accepted friendship with `userID`, in
    /// either direction. Covered by the existing "friendships: read own"
    /// policy (requester/addressee only) — unlike `fetchFriends(userID:)`,
    /// this doesn't depend on `userID`'s `stats_private` flag, since the
    /// caller is always a party to the row being checked.
    func areFriends(with userID: UUID) async throws -> Bool {
        let myID = try await requireUserID()
        guard myID != userID else { return false }

        async let sent: [Friendship] = supabase
            .from("friendships")
            .select()
            .eq("requester_id", value: myID)
            .eq("addressee_id", value: userID)
            .eq("status", value: FriendshipStatus.accepted.rawValue)
            .execute()
            .value

        async let received: [Friendship] = supabase
            .from("friendships")
            .select()
            .eq("requester_id", value: userID)
            .eq("addressee_id", value: myID)
            .eq("status", value: FriendshipStatus.accepted.rawValue)
            .execute()
            .value

        let (sentRows, receivedRows) = try await (sent, received)
        return !sentRows.isEmpty || !receivedRows.isEmpty
    }

    /// Returns the `id` of the accepted friendship row between the current
    /// user and `userID`, or `nil` if none exists. Used to obtain the ID
    /// needed by `removeFriendship(friendshipID:)`.
    func friendshipID(with userID: UUID) async throws -> UUID? {
        let myID = try await requireUserID()
        guard myID != userID else { return nil }

        async let sent: [Friendship] = supabase
            .from("friendships")
            .select()
            .eq("requester_id", value: myID)
            .eq("addressee_id", value: userID)
            .eq("status", value: FriendshipStatus.accepted.rawValue)
            .execute()
            .value

        async let received: [Friendship] = supabase
            .from("friendships")
            .select()
            .eq("requester_id", value: userID)
            .eq("addressee_id", value: myID)
            .eq("status", value: FriendshipStatus.accepted.rawValue)
            .execute()
            .value

        let (sentRows, receivedRows) = try await (sent, received)
        return (sentRows + receivedRows).first?.id
    }

    // MARK: - Remove

    /// Deletes an accepted friendship row outright (as opposed to
    /// `declineRequest`, which only applies to a still-`pending` row).
    /// One row covers both directions, so this unfriends both users.
    ///
    /// A plain `.delete().execute()` returns success even when RLS silently
    /// filters the delete down to zero matched rows (e.g. a policy scoped to
    /// only the requester side) — Postgrest has nothing to compare against,
    /// so it can't tell "deleted" from "matched nothing" without asking for
    /// the row back. Requesting the deleted row via `.select()` lets us
    /// detect that case and throw instead of reporting a false success.
    func removeFriendship(friendshipID: UUID) async throws {
        struct DeletedRow: Decodable { let id: UUID }
        let deleted: [DeletedRow] = try await supabase
            .from("friendships")
            .delete()
            .eq("id", value: friendshipID)
            .select("id")
            .execute()
            .value
        guard !deleted.isEmpty else {
            throw FriendServiceError.friendshipNotRemoved
        }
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

enum FriendServiceError: LocalizedError {
    /// The delete request completed without error but matched zero rows.
    /// With the `friendships` DELETE policy in place (see the
    /// `20260705000000_friendships_delete_policy` migration) this normally
    /// means the row was already gone — e.g. the other party unfriended
    /// concurrently — rather than a permissions failure.
    case friendshipNotRemoved

    var errorDescription: String? {
        switch self {
        case .friendshipNotRemoved:
            return "Couldn't remove this friend. Please try again."
        }
    }
}
