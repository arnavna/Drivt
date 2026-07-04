import Foundation
import UserNotifications

/// Schedules the daily "spot a car" local notification and persists whether
/// the user wants it. Purely on-device — no server/DB involved, so this
/// follows the `ReferralService` static-enum shape rather than the
/// actor/service-layer pattern used for Supabase-backed services. Named
/// `ReminderService` (not `NotificationService`) to avoid colliding with
/// `Services/NotificationService.swift`, which is an unrelated in-app
/// activity-feed service.
enum ReminderService {

    // Single source of truth for the reminder copy.
    static let title = "Spot a car today"
    static let body = "Spot a car today — the challenge ends soon."

    private static let identifier = "dailyCarSpotReminder"
    private static let enabledKey = "dailyReminderEnabled"
    private static let reminderHour = 18

    /// Defaults to on until the user explicitly toggles it off.
    static var isEnabled: Bool {
        get {
            if UserDefaults.standard.object(forKey: enabledKey) == nil { return true }
            return UserDefaults.standard.bool(forKey: enabledKey)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: enabledKey)
            if newValue {
                scheduleDailyReminder()
            } else {
                cancelDailyReminder()
            }
        }
    }

    /// Requests notification permission once per install, then schedules the
    /// reminder if permission is granted and the toggle is on. Safe to call
    /// on every launch — `UNUserNotificationCenter` no-ops on repeat requests
    /// once the user has already answered the system prompt.
    static func requestAuthorizationIfNeeded() async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()

        switch settings.authorizationStatus {
        case .notDetermined:
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            if granted && isEnabled {
                scheduleDailyReminder()
            }
        case .authorized, .provisional:
            if isEnabled {
                scheduleDailyReminder()
            }
        default:
            break
        }
    }

    static func scheduleDailyReminder() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        var dateComponents = DateComponents()
        dateComponents.hour = reminderHour
        let trigger = UNCalendarNotificationTrigger(dateMatching: dateComponents, repeats: true)

        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
        center.add(request)
    }

    static func cancelDailyReminder() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [identifier])
    }
}
