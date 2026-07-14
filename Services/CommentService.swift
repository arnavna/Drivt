import Foundation
import Supabase

/// One `activity_comments` row, joined with the commenter's profile for
/// rendering. RLS enforces the friends-only visibility rule (self or an
/// accepted friend of the activity's actor — see the `activity_comments`
/// migration); this just shapes requests around it, same division of
/// responsibility as `SpotLikeService`.
struct ActivityComment: Codable, Identifiable, Sendable {
    let id: UUID
    let activityID: UUID
    let userID: UUID
    let body: String
    let createdAt: Date
    let actor: ActorSummary?

    enum CodingKeys: String, CodingKey {
        case id, body, actor
        case activityID = "activity_id"
        case userID     = "user_id"
        case createdAt  = "created_at"
    }

    struct ActorSummary: Codable, Sendable {
        let displayName: String?
        let username: String?
        let avatarURL: String?
        enum CodingKeys: String, CodingKey {
            case displayName = "display_name"
            case username
            case avatarURL   = "avatar_url"
        }
        var label: String { displayName ?? username ?? "Someone" }
    }
}

/// Reads/writes `activity_comments` — friends-only comments on a Home feed
/// activity. RLS enforces the friends-only rule; this just shapes requests
/// around it. Body length (1–150 chars) is enforced by the DB CHECK
/// constraint, but callers (comment composer UI) should stop the user well
/// before that so the insert never actually fails on length.
struct CommentService {

    /// Matches the migration's CHECK (char_length(body) BETWEEN 1 AND 150).
    static let maxBodyLength = 150

    private let notificationService = NotificationService()

    private func requireUserID() async throws -> UUID {
        try await supabase.auth.session.user.id
    }

    /// All comments on one activity, oldest first (chat-log order).
    func fetchComments(activityID: UUID) async throws -> [ActivityComment] {
        try await supabase
            .from("activity_comments")
            .select("""
                id, activity_id, user_id, body, created_at,
                actor:profiles(display_name, username, avatar_url)
            """)
            .eq("activity_id", value: activityID)
            .order("created_at", ascending: true)
            .execute()
            .value
    }

    /// One comment count per activity in `activityIDs` — a single flat
    /// query (just the `activity_id` column, folded client-side), same
    /// shape as `SpotLikeService.fetchLikeSummaries`. Cheap enough for a
    /// feed-sized batch: no comment bodies/joins are pulled, just one UUID
    /// column per row.
    func fetchCommentCounts(activityIDs: [UUID]) async throws -> [UUID: Int] {
        guard !activityIDs.isEmpty else { return [:] }
        struct Row: Decodable { let activity_id: UUID }
        let rows: [Row] = try await supabase
            .from("activity_comments")
            .select("activity_id")
            .in("activity_id", values: activityIDs.map { $0.uuidString.lowercased() })
            .execute()
            .value
        var counts: [UUID: Int] = [:]
        for row in rows { counts[row.activity_id, default: 0] += 1 }
        return counts
    }

    /// Inserts a comment and returns the server-generated row (with its
    /// joined actor) so the caller can append it to an in-memory list
    /// without a second round trip.
    @discardableResult
    func postComment(activityID: UUID, body: String) async throws -> ActivityComment {
        let userID = try await requireUserID()
        struct NewComment: Encodable {
            let activity_id: UUID
            let user_id: UUID
            let body: String
        }
        let comments: [ActivityComment] = try await supabase
            .from("activity_comments")
            .insert(NewComment(activity_id: activityID, user_id: userID, body: body))
            .select("""
                id, activity_id, user_id, body, created_at,
                actor:profiles(display_name, username, avatar_url)
            """)
            .execute()
            .value
        guard let comment = comments.first else {
            throw NSError(domain: "CommentService", code: 0, userInfo: [
                NSLocalizedDescriptionKey: "Comment insert returned no row."
            ])
        }

        try? await notifySpotOwner(of: comment, activityID: activityID, commenterID: userID)

        return comment
    }

    /// Looks up the parent activity's actor (spot owner) + car_spot_id —
    /// `activity_comments` only stores `activity_id`, not those directly —
    /// to build the notification payload. Best-effort: a failed lookup here
    /// shouldn't undo an already-successful comment post.
    private func notifySpotOwner(of comment: ActivityComment, activityID: UUID, commenterID: UUID) async throws {
        struct ActivityRow: Decodable {
            let actorID: UUID
            let carSpotID: UUID?
            enum CodingKeys: String, CodingKey {
                case actorID   = "actor_id"
                case carSpotID = "car_spot_id"
            }
        }
        let activity: ActivityRow = try await supabase
            .from("activities")
            .select("actor_id, car_spot_id")
            .eq("id", value: activityID)
            .single()
            .execute()
            .value
        guard let carSpotID = activity.carSpotID else { return }
        try await notificationService.notifySpotCommented(
            spotOwnerID: activity.actorID, carSpotID: carSpotID, commentID: comment.id, commenterID: commenterID
        )
    }

    /// Deletes one of the signed-in user's own comments (RLS also enforces
    /// this — the `user_id = auth.uid()` filter here just keeps intent
    /// explicit and avoids relying solely on the policy to no-op a
    /// mistaken call).
    func deleteComment(commentID: UUID) async throws {
        let userID = try await requireUserID()
        try await supabase
            .from("activity_comments")
            .delete()
            .eq("id", value: commentID)
            .eq("user_id", value: userID)
            .execute()
    }
}
