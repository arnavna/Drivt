import Foundation
import Realtime
import Combine
import Auth
import Supabase

// MARK: - ViewModel

/// Drives the Home page's "Suggested Friends" carousel and "Friend Requests"
/// banner. Owns suggested friends and the incoming-request count, with a
/// realtime subscription so the banner updates live when a request arrives.
@MainActor
final class HomeSocialViewModel: ObservableObject {
    @Published var suggestedFriends: [Profile] = []
    @Published var incomingRequests: [IncomingRequest] = []
    @Published var pendingIDs: Set<UUID> = []
    @Published var unreadNotificationCount: Int = 0
    @Published var isLoading = false
    @Published var errorMessage: String?

    // MARK: - Search (Home inline search bar)

    @Published var searchQuery: String = ""
    @Published var searchResults: [Profile] = []
    @Published var isSearchLoading = false

    private let service = FriendService()
    private let notificationService = NotificationService()

    // MARK: - Suggested friend carousel mapping

    /// Maps `suggestedFriends` profiles to the carousel's display model.
    /// No mutual-friend count is stored yet, so the snippet falls back to
    /// the username, or a generic label if that's also unset.
    var suggestedFriendSuggestions: [SuggestedFriendSuggestion] {
        suggestedFriends.map { profile in
            SuggestedFriendSuggestion(
                id: profile.id,
                name: profile.displayName ?? profile.username ?? "Unknown",
                avatarURL: profile.avatarURL.flatMap(URL.init(string:)),
                contextSnippet: profile.username.map { "@\($0)" } ?? "New on Drivt"
            )
        }
    }

    /// Looks up the full `Profile` behind a suggestion card and sends the
    /// request — the carousel only knows the id, `sendFriendRequest(to:)`
    /// needs the full profile.
    func sendFriendRequest(toSuggestionID id: UUID) async {
        guard let profile = suggestedFriends.first(where: { $0.id == id }) else { return }
        await sendFriendRequest(to: profile)
    }

    // MARK: - Invite link

    /// Single source of truth for the invite link — both the top "Invite"
    /// ShareLink and each contact's iMessage invite call this so the two
    /// sharing paths always produce the exact same link/message.
    func inviteLink(referrerID: UUID) -> URL {
        ReferralService.inviteLinkHTTPS(referrerID: referrerID)
    }

    func inviteMessage(referrerID: UUID) -> String {
        "Hey! Join me on Drivt, the car social media app for spotting cars and showing off your garage.\n\n\(inviteLink(referrerID: referrerID).absoluteString)"
    }

    // Holds the active realtime channel. Nil when not subscribed.
    private var requestsChannel: RealtimeChannelV2?

    /// The in-flight `load()` call, if any — cancelled before a new one starts
    /// so `.task` (on appear) and the realtime callback racing each other
    /// can't interleave and overwrite state out of order.
    private var loadTask: Task<Void, Never>?

    /// In-flight `search()` call, if any — cancelled before a new one starts
    /// since `search()` fires on every keystroke and a slow earlier query
    /// could otherwise resolve after a faster later one and clobber it.
    private var searchTask: Task<Void, Never>?

    deinit {
        // Safety net: if stop() was never called, clean up the channel.
        if let channel = requestsChannel {
            Task { await supabase.removeChannel(channel) }
        }
    }

    init() {
        // Off the main thread and non-blocking — see `hydrateFromCache()`.
        // `start()` (via `HomeView`'s `.task`) races this independently;
        // the emptiness guard inside `hydrateFromCache()` makes the order
        // safe either way.
        Task { [weak self] in
            await self?.hydrateFromCache()
        }
    }

    /// Reads the last-saved `SocialRelationsSnapshot` (if any) synchronously
    /// at init, so the suggested-friends carousel and friend-requests badge
    /// paint on frame 1 instead of holding an empty state for a full network
    /// round-trip. `performLoad()` still runs immediately after via
    /// `HomeView`'s `.task`/`start()` and overwrites this with fresh data
    /// once it resolves (stale-while-revalidate).
    private func hydrateFromCache() async {
        guard let userID = try? await supabase.auth.session.user.id,
              let snapshot = await SocialRelationsSnapshot.load(userID: userID)
        else { return }
        // `start()`'s network load may have already resolved (or be about
        // to, faster than this disk read) — never stomp real data with a
        // stale cache read that lands late.
        guard suggestedFriends.isEmpty, incomingRequests.isEmpty else { return }
        suggestedFriends = snapshot.suggestedFriends
        incomingRequests = snapshot.incomingRequests
    }

