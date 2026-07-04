import Foundation
import Combine

@MainActor
final class RequestsViewModel: ObservableObject {
    @Published var incomingRequests: [IncomingRequest] = []
    @Published var searchQuery: String = ""
    @Published var searchResults: [Profile] = []
    @Published var sentRequestIDs: Set<UUID> = []
    @Published var isLoading = false
    @Published var isSearching = false
    @Published var errorMessage: String?

    private let service = FriendService()

    // MARK: - Load

    func load() async {
        isLoading = true
        errorMessage = nil
        do {
            incomingRequests = try await service.fetchIncomingRequests()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }

    // MARK: - Search

    func search() async {
        let query = searchQuery.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else {
            searchResults = []
            return
        }
        isSearching = true
        do {
            searchResults = try await service.searchUsers(byUsername: query)
        } catch {
            errorMessage = error.localizedDescription
        }
        isSearching = false
    }

    // MARK: - Send request

    func sendRequest(to profile: Profile) async {
        guard !sentRequestIDs.contains(profile.id) else { return }
        sentRequestIDs.insert(profile.id)
        do {
            try await service.sendFriendRequest(to: profile.id)
        } catch {
            sentRequestIDs.remove(profile.id)
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Accept / Decline

    func acceptRequest(_ request: IncomingRequest) async {
        do {
            try await service.acceptRequest(request.friendship)
            incomingRequests.removeAll { $0.id == request.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func declineRequest(_ request: IncomingRequest) async {
        do {
            try await service.declineRequest(request.friendship)
            incomingRequests.removeAll { $0.id == request.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
