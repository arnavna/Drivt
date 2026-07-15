import Foundation
import Combine

@MainActor
final class NotificationCenterViewModel: ObservableObject {
    @Published var incomingRequests: [IncomingRequest] = []
    @Published var notifications: [NotificationFeedEntry] = []
    @Published var isLoading = false
    @Published var isLoadingMore = false
    @Published var errorMessage: String?

    /// True as long as the most recently loaded page came back full — a
    /// short page (or an empty one) means the `notifications` table has no
    /// more rows past what's already loaded. Reset to `true` on every fresh
    /// `load()` since a pull-to-refresh restarts pagination from page 0.
    @Published private(set) var hasMorePages = true

    /// Next page to fetch — `0`-indexed, matching `NotificationService.fetchNotifications(page:)`.
    private var nextPage = 0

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

    /// Read notifications bucketed by calendar day ("Today", "Yesterday",
    /// then "MMM d") rather than one giant "PAST WEEK" block — keeps a dense
    /// feed scannable instead of reading as a single undifferentiated wall.
    /// New pages appended by `loadMoreNotifications()` land in `notifications`
    /// and re-bucket automatically since this is computed from the full array.
    var readNotificationSections: [Section] {
        let calendar = Calendar.current
        let read = notifications.filter(\.isRead)

        var order: [Date] = []
        var byDay: [Date: [NotificationFeedEntry]] = [:]
        for entry in read {
            let day = calendar.startOfDay(for: entry.createdAt)
            if byDay[day] == nil {
                order.append(day)
            }
            byDay[day, default: []].append(entry)
        }

        return order.map { day in
            Section(title: Self.dayTitle(for: day, calendar: calendar), notifications: byDay[day] ?? [])
        }
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM d"
        return formatter
    }()

    private static func dayTitle(for day: Date, calendar: Calendar) -> String {
        if calendar.isDateInToday(day) { return "Today" }
        if calendar.isDateInYesterday(day) { return "Yesterday" }
        return dayFormatter.string(from: day)
    }

    var unreadCount: Int {
        newNotifications.count
    }

    /// In-flight `load()` call — cancelled before a new one starts.
    private var loadTask: Task<Void, Never>?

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
            async let feed = notificationService.fetchNotifications(page: 0)

            let (r, n) = try await (requests, feed)
            try Task.checkCancellation()
            incomingRequests = r
            notifications = n
            nextPage = 1
            hasMorePages = n.count == NotificationService.pageSize
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }
    }

    /// Fetches the next page (`NotificationService.pageSize` rows) and appends it — called when the feed's
    /// trailing row/footer appears. `readNotificationSections` re-buckets
    /// automatically since it's computed from `notifications`, so newly
    /// appended rows land in their correct day section (or a new one) with
    /// no extra bookkeeping here.
    func loadMoreNotifications() async {
        // Bail if: no more pages, a page fetch is already in flight, the
        // initial load hasn't finished (would race page 0), or pagination
        // hasn't been seeded yet (`nextPage == 0` means `load()` never ran).
        guard hasMorePages, !isLoadingMore, !isLoading, nextPage > 0 else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await notificationService.fetchNotifications(page: nextPage)
            notifications.append(contentsOf: page)
            nextPage += 1
            hasMorePages = page.count == NotificationService.pageSize
        } catch {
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
