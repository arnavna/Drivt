import Foundation

/// Runs a ViewModel fetch, silently absorbing `CancellationError` (expected when a
/// newer load supersedes this one, or the view disappears mid-fetch) while still
/// surfacing any other error via `onError`.
@MainActor
func runCatchingCancellation(
    _ body: () async throws -> Void,
    onError: (String) -> Void
) async {
    do {
        try await body()
    } catch is CancellationError {
        // Expected: superseded by a newer call, or the view disappeared mid-fetch.
    } catch {
        onError(error.localizedDescription)
    }
}
