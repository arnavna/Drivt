import Foundation

@MainActor
final class CrewViewModel: ObservableObject {
    @Published var suggestedFriends: [UserProfile] = []
    @Published var incomingRequests: [IncomingRequest] = []
    @Published var pendingIds: Set<UUID> = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let service = FriendService()

    // MARK: - Load

    func load() async {
        isLoading = true
        errorMessage = nil
        do {
            async let friends  = service.fetchSuggestedFriends()
            async let requests = service.fetchIncomingRequests()
            (suggestedFriends, incomingRequests) = try await (friends, requests)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    // MARK: - Send request

    func sendFriendRequest(to user: UserProfile) async {
        guard !pendingIds.contains(user.id) else { return }
        pendingIds.insert(user.id)          // optimistic update
        do {
            try await service.sendFriendRequest(to: user.id)
        } catch {
            pendingIds.remove(user.id)       // revert on failure
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Accept / Decline

    func acceptRequest(_ incoming: IncomingRequest) async {
        do {
            try await service.acceptFriendRequest(incoming.request)
            incomingRequests.removeAll { $0.id == incoming.id }
            suggestedFriends.removeAll  { $0.id == incoming.sender.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func declineRequest(_ incoming: IncomingRequest) async {
        do {
            try await service.declineFriendRequest(incoming.request)
            incomingRequests.removeAll { $0.id == incoming.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
