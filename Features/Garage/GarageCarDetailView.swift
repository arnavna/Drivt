import SwiftUI
import NukeUI
import Nuke

/// Car detail sheet — shown when the user taps any car card (own garage
/// or another user's profile). Layout matches the wizard's step-7 summary
/// format: photo → summary rows → mod chips → notes → encyclopedia facts.
///
/// If the viewer owns the car (`isEditable == true`), an "Edit" button in
/// the nav bar opens the 7-step wizard pre-populated with the car's data.
/// The wizard is presented as a `fullScreenCover` on top of this sheet,
/// which stacks cleanly on iOS 16+ (the app's minimum target). On save the
/// wizard dismisses and this view refreshes in place — the user never
/// loses their place in the detail sheet.
struct GarageCarDetailView: View {
    /// Mutable local copy — updated when the wizard saves so the detail
    /// view reflects the latest data without requiring a re-open.
    @State private var displayCar: GarageCar
    /// True iff this car sits at index 0 of the owned-cars list (positional,
    /// not a flag — see `CarCarouselSection.heroCar`).
    let isDailyDriver: Bool
    let silhouetteType: String?
    /// False when viewing someone else's car — hides Edit and Delete.
    var isEditable: Bool = true
    let onDelete: () -> Void
    /// Called after the wizard successfully saves an edit so the parent
    /// (`GarageView`) can upsert the updated car into its ViewModel.
    let onCarUpdated: (GarageCar) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var detailVM: CarDetailViewModel
    @State private var showDeleteConfirmation = false
    @State private var showEditor = false

    init(
        car: GarageCar,
        isDailyDriver: Bool,
        silhouetteType: String? = nil,
        isEditable: Bool = true,
        onDelete: @escaping () -> Void,
        onCarUpdated: @escaping (GarageCar) -> Void
    ) {
        _displayCar = State(initialValue: car)
        self.isDailyDriver = isDailyDriver
        self.silhouetteType = silhouetteType
        self.isEditable = isEditable
        self.onDelete = onDelete
        self.onCarUpdated = onCarUpdated
        _detailVM = StateObject(wrappedValue: CarDetailViewModel(car: car))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                GAC.bg.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        photoBlock
                            .padding(.horizontal, 24)

                        summaryTable
                            .padding(.horizontal, 24)

                        if detailVM.isLoading && detailVM.modifications.isEmpty {
                            ProgressView().tint(GAC.textFaint)
                                .padding(.horizontal, 24)
                        } else if !detailVM.modifications.isEmpty {
                            modsBlock
                                .padding(.horizontal, 24)
                        }

                        if let notes = displayCar.notes, !notes.isEmpty {
                            notesBlock(notes)
                                .padding(.horizontal, 24)
                        }

                        if isEditable {
                            deleteButton
                                .padding(.horizontal, 24)
                        }

                        Spacer(minLength: 32)
                    }
                    .padding(.top, 20)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
                if isEditable {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Edit") { showEditor = true }
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { await detailVM.load() }
        // Wizard stacks as a fullScreenCover on top of this sheet.
        // onDismiss re-fetches mods regardless of whether the user saved
        // or cancelled, keeping the chip grid in sync after any edit.
        .fullScreenCover(isPresented: $showEditor, onDismiss: {
            Task { await detailVM.load() }
        }) {
            GarageCarEditorView(mode: .edit(displayCar)) { updatedCar in
                displayCar = updatedCar
                onCarUpdated(updatedCar)
            }
        }
        .confirmationDialog(
            "Delete \(displayCar.displayTitle)?",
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
            "Couldn't load modifications",
            isPresented: Binding(
                get: { detailVM.errorMessage != nil },
                set: { if !$0 { detailVM.errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(detailVM.errorMessage ?? "")
        }
    }

    // MARK: - Photo

    private var photoBlock: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12)
                .fill(GAC.surface)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(GAC.border, lineWidth: 1))

            if !displayCar.usesSilhouette,
               let urlString = displayCar.imageURL,
               let url = URL(string: urlString)?.supabaseThumbnail(width: 400, height: 145) {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                    } else {
                        ProgressView().tint(GAC.textFaint)
                    }
                }
                .processors([ImageProcessors.Resize(size: CGSize(width: 400, height: 145))])
                .animation(.easeInOut(duration: 0.25))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                CarSilhouetteView(silhouetteType: silhouetteType)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(20)
            }
        }
        .frame(height: 145)
        .clipped()
    }

    // MARK: - Summary Table

    private var summaryTable: some View {
        VStack(spacing: 0) {
            summaryRow("Make", value: displayCar.make)
            Divider().background(GAC.border)
            summaryRow("Model", value: displayCar.model)
            if let year = displayCar.year {
                Divider().background(GAC.border)
                summaryRow("Year", value: "\(year)")
            }
            if let color = displayCar.color {
                Divider().background(GAC.border)
                colorDetailRow(color)
            }
            if isDailyDriver {
                Divider().background(GAC.border)
                summaryRow("Status", value: "Daily driver")
            }
            if let nickname = displayCar.nickname, !nickname.isEmpty {
                Divider().background(GAC.border)
                summaryRow("Nickname", value: nickname)
            }
        }
        .background(GAC.surface)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(GAC.border, lineWidth: 1))
    }

    private func summaryRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(GAC.textMuted)
                .frame(width: 80, alignment: .leading)
            Text(value)
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(GAC.textMain)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    // MARK: - Modifications

    private var modsBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(displayCar.carType == .owned ? "Modifications" : "Planned Mods")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(GAC.textMuted)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 6)], spacing: 6) {
                ForEach(detailVM.modifications.sorted { $0.type.displayName < $1.type.displayName }) { mod in
                    HStack(spacing: 4) {
                        Image(systemName: mod.type.symbolName).font(.system(size: 11))
                        Text(mod.type.displayName).font(.system(size: 12, weight: .medium)).lineLimit(1)
                    }
                    .foregroundColor(GAC.textMain)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity)
                    .background(GAC.surface)
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(GAC.border, lineWidth: 1))
                }
            }
        }
    }

    private func colorDetailRow(_ colorValue: String) -> some View {
        HStack {
            Text("Color")
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(GAC.textMuted)
                .frame(width: 80, alignment: .leading)
            CarColorValueView(colorValue: colorValue)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
    }

    // MARK: - Notes

    private func notesBlock(_ notes: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Notes")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(GAC.textMuted)
            Text(notes)
                .font(.system(size: 14))
                .foregroundColor(GAC.textMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(GAC.surface)
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))
        }
    }

    // MARK: - Delete

    private var deleteButton: some View {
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
}

