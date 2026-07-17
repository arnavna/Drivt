import Foundation
import Combine
import Supabase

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

    init() {
        // Off the main thread and non-blocking — see `hydrateFromCache()`.
        // `load()` (via `NotificationCenterView`'s `.task`) races this
        // independently; the emptiness guard inside `hydrateFromCache()`
        // makes the order safe either way.
        Task { [weak self] in
            await self?.hydrateFromCache()
        }
    }

    /// Reads the last-saved `NotificationsSnapshot` (if any) synchronously
    /// at init, so the sheet paints last-known notifications + incoming
    /// requests on frame 1 instead of holding an empty/loading state for a
    /// full network round-trip. `performLoad()` still runs immediately after
    /// via `NotificationCenterView`'s `.task`/`load()` and overwrites this
    /// with fresh data once it resolves (stale-while-revalidate).
    private func hydrateFromCache() async {
        guard let userID = try? await supabase.auth.session.user.id,
              let snapshot = await NotificationsSnapshot.load(userID: userID)
        else { return }
        // `load()`'s network fetch may have already resolved (or be about
        // to, faster than this disk read) — never stomp real data with a
        // stale cache read that lands late.
        guard notifications.isEmpty, incomingRequests.isEmpty else { return }
        notifications = snapshot.notifications
        incomingRequests = snapshot.incomingRequests
    }

    /// Persists the current in-memory state — called after the initial load
    /// and after every optimistic mutation (mark read, mark all read,
    /// accept/decline) so the on-disk cache never lags behind what's on
    /// screen, and a cold start right after an action reflects it too.
    private func persistCache() {
        Task {
            guard let userID = try? await supabase.auth.session.user.id else { return }
            NotificationsSnapshot(notifications: notifications, incomingRequests: incomingRequests).save(userID: userID)
        }
    }

    /// A read (PAST WEEK / EARLIER) group for section display. "NEW" isn't
    /// one of these — the view renders it separately since it needs a
    /// bespoke empty-state banner rather than the generic "no notifications" text.
    struct Section: Identifiable {
        let title: String
        /// Calendar start-of-day for this bucket — used as the lower bound
        /// of the "Clear" range (see `clearNotifications(inRange:)`), not
        /// just for display.
        let day: Date
        let notifications: [NotificationFeedEntry]
        var id: Date { day }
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
            Section(title: Self.dayTitle(for: day, calendar: calendar), day: day, notifications: byDay[day] ?? [])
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
            persistCache()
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

    /// Removes the request locally first (zero perceptible lag on tap),
    /// then fires the accept write in the background — matches
    /// `markRead`'s optimistic-first pattern. Rolled back on failure.
    func acceptRequest(_ request: IncomingRequest) async {
        let previous = incomingRequests
        incomingRequests.removeAll { $0.id == request.id }
        persistCache()
        do {
            try await service.acceptRequest(request.friendship)
        } catch {
            incomingRequests = previous
            persistCache()
            errorMessage = error.localizedDescription
        }
    }

    func declineRequest(_ request: IncomingRequest) async {
        let previous = incomingRequests
        incomingRequests.removeAll { $0.id == request.id }
        persistCache()
        do {
            try await service.declineRequest(request.friendship)
        } catch {
            incomingRequests = previous
            persistCache()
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
        persistCache()
        do {
            try await notificationService.markAsRead(id: notification.id)
        } catch {
            notifications[index].isRead = false
            persistCache()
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
        persistCache()
        do {
            try await notificationService.markAllAsRead()
        } catch {
            notifications = previous
            persistCache()
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Delete (queued undo)

    /// Swiped-away rows waiting out `undoWindow` before their DELETE
    /// actually fires — keyed by notification id so multiple swipes queue
    /// independently (each with its own timer), and `undoLastDeletions()`
    /// can restore all of them at once. Deliberately not part of
    /// `NotificationsSnapshot`/`persistCache()`: this is transient in-flight
    /// UI state, not durable data — a cold relaunch mid-undo-window should
    /// just see the row already gone, same as if the window had expired.
    @Published private(set) var pendingDeletions: [UUID: (entry: NotificationFeedEntry, task: Task<Void, Never>)] = [:]

    /// Non-nil while at least one deletion is pending undo — drives the
    /// floating toast. Pluralizes with `pendingDeletions.count` so stacking
    /// multiple swipes reads as "N notifications deleted" rather than the
    /// banner text silently overwriting itself per swipe.
    @Published private(set) var undoBannerText: String?

    private static let undoWindow: TimeInterval = 4

    /// Swipe-to-delete: removes `notification` locally first (zero
    /// perceptible lag on swipe), then queues the actual DELETE behind a
    /// `undoWindow`-second timer rather than firing it immediately — gives
    /// `undoLastDeletions()` a window to cancel it and put the row back
    /// before anything hits the network.
    func deleteNotification(_ notification: NotificationFeedEntry) async {
        guard notifications.contains(where: { $0.id == notification.id }) else { return }
        notifications.removeAll { $0.id == notification.id }
        persistCache()

        let id = notification.id
        let task = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(Self.undoWindow * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.finalizeDeletion(id: id)
        }
        pendingDeletions[id] = (notification, task)
        updateUndoBannerText()
    }

    /// Fires once a queued deletion's undo window has elapsed uncancelled —
    /// the actual network DELETE. Never rolls `notifications` back on
    /// failure: the row already left the visible list when the swipe
    /// happened, and by this point the undo window is gone too, so there's
    /// no user-facing action left to retry from; just surface the error.
    private func finalizeDeletion(id: UUID) async {
        guard pendingDeletions[id] != nil else { return }
        pendingDeletions[id] = nil
        updateUndoBannerText()
        do {
            try await notificationService.deleteNotification(id: id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func updateUndoBannerText() {
        switch pendingDeletions.count {
        case 0:  undoBannerText = nil
        case 1:  undoBannerText = "Notification deleted"
        default: undoBannerText = "\(pendingDeletions.count) notifications deleted"
        }
    }

    /// Toast "Undo" tap: cancels every queued deletion's timer (so none of
    /// them reach the network), restores all their rows, and re-sorts by
    /// `createdAt` since restoring out of removal-order would otherwise
    /// leave them out of place in the feed.
    func undoLastDeletions() {
        guard !pendingDeletions.isEmpty else { return }
        for (_, pending) in pendingDeletions {
            pending.task.cancel()
            notifications.append(pending.entry)
        }
        notifications.sort { $0.createdAt > $1.createdAt }
        pendingDeletions.removeAll()
        undoBannerText = nil
        persistCache()
    }

    /// Swipe-to-dismiss on the toast itself: unlike `undoLastDeletions()`,
    /// this only hides the banner — the queued deletions' timers keep
    /// running and still fire once `undoWindow` elapses. Dismissing the
    /// toast is "stop showing me this," not "undo the delete."
    func dismissUndoToast() {
        undoBannerText = nil
    }

    /// Called from the view's `.onDisappear`: a dismissed sheet shouldn't
    /// leave deletions hanging for `undoWindow` seconds with no toast left
    /// to undo them from — cancel the timers and fire their DELETEs right
    /// away instead. Captures only `notificationService` (a plain struct)
    /// and the ids, not `self`, so the writes complete even if this view
    /// model deallocates the instant the view goes away.
    func onDisappearCleanup() {
        guard !pendingDeletions.isEmpty else { return }
        let ids = Array(pendingDeletions.keys)
        for (_, pending) in pendingDeletions {
            pending.task.cancel()
        }
        pendingDeletions.removeAll()
        undoBannerText = nil

        let service = notificationService
        Task {
            for id in ids {
                try? await service.deleteNotification(id: id)
            }
        }
    }

    // MARK: - Delete (day-scoped batch)

    /// "Clear" on a section header — scoped strictly to that section's
    /// calendar day (`[start, end)`), not that day and everything older.
    /// Drops the matching rows locally first, then fires the one bulk
    /// DELETE (`NotificationService.deleteNotifications(inDateRange:)`)
    /// rather than a request per row.
    func clearNotifications(inRange range: Range<Date>) async {
        let previous = notifications
        notifications.removeAll { range.contains($0.createdAt) }
        persistCache()
        refillIfSparse()
        do {
            try await notificationService.deleteNotifications(inDateRange: range)
        } catch {
            notifications = previous
            persistCache()
            errorMessage = error.localizedDescription
        }
    }

    /// Below this many visible rows, a day-scoped "Clear" can leave the feed
    /// looking sparse/half-empty even though more history exists a page
    /// away — `refillIfSparse()` tops it back up automatically instead of
    /// making the user pull-to-refresh or scroll to trigger `loadMoreNotifications()`.
    private static let pageRefillThreshold = 12

    /// Fire-and-forget: `loadMoreNotifications()` already guards against
    /// overlapping/duplicate fetches (`isLoadingMore`/`isLoading`/`nextPage`),
    /// so this is safe to call speculatively without awaiting it here — the
    /// caller (`clearNotifications(inRange:)`) shouldn't block its own
    /// optimistic UI update on a background page fetch.
    private func refillIfSparse() {
        guard notifications.count < Self.pageRefillThreshold, hasMorePages else { return }
        Task { await loadMoreNotifications() }
    }
}
