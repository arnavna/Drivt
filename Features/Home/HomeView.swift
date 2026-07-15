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
    @State private var isSearching = false
    @FocusState private var isSearchFieldFocused: Bool
    /// Shared row height for the search drawer's loading/empty/result states
    /// so the card doesn't visibly resize as the user starts typing.
    private let searchRowHeight: CGFloat = 64
    /// Kept in sync via `NotificationCenterView`'s `onUnreadCountChange` while
    /// the sheet is open, so its dismissal can hand the exact final count
    /// back to `HomeSocialViewModel` without an extra count query — see
    /// `HomeSocialViewModel.syncAfterNotificationCenterClose`.
    @State private var latestUnreadNotificationCount = 0

    var body: some View {
        ZStack {
            // Layer 1: main feed
            AppColor.background.ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 16) {
                    titleBar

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
            .blur(radius: isSearching ? 2 : 0)
            .allowsHitTesting(!isSearching)

            // Layer 2: transparent scrim — tap to dismiss search
            if isSearching {
                Color.black.opacity(0.001)
                    .ignoresSafeArea()
                    .onTapGesture { dismissSearch() }
            }

            // Layer 3: floating search drawer only — the title/icon row now
            // scrolls with the feed (Layer 1), so nothing floats here while
            // search is inactive.
            if isSearching {
                VStack(spacing: 0) {
                    searchDrawer
                    Spacer(minLength: 0)
                }
            }

            // Layer 4: splash overlay — covers everything below instantly on
            // first appearance (`.identity` insertion, no fade-in), then
            // fades out smoothly once `HomeViewModel.isLoadingData` flips to
            // false (see `performLoadHomeFeed`'s `withAnimation`).
            if viewModel.isLoadingData {
                ZStack {
                    Color.black.ignoresSafeArea()
                    Image("drivt-logo-transparent")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 160)
                }
                .transition(.asymmetric(insertion: .identity, removal: .opacity))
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

    // MARK: - Title bar (scrolls with the feed — not sticky)

    private var titleBar: some View {
        HStack(spacing: 16) {
            // Logo placeholder — tinted AppColor.brakeOrange. Swap for the
            // real mark once it's in Assets.xcassets: `Image("AppLogo")`.
            // Add it there as a PDF/SVG vector (or 1x/2x/3x PNGs) with a
            // transparent background, with the asset's "Render As" set to
            // Template Image in the attributes inspector — that makes Xcode
            // ignore the artwork's baked-in pixel color and treat opaque
            // pixels as a single-color mask, so `.foregroundColor` here (or
            // at any other call site, e.g. a future loading screen) recolors
            // it on the fly. Same asset works at any size/color everywhere
            // in the app; no re-upload needed to change the tint.
            Image("drivt-logo-transparent")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: 28)
                .foregroundColor(AppColor.brakeOrange)

            Spacer()

            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    isSearching = true
                }
                isSearchFieldFocused = true
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(AppColor.textMuted)
                    .padding(8)
                    .contentShape(Rectangle())
            }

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
                    .padding(8)
                    .contentShape(Rectangle())
            }

            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(AppColor.textMuted)
                    .padding(8)
                    .contentShape(Rectangle())
            }
        }
        .padding(.top, 8)
        // Slightly more breathing room before the first feed item, on top
        // of the LazyVStack's own 16pt inter-item spacing.
        .padding(.bottom, 8)
    }

    // MARK: - Search drawer (floating overlay, shown only while isSearching)

    private var searchDrawer: some View {
        // One continuous full-bleed drawer: search field row + results,
        // sharing a single background/shape so there's no seam between
        // the bar and the results underneath it.
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(.white.opacity(0.7))
                TextField(
                    "Search by username",
                    text: $social.searchQuery,
                    prompt: Text("Search by username").foregroundColor(.white.opacity(0.7))
                )
                    .foregroundColor(AppColor.textMain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused($isSearchFieldFocused)
                    .onSubmit { Task { await social.search() } }
                    .onChange(of: social.searchQuery) { _, _ in Task { await social.search() } }

                Button("Cancel", action: dismissSearch)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundColor(AppColor.brakeOrange)
            }
            .frame(height: 28)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 12)

            searchResultsContent
        }
        .frame(maxWidth: .infinity)
        .background(AppColor.background)
        .clipShape(
            UnevenRoundedRectangle(
                topLeadingRadius: 0,
                bottomLeadingRadius: 20,
                bottomTrailingRadius: 20,
                topTrailingRadius: 0
            )
        )
        .transition(.opacity)
    }

    /// Collapses the inline search bar and resets `HomeSocialViewModel`'s
    /// query/results — called from the header's Cancel button and from the
    /// full-screen dismiss scrim (Layer 2).
    private func dismissSearch() {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
            isSearching = false
        }
        isSearchFieldFocused = false
        social.clearSearch()
    }

    // MARK: - Search results (shares the header drawer's background — no
    // background/shape of its own, so bar and results read as one piece)

    @ViewBuilder
    private var searchResultsContent: some View {
        VStack(alignment: .leading, spacing: 0) {
            if social.isSearchLoading {
                HStack(spacing: 8) {
                    ProgressView().tint(AppColor.textFaint)
                    Text("Searching…")
                        .font(.system(.subheadline))
                        .foregroundColor(AppColor.textFaint)
                }
                .frame(maxWidth: .infinity, minHeight: searchRowHeight, alignment: .leading)
                .padding(.horizontal, 16)
            } else if social.searchResults.isEmpty {
                if social.searchQuery.trimmingCharacters(in: .whitespaces).isEmpty {
                    Text("Type a username to find your friends.")
                        .font(.system(.subheadline))
                        .foregroundColor(.white.opacity(0.7))
                        .frame(maxWidth: .infinity, minHeight: searchRowHeight, alignment: .leading)
                        .padding(.horizontal, 16)
                } else {
                    Text("No users found.")
                        .font(.system(.subheadline))
                        .foregroundColor(AppColor.textFaint)
                        .frame(maxWidth: .infinity, minHeight: searchRowHeight, alignment: .leading)
                        .padding(.horizontal, 16)
                }
            } else {
                ForEach(Array(social.searchResults.enumerated()), id: \.element.id) { index, profile in
                    Button {
                        isSearchFieldFocused = false
                        previewedUserID = profile.id
                    } label: {
                        HStack(spacing: 12) {
                            AvatarView(profile: profile, size: 38, onTap: nil)

                            Text(profile.displayName ?? profile.username ?? "Unknown")
                                .font(.system(.subheadline, weight: .semibold))
                                .foregroundColor(AppColor.textMain)

                            Spacer()

                            Image(systemName: "chevron.right")
                                .font(.system(.caption, weight: .medium))
                                .foregroundColor(AppColor.textFaint)
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: searchRowHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if index < social.searchResults.count - 1 {
                        Divider().background(AppColor.border).padding(.leading, 60)
                    }
                }
            }
        }
        .padding(.bottom, 8)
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
            VStack(spacing: 10) {
                Image(systemName: "person.2.fill")
                    .font(.system(size: 80, weight: .light))
                    .foregroundColor(.secondary)
                Text("No friends yet")
                    .font(.title3.weight(.bold))
                    .foregroundColor(.white)
                Text("Add your first friend to see their activity")
                    .font(.subheadline)
                    .foregroundStyle(AppColor.textFaint)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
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

                // Bottom loader row — the ONLY paging trigger, same pattern as
                // `NotificationCenterView`'s. Its `.onAppear` fires solely
                // because it's the last lazy child of the LazyVStack (so it
                // materializes on scroll, not on load).
                if viewModel.hasMorePages && !viewModel.isLoading {
                    Button {
                        Task { await viewModel.loadMoreFriendActivities() }
                    } label: {
                        HStack {
                            Spacer()
                            if viewModel.isLoadingMore {
                                ProgressView().tint(.white)
                            } else {
                                Image(systemName: "chevron.compact.down")
                                    .font(.system(size: 20, weight: .semibold))
                                    .foregroundColor(.white)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.isLoadingMore)
                    .onAppear { Task { await viewModel.loadMoreFriendActivities() } }
                }
            }
        }
    }
}

#Preview {
    HomeView()
        .environmentObject(AppRouter())
        .preferredColorScheme(.dark)
}
