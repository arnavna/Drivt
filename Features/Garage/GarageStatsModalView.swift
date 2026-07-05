import SwiftUI

/// Which tab the stats modal opens to — matches the stat tapped in
/// `GarageStatsRow`.
enum GarageStatsTab: String, CaseIterable, Identifiable {
    case spotted = "Spotted"
    case owned = "Owned"
    case friends = "Friends"
    var id: String { rawValue }
}

/// Single shared modal behind all three Garage stats (spotted / owned /
/// friends), Instagram-style: square photo grids for cars, a friends list
/// for friends. Observes the existing `GarageViewModel` directly (rather
/// than taking snapshot data) so edits/deletes made here — e.g. via the
/// Owned tab's detail sheet — stay live-in-sync with the main carousel.
struct GarageStatsModalView: View {
    @ObservedObject var garageViewModel: GarageViewModel
    @StateObject private var viewModel = GarageStatsModalViewModel()

    @State private var selectedTab: GarageStatsTab
    @State private var detailSpot: Spot?
    @State private var detailCar: GarageCar?
    @State private var editorMode: GarageCarEditorView.Mode?

    @Environment(\.dismiss) private var dismiss

    init(garageViewModel: GarageViewModel, initialTab: GarageStatsTab) {
        self.garageViewModel = garageViewModel
        _selectedTab = State(initialValue: initialTab)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                GAC.bg.ignoresSafeArea()

                VStack(spacing: 0) {
                    tabPicker
                    Divider().background(GAC.border)
                    content
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .navigationTitle("Stats")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { await viewModel.loadFriends() }
        .sheet(item: $detailSpot) { spot in
            CarDetailView(spot: spot)
        }
        .sheet(item: $detailCar) { car in
            GarageCarDetailView(
                car: car,
                isDailyDriver: garageViewModel.dailyDriverID == car.id,
                onEdit: {
                    detailCar = nil
                    editorMode = .edit(car)
                },
                onDelete: {
                    Task { await garageViewModel.delete(car) }
                },
                onToggleDailyDriver: car.carType == .owned
                    ? { Task { await garageViewModel.toggleDailyDriver(car) } }
                    : nil
            )
        }
        .alert(
            "Something went wrong",
            isPresented: Binding(
                get: { viewModel.friendsErrorMessage != nil },
                set: { if !$0 { viewModel.friendsErrorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(viewModel.friendsErrorMessage ?? "")
        }
        .sheet(item: $editorMode) { mode in
            GarageCarEditorView(mode: mode) { savedCar in
                garageViewModel.upsertCar(savedCar)
            }
        }
    }

    private var tabPicker: some View {
        Picker("Tab", selection: $selectedTab) {
            ForEach(GarageStatsTab.allCases) { tab in
                Text(tab.rawValue).tag(tab)
            }
        }
        .pickerStyle(.segmented)
        .padding(16)
    }

    @ViewBuilder
    private var content: some View {
        switch selectedTab {
        case .spotted:
            CarGridView(
                items: garageViewModel.spots,
                imageURL: { $0.imageURL },
                silhouetteType: { .infer(make: $0.make, model: $0.model) },
                onTap: { detailSpot = $0 },
                emptyIcon: "camera.viewfinder",
                emptyTitle: "No spots yet",
                emptySubtitle: "Cars you spot will show up here"
            )
        case .owned:
            CarGridView(
                items: garageViewModel.ownedCars,
                imageURL: { $0.imageURL },
                silhouetteType: { .infer(make: $0.make, model: $0.model) },
                onTap: { detailCar = $0 },
                emptyIcon: "car.side",
                emptyTitle: "No cars yet",
                emptySubtitle: "Cars you own will show up here"
            )
        case .friends:
            FriendsListView(
                friends: viewModel.friends,
                isLoading: viewModel.isLoadingFriends,
                onRemove: { entry in
                    Task {
                        if await viewModel.removeFriend(entry) {
                            garageViewModel.decrementFriendsCount()
                        }
                    }
                },
                onRefresh: { await viewModel.loadFriends() }
            )
        }
    }
}

#Preview {
    GarageStatsModalView(garageViewModel: GarageViewModel(), initialTab: .spotted)
}
