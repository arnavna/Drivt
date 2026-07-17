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

    /// Set alongside `selectedTab` when deep-linking into a specific game.
    /// The Games tab observes this, pushes it onto its own `navigationPath`,
    /// and clears it back to nil once consumed.
    @Published var pendingGameID: UUID?

    /// Same consume-and-clear pattern as `pendingGameID`, but pushes
    /// `LeaderboardRoute` (→ `GameLeaderboardView`) instead of a plain
    /// `UUID` (→ `ActiveGameView`) — set by `showGameLeaderboard`, e.g. from
    /// the Home feed's "View full leaderboard" row.
    @Published var pendingLeaderboardGameID: UUID?

    /// Set by a tapped push notification whose type has no dedicated
    /// destination (see `PushNotificationAppDelegate.didReceive response:`)
    /// — anything that isn't a `game_id`-carrying type, which goes through
    /// `showGame` instead. `HomeView` observes this to open the Notification
    /// Center sheet, then clears it back to false once consumed, mirroring
    /// `pendingGameID`'s consume-and-clear pattern.
    @Published var pendingNotificationTap: Bool = false

    /// Mirrored from `HomeViewModel.isLoadingData` (the actual loader) — lets
    /// `RootView`, which sits above `RootTabView` and has no access to
    /// `HomeView`'s private `@StateObject`, know when Home's first load has
    /// finished so it can fade out the startup splash. Starts `false` to
    /// match `HomeViewModel.isLoadingData`'s initial `true`.
    @Published var isHomeDataLoaded: Bool = false

    /// Set alongside `selectedTab` when the Notification Center's offline-
    /// sync row is tapped (see `NotificationCenterView`). Carries only the
    /// id, not the `DraftSpot` itself — `SpotUploadQueue.shared.pendingDrafts`
    /// stays the single source of truth, so this can't hand the Camera tab a
    /// stale copy if the draft's already been flushed/removed by the time it
    /// consumes this. Mirrors `pendingGameID`'s consume-and-clear pattern.
    @Published var pendingOfflineDraftReviewID: UUID?

    /// Bumped by `RootTabView` when the user re-taps the already-selected
    /// Camera tab icon. `CameraSpottingViewModel` isn't a true app-wide
    /// singleton (it's a `@StateObject` owned by `CameraSpottingView`, same
    /// as every other tab's root view model) — this trigger is how a tap on
    /// a tab bar icon, which only `RootTabView` sees, reaches into it to
    /// force a hard reset. A plain `Int` (not a `Bool`) so two consecutive
    /// re-taps in a row are two distinct, observable changes rather than a
    /// no-op the second time.
    @Published var cameraTabResetTrigger: Int = 0

    /// Same re-tap pattern as `cameraTabResetTrigger`, for Home — see
    /// `HomeView`'s handler (scroll-to-top + feed refresh).
    @Published var homeTabResetTrigger: Int = 0

    /// Same re-tap pattern as `cameraTabResetTrigger`, for the Map tab —
    /// see `CrewMapView`'s handler (re-center on the user's live location).
    @Published var mapTabResetTrigger: Int = 0

    /// Same re-tap pattern as `cameraTabResetTrigger`, for Garage — see
    /// `GarageView`'s handler (reset to the Cars tab, scroll-to-top, visible
    /// refresh).
    @Published var garageTabResetTrigger: Int = 0

    func showGame(_ gameID: UUID) {
        pendingGameID = gameID
        selectedTab = .games
    }

    /// Cross-tab "View full leaderboard" — see `pendingLeaderboardGameID`.
    func showGameLeaderboard(_ gameID: UUID) {
        pendingLeaderboardGameID = gameID
        selectedTab = .games
    }

    func showNotificationCenter() {
        pendingNotificationTap = true
        selectedTab = .home
    }

    /// Switches to the Camera tab and hands it a specific queued offline
    /// draft to load straight into the review carousel — see
    /// `CameraSpottingView`'s consume-and-clear `onChange`/`onAppear`.
    func showOfflineDraftReview(_ draftID: UUID) {
        pendingOfflineDraftReviewID = draftID
        selectedTab = .camera
    }

    /// Called by `RootTabView.selectionBinding` when the Camera tab icon is
    /// tapped while already selected — see `cameraTabResetTrigger`.
    func requestCameraHardReset() {
        cameraTabResetTrigger += 1
    }

    /// Called by `RootTabView.selectionBinding` when the Home tab icon is
    /// tapped while already selected — see `homeTabResetTrigger`.
    func requestHomeTabReset() {
        homeTabResetTrigger += 1
    }

    /// Called by `RootTabView.selectionBinding` when the Map tab icon is
    /// tapped while already selected — see `mapTabResetTrigger`.
    func requestMapTabReset() {
        mapTabResetTrigger += 1
    }

    /// Called by `RootTabView.selectionBinding` when the Garage tab icon is
    /// tapped while already selected — see `garageTabResetTrigger`.
    func requestGarageTabReset() {
        garageTabResetTrigger += 1
    }
}
