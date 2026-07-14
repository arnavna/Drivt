import Foundation
import Combine

@MainActor
final class NotificationCenterViewModel: ObservableObject {
    @Published var incomingRequests: [IncomingRequest] = []
    @Published var searchQuery: String = ""
    @Published var searchResults: [Profile] = []
    @Published var sentRequestIDs: Set<UUID> = []
    @Published var notifications: [NotificationFeedEntry] = []
    @Published var isLoading = false
    @Published var isSearching = false
    @Published var errorMessage: String?

    private let service = FriendService()
    private let notificationService = NotificationService()

    /// A read (PAST WEEK / EARLIER) group for section display. "NEW" isn't
    /// one of these — the view renders it separately since it needs a
    /// bespoke empty-state banner rather than the generic "no notifications" text.
    struct Section: Identifiable {
        let title: String
        let notifications: [NotificationFeedEntry]
        var id: String { title }
    }

    var newNotifications: [NotificationFeedEntry] {
        notifications.filter { !$0.isRead }
    }

    /// PAST WEEK / EARLIER only, in display order. Only non-empty groups are
    /// included, so the view never has to special-case an empty "EARLIER" header.
    var readNotificationSections: [Section] {
        let sevenDaysAgo = Date().addingTimeInterval(-7 * 24 * 3600)
        let pastWeek = notifications.filter { $0.isRead && $0.createdAt >= sevenDaysAgo }
        let earlier  = notifications.filter { $0.isRead && $0.createdAt < sevenDaysAgo }

        return [
            Section(title: "PAST WEEK", notifications: pastWeek),
            Section(title: "EARLIER",   notifications: earlier),
        ].filter { !$0.notifications.isEmpty }
    }

    var unreadCount: Int {
        newNotifications.count
    }

    /// In-flight `load()`/`search()` calls — cancelled before a new one starts.
    /// `search()` in particular fires on every keystroke, so without this a
    /// slow earlier query could resolve after a faster later one and clobber
    /// its results.
    private var loadTask: Task<Void, Never>?
    private var searchTask: Task<Void, Never>?

    /// Egress guard for pull-to-refresh: `refresh()` is a free-standing user
    /// gesture (unlike `load()`, which only fires once per sheet presentation),
    /// so without a cooldown a user spamming the pull gesture could fire
    /// unbounded reads against `notifications`/`friendships`. `load()` itself
    /// stamps this on every fetch — including the initial one — so the clock
    /// starts ticking from first appearance, not just after the first manual pull.
    private var lastFetchTime: Date?
    private static let refreshCooldown: TimeInterval = 60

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

    /// Pull-to-refresh entry point. Exits instantly with no network request
    /// if the last fetch (initial load or a prior refresh) was within
    /// `refreshCooldown` — see the egress guardrails in `lastFetchTime`'s doc.
    func refresh() async {
        if let lastFetchTime, Date().timeIntervalSince(lastFetchTime) < Self.refreshCooldown {
            return
        }
        await load()
    }

    private func performLoad() async {
        isLoading = true
        lastFetchTime = Date()
        defer { isLoading = false }
        await runCatchingCancellation {
            async let requests = service.fetchIncomingRequests()
            async let feed = notificationService.fetchNotifications()

            let (r, n) = try await (requests, feed)
            try Task.checkCancellation()
            incomingRequests = r
            notifications = n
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

    // MARK: - Mark as read

    /// Flips `notification` to read locally first (zero perceptible lag on
    /// tap), then fires the single-row UPDATE in the background. Rolls the
    /// local flip back only on failure — a no-op on an already-read row, so
    /// re-tapping (or re-routing through) a row already marked read costs no
    /// extra request.
    func markRead(_ notification: NotificationFeedEntry) async {
        guard !notification.isRead, let index = notifications.firstIndex(where: { $0.id == notification.id }) else { return }
        notifications[index].isRead = true
        do {
            try await notificationService.markAsRead(id: notification.id)
        } catch {
            notifications[index].isRead = false
            errorMessage = error.localizedDescription
        }
    }

    /// Flips every unread row locally, then fires the one bulk UPDATE
    /// (`NotificationService.markAllAsRead`) rather than a request per row.
    /// No-ops with zero network calls when nothing is unread, so a stray
    /// extra tap on the toolbar button never costs a request.
    func markAllAsRead() async {
        guard unreadCount > 0 else { return }
        let previous = notifications
        for index in notifications.indices where !notifications[index].isRead {
            notifications[index].isRead = true
        }
        do {
            try await notificationService.markAllAsRead()
        } catch {
            notifications = previous
            errorMessage = error.localizedDescription
        }
    }
}
