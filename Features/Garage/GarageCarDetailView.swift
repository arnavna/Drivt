import SwiftUI
import NukeUI
import Nuke

/// Detail sheet for an owned or dream car (editable) — as opposed to
/// `CarDetailView`, which is the read-only spotted-car version.
struct GarageCarDetailView: View {
    let car: GarageCar
    /// Positional, not a flag — true iff this car is at index 0 of the
    /// owned-cars list (see `CarCarouselSection.heroCar`). Read-only here:
    /// there's no way to "set" daily driver status from this sheet anymore,
    /// only to reorder cars (elsewhere) so a different one lands at index 0.
    let isDailyDriver: Bool
    /// Matched `car_definitions.silhouette_type` for this car — `nil`
    /// renders a neutral placeholder icon when there's no uploaded photo
    /// either (see `photoBlock` / `CarSilhouetteView`).
    let silhouetteType: String?
    let onEdit: () -> Void
    let onDelete: () -> Void
    /// `false` when viewing someone else's car — hides Edit/Delete, "Add
    /// modification", and each modification row's remove button, leaving a
    /// read-only detail sheet.
    var isEditable: Bool = true

    @Environment(\.dismiss) private var dismiss
    @StateObject private var detailVM: CarDetailViewModel
    @State private var showDeleteConfirmation = false
    @State private var showAddModification = false

    init(
        car: GarageCar,
        isDailyDriver: Bool,
        silhouetteType: String? = nil,
        isEditable: Bool = true,
        onEdit: @escaping () -> Void,
        onDelete: @escaping () -> Void
    ) {
        self.car = car
        self.isDailyDriver = isDailyDriver
        self.silhouetteType = silhouetteType
        self.isEditable = isEditable
        self.onEdit = onEdit
        self.onDelete = onDelete
        _detailVM = StateObject(wrappedValue: CarDetailViewModel(car: car))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                GAC.bg.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header

                        sectionBlock(title: "Photo") {
                            photoBlock
                        }

                        sectionBlock(title: car.carType == .owned ? "Modifications" : "Planned Mods") {
                            modificationsSection
                        }

                        if let notes = car.notes, !notes.isEmpty {
                            sectionBlock(title: "Notes") {
                                Text(notes)
                                    .font(.subheadline)
                                    .foregroundColor(GAC.textMuted)
                            }
                        }

                        sectionBlock(title: "Details") {
                            VStack(spacing: 0) {
                                infoRow("Make", car.make)
                                Divider().background(GAC.border)
                                infoRow("Model", car.model)
                                if let year = car.year {
                                    Divider().background(GAC.border)
                                    infoRow("Year", "\(year)")
                                }
                                if let color = car.color {
                                    Divider().background(GAC.border)
                                    infoRow("Color", color)
                                }
                            }
                            .background(GAC.raised)
                            .cornerRadius(10)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))
                        }

                        sectionBlock(title: "") {
                            CarInfoFactsView(make: car.make, model: car.model)
                        }

                        if isEditable {
                            actions
                        }

                        Spacer(minLength: 40)
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { await detailVM.load() }
        .sheet(isPresented: $showAddModification) {
            AddModificationView { type, notes in
                Task { await detailVM.add(type: type, notes: notes) }
            }
        }
        .confirmationDialog(
            "Delete \(car.displayTitle)?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete", role: .destructive) {
                onDelete()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This can't be undone.")
        }
        .alert(
            "Modification error",
            isPresented: Binding(
                get:  { detailVM.errorMessage != nil },
                set:  { if !$0 { detailVM.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(detailVM.errorMessage ?? "")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(car.displayTitle)
                    .font(.title2.bold())
                    .foregroundColor(GAC.textMain)
                if isDailyDriver {
                    Text("Daily driver")
                        .font(.caption2.weight(.semibold))
                        .foregroundColor(GAC.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(GAC.orange.opacity(0.12))
                        .cornerRadius(4)
                }
            }
            if let nickname = car.nickname {
                Text(nickname)
                    .font(.subheadline)
                    .foregroundColor(GAC.textMuted)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 20)
    }

    private var photoBlock: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(GAC.surface)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))

            if let urlString = car.imageURL,
               let url = URL(string: urlString)?.supabaseThumbnail(width: 400, height: 190) {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                    } else {
                        ProgressView().tint(GAC.textFaint)
                    }
                }
                .processors([ImageProcessors.Resize(size: CGSize(width: 400, height: 190))])
                .animation(.easeInOut(duration: 0.25))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                CarSilhouetteView(silhouetteType: silhouetteType)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(20)
            }
        }
        .frame(height: 190)
        .clipped()
    }

    // MARK: - Modifications section

    @ViewBuilder
    private var modificationsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            if detailVM.isLoading && detailVM.modifications.isEmpty {
                HStack {
                    ProgressView().tint(GAC.textFaint)
                        .padding(.vertical, 12)
                    Spacer()
                }
            } else if detailVM.modifications.isEmpty {
                Text("No modifications yet")
                    .font(.subheadline)
                    .foregroundColor(GAC.textFaint)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(detailVM.modifications.enumerated()), id: \.element.id) { index, mod in
                        modRow(mod)
                        if index < detailVM.modifications.count - 1 {
                            Divider().background(GAC.border)
                        }
                    }
                }
                .background(GAC.raised)
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))
            }

            if isEditable {
                Button {
                    showAddModification = true
                } label: {
                    Label("Add modification", systemImage: "plus.circle")
                        .font(.subheadline)
                        .foregroundColor(GAC.orange)
                }
            }
        }
    }

    private func modRow(_ mod: CarModification) -> some View {
        HStack(spacing: 12) {
            Image(systemName: mod.type.symbolName)
                .font(.system(size: 14))
                .foregroundColor(GAC.orange)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 2) {
                Text(mod.type.displayName)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(GAC.textMain)
                if let notes = mod.notes, !notes.isEmpty {
                    Text(notes)
                        .font(.caption)
                        .foregroundColor(GAC.textMuted)
                }
            }

            Spacer()

            if isEditable {
                Button {
                    Task { await detailVM.remove(mod) }
                } label: {
                    Image(systemName: "minus.circle")
                        .font(.subheadline)
                        .foregroundColor(GAC.textFaint)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    // MARK: - Actions

    private var actions: some View {
        VStack(spacing: 10) {
            Button(action: onEdit) {
                Text("Edit")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(GAC.bg)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(GAC.orange)
                    .cornerRadius(10)
            }

            Button {
                showDeleteConfirmation = true
            } label: {
                Text("Delete")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.red)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(GAC.raised)
                    .cornerRadius(10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.red.opacity(0.4), lineWidth: 1))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
    }

    @ViewBuilder
    private func sectionBlock<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundColor(GAC.textFaint)
                    .textCase(.uppercase)
                    .kerning(0.4)
            }
            content()
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 20)
    }

    private func infoRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).font(.subheadline).foregroundColor(GAC.textFaint)
            Spacer()
            Text(value).font(.subheadline.weight(.medium)).foregroundColor(GAC.textMuted)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }
}

#Preview {
    GarageCarDetailView(
        car: GarageCar(
            id: UUID(), ownerID: UUID(), carType: .owned,
            make: "Mazda", model: "MX-5", year: 2019, color: "Soul Red",
            nickname: "The Weekend Car", notes: "Track days only.",
            imageURL: nil, createdAt: .now, sortOrder: 0
        ),
        isDailyDriver: true,
        onEdit: {}, onDelete: {}
    )
}
