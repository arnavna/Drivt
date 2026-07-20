import SwiftUI
import Auth

struct GarageView: View {
    // Garage state: profile, cars, spots, and CRUD live in the view model.
    // `userID: nil` (the tab-bar entry point) loads the signed-in user's own
    // garage; a concrete id (from a profile preview) loads that user's
    // garage in read-only form — see `GarageViewModel.isCurrentUser`.
    @StateObject private var viewModel: GarageViewModel
    @EnvironmentObject private var router: AppRouter

    @State private var editorMode: GarageCarEditorView.Mode?
    @State private var detailCar: GarageCar?
    @State private var pendingDeleteCar: GarageCar?
    @State private var showFriendsSheet = false
    @State private var showEditProfileSheet = false
    @State private var showSettings = false
    @State private var showShareProfileSheet = false
    @State private var selectedMainTab: GarageMainTab = .cars
    @StateObject private var statsViewModel = GarageStatsModalViewModel()
    /// Captured from `carsTab`'s own `ScrollViewReader` (see its `onAppear`)
    /// so the re-tap-Garage-tab handler below — which lives outside that
    /// tab's view hierarchy — can still scroll it to top on demand.
    @State private var carsScrollProxy: ScrollViewProxy?
    /// Scroll anchor for `carsScrollProxy`.
    private static let carsTopAnchorID = "garage-cars-top"

    init(userID: UUID? = nil) {
        _viewModel = StateObject(wrappedValue: GarageViewModel(targetUserID: userID))
    }

    /// Private target, viewer isn't a friend — the 3-tab view is hidden
    /// entirely in favor of a locked placeholder. Own profile is never
    /// locked regardless of `isPrivate`/`isFriends`.
    private var isLocked: Bool {
        !viewModel.isCurrentUser && viewModel.isPrivate && !viewModel.isFriends
    }

    /// True only before anything has ever loaded — the profile header,
    /// stats, and all three tabs' content (`ownedCars`/`dreamCars`/`spots`)
    /// are all fetched together in one `GarageViewModel.performLoad()` call
    /// (there's no per-tab fetch triggered by switching `selectedMainTab`),
    /// so this is the one moment nothing on screen is real yet. Drives the
    /// full-screen cover — see `initialLoadingOverlay`.
    private var showInitialLoading: Bool {
        viewModel.isLoading && viewModel.profile == nil
    }

    /// True while a *re*-load is in flight after the profile has already
    /// loaded once (pull-to-refresh, or the load-error alert's Retry) —
    /// the header/stats stay exactly as they are (still valid, just
    /// possibly stale) while this dims/covers only the tab content below
    /// the picker. Since tab switches themselves never trigger a fetch,
    /// this is the only "sub-view" loading state that actually exists.
    private var showContentReload: Bool {
        viewModel.isLoading && viewModel.profile != nil
    }

