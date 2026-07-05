import Foundation
import Combine

/// Owns the one bit of data the stats modal needs that `GarageViewModel`
/// doesn't already have loaded: the full friends list (the main Garage
/// screen only tracks a count). Owned cars, spots, and modifications are
/// passed in from `GarageViewModel` instead of being re-fetched here, so
/// edits made through the modal stay in sync with the main carousel.
@MainActor
final class GarageStatsModalViewModel: ObservableObject {
    @Published private(set) var friends: [FriendEntry] = []
    @Published var isLoadingFriends = false
    @Published var friendsErrorMessage: String?

    private let friendService = FriendService()

    func loadFriends() async {
        isLoadingFriends = true
        defer { isLoadingFriends = false }
        await runCatchingCancellation {
            friends = try await friendService.fetchFriendEntries()
            friendsErrorMessage = nil
        } onError: { message in
            self.friendsErrorMessage = message
        }
    }

    /// Removes the friend from local state immediately, then deletes the
    /// friendship row. Re-inserts it at its original position if the delete
    /// fails, so a failed request doesn't silently drop the friend from view.
    /// Returns `true` only when the row was actually deleted server-side, so
    /// the caller can keep the main Garage friend count in sync.
    @discardableResult
    func removeFriend(_ entry: FriendEntry) async -> Bool {
        guard let index = friends.firstIndex(where: { $0.id == entry.id }) else { return false }
        friends.remove(at: index)
        do {
            try await friendService.removeFriendship(friendshipID: entry.friendshipID)
            friendsErrorMessage = nil
            return true
        } catch {
            friends.insert(entry, at: min(index, friends.count))
            friendsErrorMessage = error.localizedDescription
            return false
        }
    }
}
