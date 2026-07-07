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

    // Car strip remains static (Person 2's domain).
    private let car = HomeSampleData.currentCar

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    header

                    CurrentCarStrip(car: car)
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
    }

    // MARK: - Header (unchanged)

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Apex")
                    .font(.title2.weight(.bold))
                    .foregroundStyle(AppColor.textMain)
                Text("Olney Drivers")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppColor.textMuted)
            }

            Spacer()

            Image(systemName: "magnifyingglass")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(AppColor.textMuted)
                .frame(width: 36, height: 36)

            Circle()
                .fill(AppColor.raised)
                .frame(width: 36, height: 36)
                .overlay(
                    Text("Y")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(AppColor.textMain)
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
