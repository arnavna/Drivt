import Foundation
import SwiftUI
import Combine

/// App-wide tab selection + cross-tab deep-link target, shared via
/// `.environmentObject` from `RootTabView` down to every tab. Lets a view in
/// one tab (e.g. Home) switch tabs and push a destination onto another tab's
/// own `NavigationPath` without owning that path itself.
@MainActor
final class AppRouter: ObservableObject {
    enum Tab: Hashable {
        case home, crew, camera, games, garage
    }

    @Published var selectedTab: Tab = .home

    /// Mirrored from `HomeSocialViewModel.unreadNotificationCount` (the
    /// actual fetcher) so the Home tab badge in `RootTabView` — which sits
    /// above `HomeView` and has no access to its private `@StateObject` —
    /// can see the current count.
    @Published var unreadNotificationCount: Int = 0

    /// Set alongside `selectedTab` when deep-linking into a specific game.
    /// The Games tab observes this, pushes it onto its own `navigationPath`,
    /// and clears it back to nil once consumed.
    @Published var pendingGameID: UUID?

    /// Set by a tapped push notification whose type has no dedicated
    /// destination (see `PushNotificationAppDelegate.didReceive response:`)
    /// — anything that isn't a `game_id`-carrying type, which goes through
    /// `showGame` instead. `HomeView` observes this to open the Notification
    /// Center sheet, then clears it back to false once consumed, mirroring
    /// `pendingGameID`'s consume-and-clear pattern.
    @Published var pendingNotificationTap: Bool = false

    func showGame(_ gameID: UUID) {
        pendingGameID = gameID
        selectedTab = .games
    }

    func showNotificationCenter() {
        pendingNotificationTap = true
        selectedTab = .home
    }
}