    var body: some View {
        ZStack {
            GAC.bg.ignoresSafeArea()

            VStack(spacing: 0) {

                // Header title — only the tab-bar entry point (viewing your
                // own garage) shows this; a profile preview supplies its own
                // "Close" toolbar instead (see `ProfilePreviewView`).
                if viewModel.isCurrentUser {
                    HStack {
                        Text("Garage")
                            .font(.title2.bold())
                            .foregroundColor(GAC.textMain)
                        Spacer()
                        Button {
                            showSettings = true
                        } label: {
                            Image(systemName: "gearshape")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundColor(GAC.textMuted)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 20)
                }

                // Profile header — photo, Spotted/Friends stats, and
                // Edit/Share actions.
                if let profile = viewModel.profile {
                    profileHeader(profile)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                        .padding(.top, viewModel.isCurrentUser ? 0 : 6)
                }

                if let message = viewModel.actionErrorMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundColor(.red)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                }

                if isLocked {
                    lockedPlaceholder
                } else {
                    // Cars / Dream / Spotted — tapping a pill or swiping the
                    // content below both drive the same `selectedMainTab`.
                    GarageTabSelector(selection: $selectedMainTab)
                        .padding(.horizontal, 16)

                    ZStack {
                        TabView(selection: $selectedMainTab) {
                            carsTab.tag(GarageMainTab.cars)
                            dreamTab.tag(GarageMainTab.dream)
                            spottedTab.tag(GarageMainTab.spotted)
                        }
                        .tabViewStyle(.page(indexDisplayMode: .never))

                        if showContentReload {
                            contentReloadOverlay
                                .transition(.opacity)
                        }
                    }
                    .animation(.easeInOut(duration: 0.25), value: showContentReload)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            if showInitialLoading {
                initialLoadingOverlay
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.25), value: showInitialLoading)
        .task { await viewModel.loadIfStale() }
        // Re-tapping the already-selected Garage tab icon — see
        // `RootTabView.selectionBinding` / `AppRouter.garageTabResetTrigger`.
        // Back to the primary Cars tab, scrolled to top, with a visible
        // refresh — `viewModel.load()` already drives `showContentReload` /
        // `contentReloadOverlay` (an `AppSpinner`), so no new spinner UI is
        // needed here, just triggering the same reload pull-to-refresh uses.
        .onChange(of: router.garageTabResetTrigger) { _, _ in
            selectedMainTab = .cars
            withAnimation { carsScrollProxy?.scrollTo(Self.carsTopAnchorID, anchor: .top) }
            // A load already in flight (initial fetch, pull-to-refresh, or a
            // previous re-tap) means a second `load()` here would just be
            // redundant API load — ignore the refresh half of this re-tap,
            // but still reset the tab/scroll position.
            guard !viewModel.isLoading else { return }
            Task { await viewModel.load() }
        }
        .sheet(item: $editorMode) { mode in
            GarageCarEditorView(mode: mode) { savedCar in
                viewModel.upsertCar(savedCar)
            }
        }
        .sheet(isPresented: $showFriendsSheet) {
            if viewModel.isCurrentUser {
                NavigationStack {
                    FriendsListView(
                        friends: statsViewModel.friends,
                        isLoading: statsViewModel.isLoadingFriends,
                        onRemove: { entry in
                            Task {
                                if await statsViewModel.removeFriend(entry) {
                                    viewModel.decrementFriendsCount()
                                }
                            }
                        },
                        onRefresh: { await statsViewModel.loadFriends() }
                    )
                    .navigationTitle("Friends")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { showFriendsSheet = false }
                        }
                    }
                }
            } else if let profile = viewModel.profile {
                // Read-only — no remove affordance, matches a friend's-eyes
                // view of someone else's friends list.
                NavigationStack {
                    UserFriendsListView(
                        userID: profile.id,
                        displayName: profile.displayName ?? profile.username ?? "Driver"
                    )
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { showFriendsSheet = false }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showEditProfileSheet) {
            if let profile = viewModel.profile {
                NavigationStack {
                    EditProfileView(profile: profile) { _ in
                        showEditProfileSheet = false
                    }
                }
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showShareProfileSheet) {
            if let profile = viewModel.profile {
                ShareSheet(activityItems: [
                    "Check out my garage on Drivt!\n\n\(ReferralService.profileLinkHTTPS(userID: profile.id).absoluteString)"
                ])
                .presentationDetents([.medium, .large])
            }
        }
        .sheet(item: $detailCar, onDismiss: {
            Task { await viewModel.loadModifications() }
        }) { car in
            GarageCarDetailView(
                car: car,
                // Positional, not a flag — this car is the daily driver
                // iff it's sitting at index 0 of the owned-cars list.
                isDailyDriver: car.carType == .owned && viewModel.ownedCars.first?.id == car.id,
                silhouetteType: viewModel.silhouetteType(for: car),
                isEditable: viewModel.isCurrentUser,
                onDelete: {
                    Task { await viewModel.delete(car) }
                },
                onCarUpdated: { updatedCar in
                    viewModel.upsertCar(updatedCar)
                }
            )
        }
        .confirmationDialog(
            pendingDeleteCar.map { "Delete \($0.displayTitle)?" } ?? "",
            isPresented: Binding(
                get: { pendingDeleteCar != nil },
                set: { if !$0 { pendingDeleteCar = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                if let car = pendingDeleteCar {
                    Task { await viewModel.delete(car) }
                }
                pendingDeleteCar = nil
            }
            Button("Cancel", role: .cancel) { pendingDeleteCar = nil }
        } message: {
            Text("This can't be undone.")
        }
        .alert(
            "Couldn't load your garage",
            isPresented: Binding(
                get: { viewModel.loadErrorMessage != nil },
                set: { if !$0 { viewModel.loadErrorMessage = nil } }
            )
        ) {
            Button("Retry") { Task { await viewModel.load() } }
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.loadErrorMessage ?? "")
        }
    }

    // MARK: - Tab content
    //
    // Each tab owns its own ScrollView (and .refreshable) so paging between
    // them via TabView doesn't require the whole screen to share one scroll
    // position, and pull-to-refresh works regardless of which tab is active.

    /// Spotted/Friends tap targets only navigate for your own profile or a
    /// friend's — everyone else's are inert, per the interaction rules for
    /// viewing someone else's profile.
    private var statsInteractive: Bool {
        viewModel.isCurrentUser || viewModel.isFriends
    }

    @ViewBuilder
    private func profileHeader(_ profile: Profile) -> some View {
        HStack(alignment: .center, spacing: 16) {
            // Left column — avatar, handle, join date stacked underneath it.
            VStack(alignment: .center, spacing: 4) {
                if viewModel.isCurrentUser {
                    Button {
                        showEditProfileSheet = true
                    } label: {
                        AvatarView(profile: profile, size: 72)
                    }
                    .buttonStyle(.plain)
                } else {
                    AvatarView(profile: profile, size: 72)
                }

                if let username = profile.username {
                    Text("@\(username)")
                        .font(.caption)
                        .foregroundColor(GAC.textFaint)
                }

                Text("Joined \(Self.joinedFormatter.string(from: profile.createdAt))")
                    .font(.caption)
                    .foregroundColor(GAC.textFaint)
            }

            // Right column — name, stats, then actions, filling the rest
            // of the row's width.
            VStack(alignment: .center, spacing: 12) {
                Text(profile.displayName ?? profile.username ?? "Driver")
                    .font(.title2.weight(.bold))
                    .foregroundColor(GAC.textMain)

                HStack(spacing: 0) {
                    statButton(title: "Spotted", count: viewModel.spotsCount, enabled: statsInteractive) {
                        selectedMainTab = .spotted
                    }
                    .frame(maxWidth: .infinity)
                    statButton(title: "Friends", count: viewModel.friendsCount, enabled: statsInteractive) {
                        if viewModel.isCurrentUser {
                            Task { await statsViewModel.loadFriends() }
                        }
                        showFriendsSheet = true
                    }
                    .frame(maxWidth: .infinity)
                }
                .frame(maxWidth: .infinity)

                HStack(spacing: 12) {
                    leftActionButton
                    Button("Share Profile") { showShareProfileSheet = true }
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(Color(.systemGray6))
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private static let joinedFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM yyyy"
        return formatter
    }()

    @ViewBuilder
    private func statButton(title: String, count: Int, enabled: Bool, action: @escaping () -> Void) -> some View {
        if enabled {
            Button(action: action) { statButtonContent(title: title, count: count) }
                .buttonStyle(.plain)
        } else {
            statButtonContent(title: title, count: count)
        }
    }

    private func statButtonContent(title: String, count: Int) -> some View {
        VStack(alignment: .center, spacing: 2) {
            Text("\(count)")
                .font(.title3.weight(.bold))
                .foregroundColor(GAC.textMain)
            Text(title)
                .font(.caption)
                .foregroundColor(GAC.textFaint)
        }
    }

    @ViewBuilder
    private var leftActionButton: some View {
        if viewModel.isCurrentUser {
            Button("Edit Profile") { showEditProfileSheet = true }
                .font(.caption.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 5)
                .background(Color(.systemGray6))
                .foregroundColor(.white)
                .clipShape(RoundedRectangle(cornerRadius: 8))
        } else if viewModel.isFriends {
            Button {
                Task { await viewModel.removeFriend() }
            } label: {
                Text("Remove Friend")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .foregroundColor(.red)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.red.opacity(0.6), lineWidth: 1))
            }
        } else {
            Button {
                Task { await viewModel.sendFriendRequest() }
            } label: {
                Text(viewModel.hasPendingFriendRequest ? "Pending" : "Add Friend")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 5)
                    .background(viewModel.hasPendingFriendRequest ? Color(.systemGray6) : GAC.blue)
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .disabled(viewModel.hasPendingFriendRequest)
        }
    }

    /// Covers the entire screen (including the "Garage" title row, which
    /// otherwise renders regardless of `profile`) while the very first
    /// load is in flight — prevents a blank header or "0" stats from
    /// flashing before real data lands. See `showInitialLoading`.
    private var initialLoadingOverlay: some View {
        ZStack {
            GAC.bg.ignoresSafeArea()
            AppSpinner(size: 52)
        }
    }

    /// Covers only the tab content area (below the header/picker, which
    /// both stay put and fully visible) during a reload that happens
    /// after the profile already loaded once — pull-to-refresh or the
    /// load-error alert's Retry. See `showContentReload`.
    private var contentReloadOverlay: some View {
        ZStack {
            GAC.bg.opacity(0.9).ignoresSafeArea()
            AppSpinner(size: 44)
        }
    }

    /// Shown in place of the 3-tab view when the target profile is private
    /// and the viewer isn't a friend — see `isLocked`.
    private var lockedPlaceholder: some View {
        VStack(spacing: 10) {
            Image(systemName: "lock.fill")
                .font(.system(size: 32))
                .foregroundColor(GAC.textFaint)
            Text("profile is private add to see their profile")
                .font(.subheadline)
                .foregroundColor(GAC.textFaint)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    private var carsTab: some View {
        ScrollViewReader { proxy in
            ScrollView {
                CarCarouselSection(
                    cars: viewModel.ownedCars,
                    modifications: viewModel.modifications,
                    silhouetteType: viewModel.silhouetteType(for:),
                    onAdd: { editorMode = .add(category: .owned) },
                    onTap: { detailCar = $0 },
                    onEdit: { editorMode = .edit($0) },
                    onDelete: { pendingDeleteCar = $0 },
                    onCommitReorder: { reordered in
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                            viewModel.applyReorder(reordered)
                        }
                        Task { await viewModel.saveReorder() }
                    },
                    allowAdd: viewModel.isCurrentUser,
                    allowEdit: viewModel.isCurrentUser,
                    isCurrentUser: viewModel.isCurrentUser
                )
                .id(Self.carsTopAnchorID)
                .padding(.top, 16)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            .refreshable { await viewModel.load() }
            .onAppear { carsScrollProxy = proxy }
        }
    }

    private var dreamTab: some View {
        ScrollView {
            DreamCarSection(
                dreamCars: viewModel.dreamCars,
                modifications: viewModel.modifications,
                silhouetteType: viewModel.silhouetteType(for:),
                onAdd: { editorMode = .add(category: .dream) },
                onTap: { detailCar = $0 },
                onEdit: { editorMode = .edit($0) },
                onDelete: { pendingDeleteCar = $0 },
                onCommitReorder: { reordered in
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.82)) {
                        viewModel.applyDreamReorder(reordered)
                    }
                    Task { await viewModel.saveDreamReorder() }
                },
                allowAdd: viewModel.isCurrentUser,
                allowEdit: viewModel.isCurrentUser,
                isCurrentUser: viewModel.isCurrentUser
            )
            .padding(.top, 16)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .refreshable { await viewModel.load() }
    }

    private var spottedTab: some View {
        ScrollView {
            SpottedCarsSection(
                spots: viewModel.spots,
                likeSummaries: viewModel.likeSummaries,
                commentCounts: viewModel.commentCounts,
                onToggleLike: { spot in Task { await viewModel.toggleLike(spot) } },
                onCommentCountChange: { activityID, count in viewModel.setCommentCount(activityID: activityID, count: count) },
                spotActivity: { spot in viewModel.spotActivity(for: spot) },
                isCurrentUser: viewModel.isCurrentUser,
                hasMorePages: viewModel.hasMorePages,
                isLoadingMore: viewModel.isLoadingMore,
                onLoadMore: { Task { await viewModel.loadMoreSpots() } }
            )
            .padding(.top, 16)
            .padding(.bottom, 40)
        }
        // Lazy entry point — the Spotted grid is no longer fetched as part
        // of the launch-time `loadIfStale()` load, only once this tab is
        // actually opened. See `GarageViewModel.loadSpottedCarsIfNeeded()`.
        .onAppear { Task { await viewModel.loadSpottedCarsIfNeeded() } }
        .refreshable { await viewModel.refreshSpottedCars() }
    }
}

#Preview {
    GarageView()
        .environmentObject(AuthService())
}
