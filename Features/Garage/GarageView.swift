import SwiftUI
import Auth

struct GarageView: View {
    // Auth session (injected by RootView via .environmentObject) provides
    // an email fallback for the profile header. Settings (gear icon,
    // below) owns the actual logout affordance.
    @EnvironmentObject private var auth: AuthService

    // Garage state: profile, cars, spots, and CRUD live in the view model.
    @StateObject private var viewModel = GarageViewModel()

    @State private var editorMode: GarageCarEditorView.Mode?
    @State private var detailCar: GarageCar?
    @State private var pendingDeleteCar: GarageCar?
    @State private var statsModalTab: GarageStatsTab?
    @State private var showSettings = false
    @State private var selectedMainTab: GarageMainTab = .cars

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

                // Profile — sourced from the signed-in Supabase profile,
                // with the auth email as a display fallback.
                GarageProfileHeader(
                    profile: viewModel.profile,
                    email: auth.session?.user.email
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 16)

                // Stats
                GarageStatsRow(
                    spotted: viewModel.spots.count,
                    cars: viewModel.ownedCars.count,
                    friends: viewModel.friendsCount,
                    onTapStat: { statsModalTab = $0 }
                )
                .padding(.horizontal, 16)
                .padding(.bottom, 16)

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
        .sheet(item: $statsModalTab) { tab in
            GarageStatsModalView(garageViewModel: viewModel, initialTab: tab)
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
                isDailyDriver: viewModel.dailyDriverID == car.id,
                silhouetteType: viewModel.silhouetteType(for: car),
                onEdit: {
                    detailCar = nil
                    editorMode = .edit(car)
                },
                onDelete: {
                    Task { await viewModel.delete(car) }
                },
                onToggleDailyDriver: car.carType == .owned
                    ? { Task { await viewModel.toggleDailyDriver(car) } }
                    : nil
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

    private var carsTab: some View {
        ScrollView {
            CarCarouselSection(
                cars: viewModel.ownedCars,
                dailyDriverID: viewModel.dailyDriverID,
                modifications: viewModel.modifications,
                silhouetteType: viewModel.silhouetteType(for:),
                onAdd: { editorMode = .add(category: .owned) },
                onTap: { detailCar = $0 },
                onEdit: { editorMode = .edit($0) },
                onDelete: { pendingDeleteCar = $0 },
                onToggleDailyDriver: { car in Task { await viewModel.toggleDailyDriver(car) } }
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