    /// Persists the current in-memory state — called after every successful
    /// load and after the optimistic send-request update, so the on-disk
    /// cache never lags behind what's on screen.
    private func persistCache() {
        Task {
            guard let userID = try? await supabase.auth.session.user.id else { return }
            SocialRelationsSnapshot(suggestedFriends: suggestedFriends, incomingRequests: incomingRequests).save(userID: userID)
        }
    }

    // MARK: - Lifecycle (called by HomeView)

    /// Loads initial data then starts the realtime subscription.
    /// Call this from `.task { }` in the view so it is automatically
    /// cancelled (and the view disappears) when the task is torn down.
    func start() async {
        await load()
        await subscribeToFriendships()
    }

    /// Removes the realtime channel. Call from `.onDisappear { }` in the view.
    func stop() async {
        guard let channel = requestsChannel else { return }
        await supabase.removeChannel(channel)
        requestsChannel = nil
    }

    // MARK: - Load

    func load() async {
        await load(refreshUnreadCount: true)
    }

    /// Called when the notification center sheet dismisses. Friend-request
    /// state may have changed in there (accept/decline), so that still needs
    /// a real refresh — but the unread notification count is already known
    /// exactly from the sheet's own local state at the moment it closes, so
    /// this skips `NotificationService.fetchUnreadCount()` entirely instead
    /// of re-deriving a number the caller can just hand over directly.
    func syncAfterNotificationCenterClose(unreadCount: Int) async {
        unreadNotificationCount = unreadCount
        await load(refreshUnreadCount: false)
    }

    private func load(refreshUnreadCount: Bool) async {
        loadTask?.cancel()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoad(refreshUnreadCount: refreshUnreadCount)
        }
        loadTask = task
        await task.value
    }

    private func performLoad(refreshUnreadCount: Bool) async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            async let friends  = service.fetchSuggestedFriends()
            async let requests = service.fetchIncomingRequests()
            async let unread    = fetchUnreadCountIfNeeded(refreshUnreadCount)

            let (f, r, u) = try await (friends, requests, unread)
            try Task.checkCancellation()
            suggestedFriends = f
            incomingRequests = r
            if let u { unreadNotificationCount = u }
            errorMessage = nil
            persistCache()
        } onError: { message in
            self.errorMessage = message
        }
    }

    private func fetchUnreadCountIfNeeded(_ shouldFetch: Bool) async throws -> Int? {
        guard shouldFetch else { return nil }
        return try await notificationService.fetchUnreadCount()
    }

    // MARK: - Send request

    func sendFriendRequest(to profile: Profile) async {
        guard !pendingIDs.contains(profile.id) else { return }
        pendingIDs.insert(profile.id)
        do {
            try await service.sendFriendRequest(to: profile.id)
        } catch {
            pendingIDs.remove(profile.id)
            errorMessage = error.localizedDescription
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
        isSearchLoading = true
        defer { isSearchLoading = false }
        await runCatchingCancellation {
            searchResults = try await service.searchUsers(byUsername: query)
        } onError: { message in
            self.errorMessage = message
        }
    }

    /// Resets the search bar's local state — called when the inline search
    /// bar collapses (Cancel tap or dismiss-overlay tap) so a stale query
    /// isn't sitting there the next time it's expanded.
    func clearSearch() {
        searchTask?.cancel()
        searchQuery = ""
        searchResults = []
        isSearchLoading = false
    }

    // MARK: - Realtime

    private func subscribeToFriendships() async {
        guard let myID = try? await supabase.auth.session.user.id else { return }

        let channel = service.makeIncomingRequestsChannel(userID: myID) {
            // Called from a background thread by the Realtime system.
            // Hop to MainActor before touching any @Published state.
            Task { @MainActor [weak self] in
                guard let self, !self.isLoading else { return }
                await self.load()
            }
        }

        await channel.subscribe()
        requestsChannel = channel
    }
}