// MARK: - Shared color value renderer

/// Renders a car color string with smart styling:
/// - Hex strings ("#RRGGBB") → 12pt filled circle + approximate color family
///   name, both rendered in the exact custom color.
/// - Named colors ("Red", "Midnight Blue") → name text styled in the
///   matching swatch color from CarCatalog.colorSwatchMap.
/// A drop shadow is applied whenever the color is too light to read
/// against the app's dark background.
/// Used in GarageCarDetailView and the Step 7 wizard summary.
struct CarColorValueView: View {
    let colorValue: String
    var showSwatch: Bool = true
    var fontSize: CGFloat = 14

    var body: some View {
        if colorValue.hasPrefix("#") {
            hexColorView
        } else {
            namedColorView
        }
    }

    @ViewBuilder
    private var hexColorView: some View {
        if let resolved = Color(hexString: colorValue) {
            if showSwatch {
                HStack(spacing: 6) {
                    Circle()
                        .fill(resolved)
                        .frame(width: 12, height: 12)
                        .overlay(Circle().strokeBorder(GAC.border.opacity(0.5), lineWidth: 0.5))
                    Text(Color.colorFamilyName(hex: colorValue))
                        .font(.system(size: fontSize, weight: .semibold))
                        .foregroundColor(resolved)
                        .shadow(color: resolved.needsContrastShadow ? .black.opacity(0.6) : .clear,
                                radius: 1, x: 0, y: 1)
                }
            } else {
                Text(Color.colorFamilyName(hex: colorValue))
                    .font(.system(size: fontSize, weight: .semibold))
                    .foregroundColor(resolved)
                    .shadow(color: resolved.needsContrastShadow ? .black.opacity(0.6) : .clear,
                            radius: 1, x: 0, y: 1)
            }
        } else {
            Text(colorValue)
                .font(.system(size: fontSize, weight: .semibold))
                .foregroundColor(GAC.textMain)
        }
    }

    private var namedColorView: some View {
        let namedColor = CarCatalog.colorSwatchMap.first { $0.name == colorValue }?.color
        return Text(colorValue)
            .font(.system(size: fontSize, weight: .semibold))
            .foregroundColor(namedColor ?? GAC.textMain)
            .shadow(color: (namedColor?.needsContrastShadow ?? false) ? .black.opacity(0.6) : .clear,
                    radius: 1, x: 0, y: 1)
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
        onDelete: {},
        onCarUpdated: { _ in }
    )
}
