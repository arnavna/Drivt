import SwiftUI
import PhotosUI
import NukeUI
import Nuke

/// Add/edit sheet for an owned or dream car. Shared between both
/// categories — `mode` decides which table row gets written and which
/// copy/fields make sense to show. Daily-driver is toggled from the card
/// menu, not here, since it lives on `profiles` rather than the car itself.
struct GarageCarEditorView: View {
    enum Mode: Identifiable {
        case add(category: CarCategory)
        case edit(GarageCar)

        var category: CarCategory {
            switch self {
            case .add(let category): return category
            case .edit(let car): return car.carType
            }
        }

        var id: String {
            switch self {
            case .add(let category): return "add-\(category.rawValue)"
            case .edit(let car): return "edit-\(car.id.uuidString)"
            }
        }
    }

    let mode: Mode
    let onSave: (GarageCar) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var year: String
    @State private var make: String
    @State private var model: String
    @State private var color: String
    @State private var nickname: String
    @State private var notes: String
    @State private var existingImageURL: String?

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var selectedImage: UIImage?

    @State private var isSaving = false
    @State private var errorMessage: String?
    @State private var makeOptions: [String] = CarCatalog.mergedMakes(catalogMakes: [])

    private let garageService = GarageService()
    private let storageService = StorageService()
    private let carDefinitionService = CarDefinitionService()

    init(mode: Mode, onSave: @escaping (GarageCar) -> Void) {
        self.mode = mode
        self.onSave = onSave
        switch mode {
        case .add:
            _year = State(initialValue: "")
            _make = State(initialValue: "")
            _model = State(initialValue: "")
            _color = State(initialValue: "")
            _nickname = State(initialValue: "")
            _notes = State(initialValue: "")
            _existingImageURL = State(initialValue: nil)
        case .edit(let car):
            _year = State(initialValue: car.year.map(String.init) ?? "")
            _make = State(initialValue: car.make)
            _model = State(initialValue: car.model)
            _color = State(initialValue: car.color ?? "")
            _nickname = State(initialValue: car.nickname ?? "")
            _notes = State(initialValue: car.notes ?? "")
            _existingImageURL = State(initialValue: car.imageURL)
        }
    }

    private var isDreamCar: Bool { mode.category == .dream }

    private var navTitle: String {
        switch mode {
        case .add: return isDreamCar ? "Add dream car" : "Add car"
        case .edit: return isDreamCar ? "Edit dream car" : "Edit car"
        }
    }

    private var canSave: Bool {
        !make.trimmingCharacters(in: .whitespaces).isEmpty
            && !model.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                GAC.bg.ignoresSafeArea()

                Form {
                    Section {
                        photoPicker
                    }
                    .listRowBackground(GAC.raised)

                    Section("Details") {
                        TextField(isDreamCar ? "Year (optional)" : "Year", text: $year)
                            .keyboardType(.numberPad)
                        SearchableSelectField(label: "Make", placeholder: "Select make", selection: $make, options: makeOptions)
                            .listRowInsets(EdgeInsets())
                        TextField("Model", text: $model)
                        SearchableSelectField(label: "Color", placeholder: "Select color", selection: $color, options: CarCatalog.colors)
                            .listRowInsets(EdgeInsets())
                        TextField("Nickname (optional)", text: $nickname)
                    }
                    .listRowBackground(GAC.raised)

                    Section("Notes") {
                        TextField("What's the story with this one?", text: $notes, axis: .vertical)
                            .lineLimit(3...6)
                    }
                    .listRowBackground(GAC.raised)

                    if let errorMessage {
                        Section {
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                        .listRowBackground(GAC.raised)
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationTitle(navTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save", action: save)
                            .disabled(!canSave)
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task {
            await loadMakeOptions()
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            Task {
                if let data = try? await newItem?.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    selectedImage = image
                }
            }
        }
    }

    @ViewBuilder
    private var photoPicker: some View {
        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(GAC.surface)

                if let selectedImage {
                    Image(uiImage: selectedImage).resizable().scaledToFill()
                } else if let existingImageURL,
                          let url = URL(string: existingImageURL)?.supabaseThumbnail(width: 400, height: 160) {
                    LazyImage(url: url) { state in
                        if let image = state.image {
                            image.resizable().scaledToFill()
                        } else {
                            ProgressView().tint(GAC.textFaint)
                        }
                    }
                    .processors([ImageProcessors.Resize(size: CGSize(width: 400, height: 160))])
                    .animation(.easeInOut(duration: 0.25))
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "camera")
                            .font(.system(size: 22))
                            .foregroundColor(GAC.textFaint)
                        Text("Add a photo")
                            .font(.caption)
                            .foregroundColor(GAC.textFaint)
                    }
                }
            }
            .frame(height: 160)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    /// Merges the live catalog's makes into `makeOptions`. Best-effort —
    /// on failure the static supplemental list (already set) still works.
    private func loadMakeOptions() async {
        guard let catalogMakes = try? await carDefinitionService.fetchDistinctMakes() else { return }
        makeOptions = CarCatalog.mergedMakes(catalogMakes: catalogMakes)
    }

    private func save() {
        errorMessage = nil
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                var imageURL = existingImageURL
                if let selectedImage {
                    imageURL = try await storageService.upload(
                        selectedImage, to: .carImages, filename: "\(UUID().uuidString).jpg"
                    )
                }

                let parsedYear = Int(year.trimmingCharacters(in: .whitespaces))
                let trimmedMake = make.trimmingCharacters(in: .whitespaces)
                let trimmedModel = model.trimmingCharacters(in: .whitespaces)
                let cleanColor = color.trimmingCharacters(in: .whitespaces)
                let cleanNickname = nickname.trimmingCharacters(in: .whitespaces)
                let cleanNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)

                let saved: GarageCar
                switch mode {
                case .add(let category):
                    saved = try await garageService.addCar(
                        category: category,
                        make: trimmedMake,
                        model: trimmedModel,
                        year: parsedYear,
                        color: cleanColor.isEmpty ? nil : cleanColor,
                        nickname: cleanNickname.isEmpty ? nil : cleanNickname,
                        notes: cleanNotes.isEmpty ? nil : cleanNotes,
                        imageURL: imageURL
                    )
                case .edit(let car):
                    saved = try await garageService.updateCar(
                        id: car.id,
                        make: trimmedMake,
                        model: trimmedModel,
                        year: parsedYear,
                        color: cleanColor.isEmpty ? nil : cleanColor,
                        nickname: cleanNickname.isEmpty ? nil : cleanNickname,
                        notes: cleanNotes.isEmpty ? nil : cleanNotes,
                        imageURL: imageURL
                    )
                }
                onSave(saved)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

#Preview {
    GarageCarEditorView(mode: .add(category: .owned), onSave: { _ in })
}
