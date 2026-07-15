import SwiftUI
import Auth

struct GarageView: View {
    // Garage state: profile, cars, spots, and CRUD live in the view model.
    // `userID: nil` (the tab-bar entry point) loads the signed-in user's own
    // garage; a concrete id (from a profile preview) loads that user's
    // garage in read-only form — see `GarageViewModel.isCurrentUser`.
    @StateObject private var viewModel: GarageViewModel

    @State private var editorMode: GarageCarEditorView.Mode?
    @State private var detailCar: GarageCar?
    @State private var pendingDeleteCar: GarageCar?
    @State private var showFriendsSheet = false
    @State private var showEditProfileSheet = false
    @State private var showSettings = false
    @State private var showShareProfileSheet = false
    @State private var selectedMainTab: GarageMainTab = .cars
    /// Tabs whose content has been rendered at least once. `.page`-style
    /// `TabView` builds every child's body immediately (it isn't lazy like
    /// `List`/`LazyVGrid`), so without this guard opening Garage would kick
    /// off every `LazyImage` fetch in the Dream and Spotted tabs — full
    /// photo grids the user may never swipe to — the instant the Cars tab
    /// appears. Once a tab is visited it stays rendered (no re-fetch flicker
    /// on switching back). `.dream` is pre-seeded (not lazily added on
    /// first visit like `.spotted`) because swapping its page from
    /// `Color.clear` to real content *during* the first swipe/tap
    /// transition into it raced with `TabView(.page)`'s paging animation
    /// and overshot straight through to Spotted.
    @State private var visitedTabs: Set<GarageMainTab> = [.cars, .dream]

    @StateObject private var statsViewModel = GarageStatsModalViewModel()

    init(userID: UUID? = nil) {
        _viewModel = StateObject(wrappedValue: GarageViewModel(targetUserID: userID))
    }

    /// Private target, viewer isn't a friend — the 3-tab view is hidden
    /// entirely in favor of a locked placeholder. Own profile is never
    /// locked regardless of `isPrivate`/`isFriends`.
    private var isLocked: Bool {
        !viewModel.isCurrentUser && viewModel.isPrivate && !viewModel.isFriends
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

                    TabView(selection: $selectedMainTab) {
                        carsTab.tag(GarageMainTab.cars)
                        lazyTab(.dream) { dreamTab }.tag(GarageMainTab.dream)
                        lazyTab(.spotted) { spottedTab }.tag(GarageMainTab.spotted)
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    .onChange(of: selectedMainTab) { _, newValue in
                        visitedTabs.insert(newValue)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            if viewModel.isLoading && viewModel.profile == nil {
                ProgressView().tint(GAC.textMuted)
            }
        }
        .task { await viewModel.load() }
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
                    "Check out my garage on Apex.\n\n\(ReferralService.profileLinkHTTPS(userID: profile.id).absoluteString)"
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
                AvatarView(profile: profile, size: 72)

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

                // Edit/Share are only meaningful for your own profile; someone
                // else's profile gets a single Add Friend action in that same
                // space instead (hidden once already friends — there's
                // nothing to add). Both size to this column's width, not the
                // full screen.
                if viewModel.isCurrentUser {
                    HStack(spacing: 12) {
                        Button("Edit Profile") { showEditProfileSheet = true }
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(Color(.systemGray6))
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 8))

                        Button("Share Profile") { showShareProfileSheet = true }
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 5)
                            .background(Color(.systemGray6))
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                } else if !viewModel.isFriends {
                    Button {
                        Task { await viewModel.sendFriendRequest() }
                    } label: {
                        Text(viewModel.hasPendingFriendRequest ? "Pending" : "Add Friend")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(viewModel.hasPendingFriendRequest ? Color(.systemGray6) : GAC.blue)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .disabled(viewModel.hasPendingFriendRequest)
                }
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

    /// Defers building `content` until `tab` has actually been selected —
    /// see `visitedTabs`.
    @ViewBuilder
    private func lazyTab<Content: View>(_ tab: GarageMainTab, @ViewBuilder content: () -> Content) -> some View {
        if visitedTabs.contains(tab) {
            content()
        } else {
            Color.clear
        }
    }

    private var carsTab: some View {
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
            .padding(.top, 16)
            .padding(.bottom, 40)
        }
        .refreshable { await viewModel.load() }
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
                isCurrentUser: viewModel.isCurrentUser
            )
            .padding(.top, 16)
            .padding(.bottom, 40)
        }
        .refreshable { await viewModel.load() }
    }
}

#Preview {
    GarageView()
        .environmentObject(AuthService())
}
