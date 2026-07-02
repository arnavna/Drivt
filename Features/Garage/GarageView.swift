import SwiftUI

struct GarageView: View {
    @StateObject private var viewModel = GarageViewModel()

    @State private var editorMode: GarageCarEditorView.Mode?
    @State private var detailCar: GarageCar?
    @State private var pendingDeleteCar: GarageCar?

    var body: some View {
        ZStack {
            GAC.bg.ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {

                    // Header title
                    HStack {
                        Text("Garage")
                            .font(.title2.bold())
                            .foregroundColor(GAC.textMain)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)

                    // Profile
                    if let profile = viewModel.profile {
                        GarageProfileHeader(profile: profile)
                            .padding(.horizontal, 16)
                    }

                    // Stats
                    GarageStatsRow(
                        spotted: viewModel.spots.count,
                        cars: viewModel.ownedCars.count,
                        friends: viewModel.friendsCount
                    )
                    .padding(.horizontal, 16)

                    // Your cars
                    CarCarouselSection(
                        cars: viewModel.ownedCars,
                        dailyDriverID: viewModel.dailyDriverID,
                        onAdd: { editorMode = .add(category: .owned) },
                        onTap: { detailCar = $0 },
                        onEdit: { editorMode = .edit($0) },
                        onDelete: { pendingDeleteCar = $0 },
                        onToggleDailyDriver: { car in Task { await viewModel.toggleDailyDriver(car) } }
                    )

                    // Dream cars
                    DreamCarSection(
                        dreamCars: viewModel.dreamCars,
                        onAdd: { editorMode = .add(category: .dream) },
                        onTap: { detailCar = $0 },
                        onEdit: { editorMode = .edit($0) },
                        onDelete: { pendingDeleteCar = $0 }
                    )

                    // Spotted cars catalog
                    SpottedCarsSection(spots: viewModel.spots)

                    if let message = viewModel.actionErrorMessage {
                        Text(message)
                            .font(.caption)
                            .foregroundColor(.red)
                            .padding(.horizontal, 16)
                    }

                    Spacer(minLength: 40)
                }
                .padding(.vertical, 8)
            }

            if viewModel.isLoading && viewModel.profile == nil {
                ProgressView().tint(GAC.textMuted)
            }
        }
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
        .sheet(item: $editorMode) { mode in
            GarageCarEditorView(mode: mode) { savedCar in
                viewModel.upsertCar(savedCar)
            }
        }
        .sheet(item: $detailCar) { car in
            GarageCarDetailView(
                car: car,
                isDailyDriver: viewModel.dailyDriverID == car.id,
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
}

#Preview {
    GarageView()
}
