import Foundation
import Supabase
import Combine

/// Owns comment state for one activity's `CommentsSheetView` — load, post,
/// delete, all backed by `CommentService`/`activity_comments`. Kept
/// per-sheet-instance (not shared with `HomeViewModel`) since comments are
/// only ever loaded when the sheet is actually opened.
@MainActor
final class CommentsViewModel: ObservableObject {
    @Published private(set) var comments: [ActivityComment] = []
    @Published var draftText: String = ""
    @Published private(set) var isLoading = false
    @Published private(set) var isPosting = false
    @Published var errorMessage: String?

    let activityID: UUID
    private let commentService = CommentService()
    private var currentUserID: UUID?

    init(activityID: UUID) {
        self.activityID = activityID
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            currentUserID = try? await supabase.auth.session.user.id
            comments = try await commentService.fetchComments(activityID: activityID)
        } onError: { message in
            self.errorMessage = message
        }
    }

    /// Posts `draftText` (trimmed), appends the server-returned row, and
    /// clears the draft on success. No-op on an empty/whitespace-only draft
    /// or while a post is already in flight.
    func post() async {
        let trimmed = draftText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !isPosting else { return }
        isPosting = true
        defer { isPosting = false }
        do {
            let comment = try await commentService.postComment(activityID: activityID, body: trimmed)
            comments.append(comment)
            draftText = ""
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Optimistic remove, reverted if the delete fails — same pattern as
    /// `HomeViewModel.toggleLike`. Only ever called for the signed-in
    /// user's own comments (see `isMine`); RLS would reject anyone else's
    /// regardless.
    func delete(_ comment: ActivityComment) async {
        let previous = comments
        comments.removeAll { $0.id == comment.id }
        do {
            try await commentService.deleteComment(commentID: comment.id)
        } catch {
            comments = previous
            errorMessage = error.localizedDescription
        }
    }

    func isMine(_ comment: ActivityComment) -> Bool {
        comment.userID == currentUserID
    }
}
