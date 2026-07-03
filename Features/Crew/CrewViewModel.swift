import Foundation

@MainActor
final class CrewViewModel: ObservableObject {
    @Published var suggestedFriends: [Profile] = []
    @Published var incomingRequests: [IncomingRequest] = []
    @Published var pendingIDs: Set<UUID> = []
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

    func sendFriendRequest(to profile: Profile) async {
        guard !pendingIDs.contains(profile.id) else { return }
        pendingIDs.insert(profile.id)           // optimistic
        do {
            try await service.sendFriendRequest(to: profile.id)
        } catch {
            pendingIDs.remove(profile.id)        // revert on failure
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Accept / Decline

    func acceptRequest(_ incoming: IncomingRequest) async {
        do {
            try await service.acceptRequest(incoming.friendship)
            incomingRequests.removeAll { $0.id == incoming.id }
            suggestedFriends.removeAll  { $0.id == incoming.requester.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func declineRequest(_ incoming: IncomingRequest) async {
        do {
            try await service.declineRequest(incoming.friendship)
            incomingRequests.removeAll { $0.id == incoming.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
