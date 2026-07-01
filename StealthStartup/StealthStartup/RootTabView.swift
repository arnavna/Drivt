//
//  RootTabView.swift
//  Apex
//
//  App shell. Five main tabs: Home, Crew, Camera, Games, Garage.
//  Home, Crew, Games, and Garage are built; Camera is a placeholder for now.
//

import SwiftUI

struct RootTabView: View {
    // Injected by RootView via .environmentObject(auth). Makes the signed-in
    // session available to this shell and every tab beneath it, so screens can
    // query "my" data without re-reading the session themselves.
    @EnvironmentObject private var auth: AuthService

    init() {
        configureBarAppearance()
    }

    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("Home", systemImage: "house.fill") }

            CrewView()
                .tabItem { Label("Crew", systemImage: "person.2.fill") }

            PlaceholderScreen(title: "Camera", systemImage: "camera.fill")
                .tabItem { Label("Camera", systemImage: "camera.fill") }

            GamesView()
                .tabItem { Label("Games", systemImage: "flag.checkered") }

            GarageView()
                .tabItem { Label("Garage", systemImage: "car.2.fill") }
        }
        .tint(AppColor.brakeOrange)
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
