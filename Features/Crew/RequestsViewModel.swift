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

    /// In-flight `load()`/`search()` calls — cancelled before a new one starts.
    /// `search()` in particular fires on every keystroke, so without this a
    /// slow earlier query could resolve after a faster later one and clobber
    /// its results.
    private var loadTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?

    // MARK: - Load

    func load() async {
        loadTask?.cancel()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoad()
        }
        loadTask = task
        await task.value
    }

    private func performLoad() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            incomingRequests = try await service.fetchIncomingRequests()
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }
    }

    // MARK: - Search

    func search() async {
        searchTask?.cancel()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performSearch()
        }
        searchTask = task
        await task.value
    }

    private func performSearch() async {
        let query = searchQuery.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else {
            searchResults = []
            return
        }
        isSearching = true
        defer { isSearching = false }
        await runCatchingCancellation {
            searchResults = try await service.searchUsers(byUsername: query)
        } onError: { message in
            self.errorMessage = message
        }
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
