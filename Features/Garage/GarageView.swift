import SwiftUI
import Auth

struct GarageView: View {
    // Garage state: profile, cars, spots, and CRUD live in the view model.
    @StateObject private var viewModel = GarageViewModel()

    @State private var editorMode: GarageCarEditorView.Mode?
    @State private var detailCar: GarageCar?
    @State private var pendingDeleteCar: GarageCar?
    @State private var showFriendsSheet = false
    @State private var showEditProfileSheet = false
    @State private var showSettings = false
    @State private var selectedMainTab: GarageMainTab = .cars

    @StateObject private var statsViewModel = GarageStatsModalViewModel()

    var body: some View {
        ZStack {
            GAC.bg.ignoresSafeArea()

            VStack(spacing: 0) {

                // Header title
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

                // Profile header — photo, Spotted/Friends stats, and
                // Edit/Share actions.
                if let profile = viewModel.profile {
                    profileHeader(profile)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 16)
                }

                if let message = viewModel.actionErrorMessage {
                    Text(message)
                        .font(.caption)
                        .foregroundColor(.red)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 8)
                }

                // Cars / Dream / Spotted — tapping a pill or swiping the
                // content below both drive the same `selectedMainTab`.
                GarageTabSelector(selection: $selectedMainTab)
                    .padding(.horizontal, 16)

                TabView(selection: $selectedMainTab) {
                    carsTab.tag(GarageMainTab.cars)
                    dreamTab.tag(GarageMainTab.dream)
                    spottedTab.tag(GarageMainTab.spotted)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
            }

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
        .sheet(isPresented: $showSettings, onDismiss: {
            Task { await viewModel.load() }
        }) {
            SettingsView()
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
                onEdit: {
                    detailCar = nil
                    editorMode = .edit(car)
                },
                onDelete: {
                    Task { await viewModel.delete(car) }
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

    @ViewBuilder
    private func profileHeader(_ profile: Profile) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                AvatarView(profile: profile, size: 72)

                Spacer()

                HStack(spacing: 24) {
                    statButton(title: "Spotted", count: viewModel.spots.count) {
                        selectedMainTab = .spotted
                    }
                    statButton(title: "Friends", count: viewModel.friendsCount) {
                        Task { await statsViewModel.loadFriends() }
                        showFriendsSheet = true
                    }
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(profile.displayName ?? profile.username ?? "Driver")
                    .font(.headline.weight(.semibold))
                    .foregroundColor(GAC.textMain)

                if let username = profile.username {
                    Text("@\(username)")
                        .font(.caption)
                        .foregroundColor(GAC.textFaint)
                }

                Text("Joined \(Self.joinedFormatter.string(from: profile.createdAt))")
                    .font(.caption)
                    .foregroundColor(GAC.textFaint)
            }

            HStack(spacing: 12) {
                Button("Edit Profile") { showEditProfileSheet = true }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color(.systemGray6))
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 8))

                Button("Share Profile") {}
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color(.systemGray6))
                    .foregroundColor(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
        }
    }

    private static let joinedFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMM yyyy"
        return formatter
    }()

    private func statButton(title: String, count: Int, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text("\(count)")
                    .font(.headline.weight(.semibold))
                    .foregroundColor(GAC.textMain)
                Text(title)
                    .font(.caption)
                    .foregroundColor(GAC.textFaint)
            }
        }
        .buttonStyle(.plain)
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
                onDelete: { pendingDeleteCar = $0 }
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
                onDelete: { pendingDeleteCar = $0 }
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
                onToggleLike: { spot in Task { await viewModel.toggleLike(spot) } }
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
