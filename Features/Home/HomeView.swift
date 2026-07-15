import Combine

//
//  HomeView.swift
//  Apex
//
//  Personal / social landing page: a compact current-car strip, a small
//  challenge/status card, a friend-requests banner, then a live feed of
//  friend activity (led by an "Invite Friends" entry).
//

import SwiftUI

struct HomeView: View {
    @StateObject private var viewModel = HomeViewModel()
    @StateObject private var social = HomeSocialViewModel()
    @EnvironmentObject private var auth: AuthService
    @EnvironmentObject private var router: AppRouter
    @State private var previewedUserID: UUID?
    @State private var showingRequests = false
    @State private var showSettings = false
    @State private var showInviteShareSheet = false
    /// Kept in sync via `NotificationCenterView`'s `onUnreadCountChange` while
    /// the sheet is open, so its dismissal can hand the exact final count
    /// back to `HomeSocialViewModel` without an extra count query — see
    /// `HomeSocialViewModel.syncAfterNotificationCenterClose`.
    @State private var latestUnreadNotificationCount = 0

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    header

                    if !social.incomingRequests.isEmpty {
                        FriendRequestsBanner(
                            count: social.incomingRequests.count,
                            action: { showingRequests = true }
                        )
                    }

                    if let dailyDriverCar = viewModel.dailyDriverCar {
                        CurrentCarStrip(car: dailyDriverCar)
                    }
                    HomeGameBannerView(
                        game: viewModel.activeGame,
                        leaderboard: viewModel.activeGameLeaderboard
                    )

                    SuggestedFriendsCarouselView(
                        suggestions:     social.suggestedFriendSuggestions,
                        pendingIDs:      social.pendingIDs,
                        onAdd:           { suggestion in Task { await social.sendFriendRequest(toSuggestionID: suggestion.id) } },
                        onInviteOthers:  { showInviteShareSheet = true },
                        onTapAvatar:     { previewedUserID = $0 }
                    )

                    Text("Friend activity")
                        .font(.headline)
                        .foregroundStyle(AppColor.textMain)
                        .padding(.top, 4)

                    feed
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .refreshable {
                await viewModel.refresh()
                await social.load()
            }
        }
        .task {
            async let homeTask: () = viewModel.start()
            async let socialTask: () = social.start()
            _ = await (homeTask, socialTask)
        }
        .onChange(of: social.unreadNotificationCount) { _, newValue in
            router.unreadNotificationCount = newValue
        }
        // Set by PushNotificationAppDelegate.didReceive(response:) when a
        // tapped push has no more specific destination (see AppRouter.showNotificationCenter).
        // Consume-and-clear, mirroring GamesView's handling of pendingGameID.
        .onChange(of: router.pendingNotificationTap) { _, isPending in
            guard isPending else { return }
            showingRequests = true
            router.pendingNotificationTap = false
        }
        .onAppear {
            if router.pendingNotificationTap {
                showingRequests = true
                router.pendingNotificationTap = false
            }
        }
        .onDisappear {
            Task { await viewModel.stop() }
            Task { await social.stop() }
        }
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
        .sheet(isPresented: $showingRequests) {
            NotificationCenterView(onUnreadCountChange: { latestUnreadNotificationCount = $0 })
                .onDisappear {
                    Task { await social.syncAfterNotificationCenterClose(unreadCount: latestUnreadNotificationCount) }
                }
        }
        .sheet(isPresented: $showInviteShareSheet) {
            if let referrerID = auth.currentUserID {
                ShareSheet(activityItems: [social.inviteMessage(referrerID: referrerID)])
                    .presentationDetents([.medium, .large])
            }
        }
        .sheet(isPresented: $showSettings, onDismiss: {
            Task { await viewModel.refresh() }
        }) {
            SettingsView()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 16) {
            Text("Apex")
                .font(.title2.weight(.bold))
                .foregroundStyle(AppColor.textMain)

            Spacer()

            Button {
                showingRequests = true
            } label: {
                Image(systemName: "bell")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(AppColor.textMuted)
                    .overlay(alignment: .topTrailing) {
                        if social.unreadNotificationCount > 0 {
                            Text(social.unreadNotificationCount > 9 ? "9+" : "\(social.unreadNotificationCount)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(.white)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .frame(minWidth: 16, minHeight: 16)
                                .background(AppColor.brakeOrange)
                                .clipShape(Capsule())
                                .offset(x: 8, y: -8)
                        }
                    }
            }

            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(AppColor.textMuted)
            }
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
            LazyVStack(spacing: 16) {
                ForEach(viewModel.friendActivities) { item in
                    if case .spot(let spot) = item {
                        let summary = viewModel.likeSummaries[spot.spotID]
                        ActivityFeedRow(
                            item: item,
                            likeCount: summary?.count ?? 0,
                            isLiked: summary?.likedByMe ?? false,
                            commentCount: viewModel.commentCounts[spot.id] ?? 0,
                            onToggleLike: { Task { await viewModel.toggleLike(spotID: spot.spotID) } },
                            onCommentCountChange: { viewModel.setCommentCount(activityID: spot.id, count: $0) },
                            onTapPerson: { previewedUserID = $0 }
                        )
                    } else {
                        ActivityFeedRow(item: item, onTapPerson: { previewedUserID = $0 })
                    }
                }
            }
        }
    }
}

// MARK: - Friend Requests banner

private struct FriendRequestsBanner: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "person.crop.circle.badge.exclamationmark")
                    .font(.system(.headline))
                    .foregroundColor(AppColor.brakeOrange)

                Text("Friend Requests")
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundColor(AppColor.textMain)

                Spacer()

                Text("\(count)")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundColor(AppColor.brakeOrange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(AppColor.brakeOrange.opacity(0.15))
                    .clipShape(Capsule())

                Image(systemName: "chevron.right")
                    .font(.system(.caption, weight: .medium))
                    .foregroundColor(AppColor.textFaint)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(AppColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    HomeView()
        .environmentObject(AppRouter())
        .preferredColorScheme(.dark)
}
