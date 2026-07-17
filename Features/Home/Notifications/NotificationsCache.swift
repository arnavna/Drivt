import Foundation

/// Disk-cached snapshot of the notification center's first page, written by
/// `NotificationCenterViewModel` and read synchronously at init so the sheet
/// paints last-known notifications + incoming requests on frame 1 — see
/// `JSONDiskCache` and `HomeFeedSnapshot` for the same pattern.
struct NotificationsSnapshot: Codable {
    let notifications: [NotificationFeedEntry]
    let incomingRequests: [IncomingRequest]

    private static func cacheKey(userID: UUID) -> String { "notifications-\(userID.uuidString)" }

    static func load(userID: UUID) async -> NotificationsSnapshot? {
        await JSONDiskCache.shared.load(NotificationsSnapshot.self, key: cacheKey(userID: userID))
    }

    func save(userID: UUID) {
        JSONDiskCache.shared.save(self, key: Self.cacheKey(userID: userID))
    }

    /// Called by `AuthService.signOut()` so a cache written under one
    /// account can never be read back for a different one signing in on the
    /// same device.
    static func clear(userID: UUID) {
        JSONDiskCache.shared.clear(key: cacheKey(userID: userID))
    }
}
