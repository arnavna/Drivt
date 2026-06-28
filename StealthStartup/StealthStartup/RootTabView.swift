//
//  RootTabView.swift
//  Apex
//
//  App shell. Five main tabs: Home, Crew, Camera, Games, Garage.
//  Only Home is built; the rest are placeholders for now.
//

import SwiftUI

struct RootTabView: View {
    init() {
        configureBarAppearance()
    }

    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("Home", systemImage: "house.fill") }

            PlaceholderScreen(title: "Crew", systemImage: "person.2.fill")
                .tabItem { Label("Crew", systemImage: "person.2.fill") }

            PlaceholderScreen(title: "Camera", systemImage: "camera.fill")
                .tabItem { Label("Camera", systemImage: "camera.fill") }

            PlaceholderScreen(title: "Games", systemImage: "flag.checkered")
                .tabItem { Label("Games", systemImage: "flag.checkered") }

            PlaceholderScreen(title: "Garage", systemImage: "car.2.fill")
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
