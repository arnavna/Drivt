import Combine

//
//  RootTabView.swift
//  Apex
//
//  App shell. Five main tabs: Home, Crew, Camera, Games, Garage.
//

import SwiftUI

struct RootTabView: View {
    // Injected by RootView via .environmentObject(auth). Makes the signed-in
    // session available to this shell and every tab beneath it, so screens can
    // query "my" data without re-reading the session themselves.
    @EnvironmentObject private var auth: AuthService

    private enum Tab: Hashable {
        case home, crew, camera, games, garage
    }

    @State private var selection: Tab = .home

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
                .tag(Tab.home)

            NavigationStack(path: $crewPath) { CrewView() }
                .tabItem { Label("Crew", systemImage: "person.2.fill") }
                .tag(Tab.crew)

            NavigationStack(path: $cameraPath) { CameraSpottingView() }
                .tabItem { Label("Camera", systemImage: "camera.fill") }
                .tag(Tab.camera)

            NavigationStack(path: $gamesPath) { GamesView() }
                .tabItem { Label("Games", systemImage: "flag.checkered") }
                .tag(Tab.games)

            NavigationStack(path: $garagePath) { GarageView() }
                .tabItem { Label("Garage", systemImage: "car.2.fill") }
                .tag(Tab.garage)
        }
        .tint(AppColor.brakeOrange)
    }

    /// TabView calls this binding's setter even when the tapped tab is
    /// already selected, so re-tapping the active tab pops it to root
    /// instead of just no-op'ing.
    private var selectionBinding: Binding<Tab> {
        Binding(
            get: { selection },
            set: { newValue in
                if newValue == selection {
                    switch newValue {
                    case .home: homePath = NavigationPath()
                    case .crew: crewPath = NavigationPath()
                    case .camera: cameraPath = NavigationPath()
                    case .games: gamesPath = NavigationPath()
                    case .garage: garagePath = NavigationPath()
                    }
                }
                selection = newValue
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
}
