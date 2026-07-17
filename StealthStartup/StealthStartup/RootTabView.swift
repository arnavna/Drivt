import Combine

//
//  RootTabView.swift
//  Apex
//
//  App shell. Five main tabs: Home, Map, Camera, Games, Garage.
//

import SwiftUI

struct RootTabView: View {
    // Injected by RootView via .environmentObject(auth). Makes the signed-in
    // session available to this shell and every tab beneath it, so screens can
    // query "my" data without re-reading the session themselves.
    @EnvironmentObject private var auth: AuthService

    // Shared across every tab so a view (e.g. Home) can switch tabs and
    // deep-link into another tab's destination without owning its path.
    // Owned by StealthStartupApp (not here) so PushNotificationAppDelegate
    // can also hold a reference and route a tapped push notification —
    // injected the same way `auth` is.
    @EnvironmentObject private var router: AppRouter

    // One NavigationPath per tab, so each tab keeps its own push history.
    @State private var homePath = NavigationPath()
    @State private var crewPath = NavigationPath()
    @State private var cameraPath = NavigationPath()
    @State private var gamesPath = NavigationPath()
    @State private var garagePath = NavigationPath()

    init() {
        configureBarAppearance()
    }

    var body: some View {
        TabView(selection: selectionBinding) {
            NavigationStack(path: $homePath) { HomeView() }
                .tabItem { Label("Home", systemImage: "house.fill") }
                .tag(AppRouter.Tab.home)

            NavigationStack(path: $crewPath) { CrewView() }
                .tabItem { Label("Map", systemImage: "map.fill") }
                .tag(AppRouter.Tab.crew)

            NavigationStack(path: $cameraPath) { CameraSpottingView() }
                .tabItem { Label("Camera", systemImage: "camera.fill") }
                .tag(AppRouter.Tab.camera)

            NavigationStack(path: $gamesPath) { GamesView() }
                .tabItem { Label("Games", systemImage: "flag.checkered") }
                .tag(AppRouter.Tab.games)

            NavigationStack(path: $garagePath) { GarageView() }
                .tabItem { Label("Garage", systemImage: "car.2.fill") }
                .tag(AppRouter.Tab.garage)
        }
        .tint(AppColor.brakeOrange)
    }

    /// TabView calls this binding's setter even when the tapped tab is
    /// already selected, so re-tapping the active tab pops it to root
    /// instead of just no-op'ing.
    private var selectionBinding: Binding<AppRouter.Tab> {
        Binding(
            get: { router.selectedTab },
            set: { newValue in
                if newValue == router.selectedTab {
                    switch newValue {
                    case .home:
                        homePath = NavigationPath()
                        // Standard iOS re-tap: scroll to top + refresh feed
                        // — see `AppRouter.homeTabResetTrigger`.
                        router.requestHomeTabReset()
                    case .crew:
                        crewPath = NavigationPath()
                        // Re-center the map on the user's live location —
                        // see `AppRouter.mapTabResetTrigger`.
                        router.requestMapTabReset()
                    case .camera:
                        cameraPath = NavigationPath()
                        // Camera has no nav-stack destinations to pop to
                        // (CameraSpottingView is the root and only screen),
                        // so re-tapping its icon needs its own signal to mean
                        // anything — hard-resets the live capture/review
                        // state instead (see `AppRouter.cameraTabResetTrigger`).
                        router.requestCameraHardReset()
                    case .games:
                        // Games' root dashboard IS `gamesPath`'s root — this
                        // reset alone already satisfies "pop back to the
                        // root Games dashboard," no separate trigger needed.
                        gamesPath = NavigationPath()
                    case .garage:
                        garagePath = NavigationPath()
                        // Reset to the Cars tab, scroll-to-top, visible
                        // refresh — see `AppRouter.garageTabResetTrigger`.
                        router.requestGarageTabReset()
                    }
                }
                router.selectedTab = newValue
            }
        )
    }

    /// Keep the tab bar dark/warm to match the Night Drive theme.
    private func configureBarAppearance() {
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = UIColor(AppColor.surface)
        UITabBar.appearance().standardAppearance = appearance
        UITabBar.appearance().scrollEdgeAppearance = appearance
    }
}

#Preview {
    RootTabView()
        .environmentObject(AppRouter())
}
