import Combine

//
//  HomeView.swift
//  Apex
//
//  Personal / social landing page: a compact current-car strip, a small
//  challenge/status card, then a live feed of friend activity.
//

import SwiftUI

struct HomeView: View {
    @StateObject private var viewModel = HomeViewModel()
    @State private var previewedUserID: UUID?
    @State private var showSettings = false

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    header

                    if let dailyDriverCar = viewModel.dailyDriverCar {
                        CurrentCarStrip(car: dailyDriverCar)
                    }
                    if let homeChallenge = viewModel.homeChallenge {
                        ChallengeCard(challenge: homeChallenge)
                    }

                    Text("Friend activity")
                        .font(.headline)
                        .foregroundStyle(AppColor.textMain)
                        .padding(.top, 4)

                    feed
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .refreshable { await viewModel.refresh() }
        }
        .navigationDestination(for: ActivityCarRef.self) { carRef in
            ActivityCarDetailView(carRef: carRef)
        }
        .task { await viewModel.start() }
        .onDisappear { Task { await viewModel.stop() } }
        .alert("Error", isPresented: Binding(
            get:  { viewModel.errorMessage != nil },
            set:  { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .sheet(item: $previewedUserID) { userID in
            ProfilePreviewView(userID: userID)
        }
        .sheet(isPresented: $showSettings, onDismiss: {
            Task { await viewModel.refresh() }
        }) {
            SettingsView()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Text("Apex")
                .font(.title2.weight(.bold))
                .foregroundStyle(AppColor.textMain)

            Spacer()

            AvatarView(
                displayName: viewModel.profile?.displayName,
                username: viewModel.profile?.username,
                avatarURL: viewModel.profile?.avatarURL,
                size: 36,
                onTap: { showSettings = true }
            )
        }
        .padding(.top, 8)
    }

    // MARK: - Feed

    @ViewBuilder
    private var feed: some View {
        if viewModel.isLoading && viewModel.friendActivities.isEmpty {
            HStack(spacing: 8) {
                ProgressView().tint(AppColor.textFaint)
                Text("Loading activity…")
                    .font(.subheadline)
                    .foregroundStyle(AppColor.textFaint)
            }
            .padding(.vertical, 16)
        } else if viewModel.friendActivities.isEmpty {
            Text("No activity yet. Add friends to see their spots and drives here.")
                .font(.subheadline)
                .foregroundStyle(AppColor.textFaint)
                .padding(.vertical, 16)
        } else {
            VStack(spacing: 0) {
                let items = viewModel.friendActivities
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    ActivityFeedRow(item: item, onTapAvatar: { previewedUserID = $0 })
                    if index < items.count - 1 {
                        Divider().overlay(AppColor.border)
                    }
                }
            }
        }
    }
}

#Preview {
    HomeView()
        .preferredColorScheme(.dark)
}
