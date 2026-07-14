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

    var body: some View {
        switch mode {
        case .add(let category):
            AddCarWizardView(category: category, onSave: onSave, onCancel: { dismiss() })
        case .edit(let car):
            EditCarFormView(car: car, onSave: onSave, onDismiss: { dismiss() })
        }
    }
}

// MARK: - Edit Form

private struct EditCarFormView: View {
    let car: GarageCar
    let onSave: (GarageCar) -> Void
    let onDismiss: () -> Void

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

    init(car: GarageCar, onSave: @escaping (GarageCar) -> Void, onDismiss: @escaping () -> Void) {
        self.car = car
        self.onSave = onSave
        self.onDismiss = onDismiss
        _year = State(initialValue: car.year.map(String.init) ?? "")
        _make = State(initialValue: car.make)
        _model = State(initialValue: car.model)
        _color = State(initialValue: car.color ?? "")
        _nickname = State(initialValue: car.nickname ?? "")
        _notes = State(initialValue: car.notes ?? "")
        _existingImageURL = State(initialValue: car.imageURL)
    }

    private var isDreamCar: Bool { car.carType == .dream }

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
            .navigationTitle(isDreamCar ? "Edit dream car" : "Edit car")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onDismiss() }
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
        .task { await loadMakeOptions() }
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
                let saved = try await garageService.updateCar(
                    id: car.id,
                    make: make.trimmingCharacters(in: .whitespaces),
                    model: model.trimmingCharacters(in: .whitespaces),
                    year: Int(year.trimmingCharacters(in: .whitespaces)),
                    color: color.trimmingCharacters(in: .whitespaces).isEmpty ? nil : color.trimmingCharacters(in: .whitespaces),
                    nickname: nickname.trimmingCharacters(in: .whitespaces).isEmpty ? nil : nickname.trimmingCharacters(in: .whitespaces),
                    notes: notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes.trimmingCharacters(in: .whitespacesAndNewlines),
                    imageURL: imageURL
                )
                onSave(saved)
                onDismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

// MARK: - Add Car Wizard

private struct AddCarWizardView: View {
    let category: CarCategory
    let onSave: (GarageCar) -> Void
    let onCancel: () -> Void

    private let totalSteps = 7
    @State private var currentStep = 1

    // Step 1
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var selectedImage: UIImage?

    // Step 2
    @State private var make = ""
    @State private var customMake = ""

    // Step 3
    @State private var model = ""
    @State private var customModel = ""

    // Step 4
    @State private var yearText = ""
    @State private var customYearText = ""

    // Step 5
    @State private var color = ""
    @State private var customColor = ""
    @State private var selectedMods: Set<ModificationType> = []

    // Step 6
    @State private var nickname = ""
    @State private var notes = ""

    // Catalog
    @State private var makeOptions: [String] = CarCatalog.mergedMakes(catalogMakes: [])
    @State private var makeModelPairs: [(make: String, model: String)] = []

    @State private var isSaving = false
    @State private var errorMessage: String?

    private let garageService = GarageService()
    private let storageService = StorageService()
    private let carDefinitionService = CarDefinitionService()

    private var isDreamCar: Bool { category == .dream }

    private var effectiveMake: String {
        make == "Other" ? customMake.trimmingCharacters(in: .whitespaces) : make
    }

    private var effectiveModel: String {
        if make == "Other" || modelOptions.isEmpty {
            return customModel.trimmingCharacters(in: .whitespaces)
        }
        return model == "Other" ? customModel.trimmingCharacters(in: .whitespaces) : model
    }

    private var effectiveYear: String {
        yearText == "Other" ? customYearText.trimmingCharacters(in: .whitespaces) : yearText
    }

    private var effectiveColor: String {
        color == "Other" ? customColor.trimmingCharacters(in: .whitespaces) : color
    }

    private var modelOptions: [String] {
        guard !effectiveMake.isEmpty, make != "Other" else { return [] }
        let models = makeModelPairs
            .filter { $0.make.lowercased() == effectiveMake.lowercased() }
            .map { $0.model }
        let sorted = Array(Set(models)).sorted()
        // DIAG
        print("[DIAG:modelOptions] make=\(make.debugDescription) effectiveMake=\(effectiveMake.debugDescription) pairsLoaded=\(makeModelPairs.count) matchedModels=\(models.count) result=\(sorted.count)")
        return sorted.isEmpty ? [] : sorted + ["Other"]
    }

    private static let yearOptions: [String] = {
        let currentYear = Calendar.current.component(.year, from: Date())
        return (1900...currentYear).reversed().map { String($0) } + ["Other"]
    }()

    private var canAdvance: Bool {
        switch currentStep {
        case 2: return !effectiveMake.isEmpty
        case 3: return !effectiveModel.isEmpty
        default: return true
        }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                GAC.bg.ignoresSafeArea()

                VStack(spacing: 0) {
                    progressBar
                        .padding(.horizontal, 24)
                        .padding(.top, 8)
                        .padding(.bottom, 4)

                    ScrollView {
                        stepContent
                            .padding(.horizontal, 24)
                            .padding(.top, 20)
                            .padding(.bottom, 120)
                            .id(currentStep)
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .animation(.easeInOut(duration: 0.2), value: currentStep)
                }

                bottomNav
            }
            .navigationTitle(isDreamCar ? "Add dream car" : "Add car")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { onCancel() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { await loadCatalog() }
        .onChange(of: selectedPhotoItem) { _, newItem in
            Task {
                if let data = try? await newItem?.loadTransferable(type: Data.self),
                   let image = UIImage(data: data) {
                    selectedImage = image
                }
            }
        }
        .onChange(of: make) { _, _ in
            model = ""
            customModel = ""
        }
    }

    // MARK: Progress Bar

    private var progressBar: some View {
        HStack(spacing: 4) {
            ForEach(1...totalSteps, id: \.self) { step in
                Capsule()
                    .fill(step <= currentStep ? GAC.textMain : GAC.border)
                    .frame(height: 3)
                    .animation(.easeInOut(duration: 0.2), value: currentStep)
            }
        }
    }

    // MARK: Step Routing

    @ViewBuilder
    private var stepContent: some View {
        switch currentStep {
        case 1: step1Photo
        case 2: step2Make
        case 3: step3Model
        case 4: step4Year
        case 5: step5Customize
        case 6: step6Details
        default: step7Summary
        }
    }

    // MARK: Step 1 – Photo

    private var step1Photo: some View {
        VStack(alignment: .leading, spacing: 20) {
            stepHeader("Add a photo", subtitle: "Show off your car — you can skip this for now")

            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(GAC.surface)
                        .overlay(RoundedRectangle(cornerRadius: 16).stroke(GAC.border, lineWidth: 1))
                    if let selectedImage {
                        Image(uiImage: selectedImage)
                            .resizable()
                            .scaledToFill()
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                    } else {
                        VStack(spacing: 12) {
                            Image(systemName: "camera.fill")
                                .font(.system(size: 44))
                                .foregroundColor(GAC.textFaint)
                            Text("Tap to choose a photo")
                                .font(.subheadline)
                                .foregroundColor(GAC.textFaint)
                        }
                    }
                }
                .frame(height: 260)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)

            if selectedImage != nil {
                Button {
                    selectedImage = nil
                    selectedPhotoItem = nil
                } label: {
                    Label("Remove photo", systemImage: "xmark.circle")
                        .font(.subheadline)
                        .foregroundColor(GAC.textMuted)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Step 2 – Make

    private var step2Make: some View {
        VStack(alignment: .leading, spacing: 20) {
            stepHeader("What's the make?", subtitle: nil)

            SearchableSelectField(
                label: "Make",
                placeholder: "Select make",
                selection: $make,
                options: makeOptions + ["Other"]
            )
            .background(GAC.surface)
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))

            if make == "Other" {
                inputField("Enter make (e.g. Fisker, Rivian)", text: $customMake)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Step 3 – Model

    private var step3Model: some View {
        VStack(alignment: .leading, spacing: 20) {
            stepHeader(
                "What's the model?",
                subtitle: effectiveMake.isEmpty ? nil : effectiveMake
            )

            // DIAG
            let _ = { () -> Void in
                let branch = (make == "Other") ? "Other-make→textField"
                    : modelOptions.isEmpty ? "emptyOptions→textField(pairsLoaded=\(makeModelPairs.count))"
                    : "dropdown(\(modelOptions.count) options)"
                print("[DIAG:step3] make=\(make.debugDescription) branch=\(branch)")
            }()

            if make == "Other" || modelOptions.isEmpty {
                inputField("e.g. Civic, Mustang, 911", text: $customModel)
            } else {
                SearchableSelectField(
                    label: "Model",
                    placeholder: "Select model",
                    selection: $model,
                    options: modelOptions
                )
                .background(GAC.surface)
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))

                if model == "Other" {
                    inputField("Enter model", text: $customModel)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Step 4 – Year

    private var step4Year: some View {
        VStack(alignment: .leading, spacing: 20) {
            stepHeader("What year?", subtitle: "Optional — skip if you're not sure")

            SearchableSelectField(
                label: "Year",
                placeholder: "Select year",
                selection: $yearText,
                options: Self.yearOptions
            )
            .background(GAC.surface)
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))

            if yearText == "Other" {
                inputField("Enter year (e.g. 1987)", text: $customYearText)
                    .keyboardType(.numberPad)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Step 5 – Customize

    private var step5Customize: some View {
        VStack(alignment: .leading, spacing: 24) {
            stepHeader("Customize", subtitle: "Color and mods — both optional")

            VStack(alignment: .leading, spacing: 10) {
                Text("Color")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(GAC.textMuted)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 90), spacing: 8)], spacing: 8) {
                    ForEach(CarCatalog.colors + ["Other"], id: \.self) { option in
                        colorChip(option)
                    }
                }

                if color == "Other" {
                    inputField("Enter color", text: $customColor)
                }
            }

            Divider().background(GAC.border)

            VStack(alignment: .leading, spacing: 10) {
                Text("Modifications")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(GAC.textMuted)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                    ForEach(ModificationType.allCases, id: \.self) { modType in
                        modChip(modType)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func colorChip(_ option: String) -> some View {
        let isSelected = color == option
        return Button {
            color = color == option ? "" : option
        } label: {
            Text(option)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .foregroundColor(isSelected ? GAC.bg : GAC.textMain)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity)
                .background(isSelected ? GAC.textMain : GAC.surface)
                .cornerRadius(8)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSelected ? Color.clear : GAC.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.12), value: color)
    }

    private func modChip(_ modType: ModificationType) -> some View {
        let isSelected = selectedMods.contains(modType)
        return Button {
            if isSelected { selectedMods.remove(modType) } else { selectedMods.insert(modType) }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: modType.symbolName).font(.system(size: 11))
                Text(modType.displayName).font(.system(size: 13, weight: .medium)).lineLimit(1)
            }
            .foregroundColor(isSelected ? GAC.bg : GAC.textMain)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(isSelected ? GAC.textMain : GAC.surface)
            .cornerRadius(8)
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSelected ? Color.clear : GAC.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.12), value: selectedMods)
    }

    // MARK: Step 6 – Details

    private var step6Details: some View {
        VStack(alignment: .leading, spacing: 20) {
            stepHeader("Any other details?", subtitle: "Both optional")

            inputField("Nickname (e.g. The Weekend Car)", text: $nickname)

            TextField("Notes — what's the story with this one?", text: $notes, axis: .vertical)
                .lineLimit(3...6)
                .font(.system(size: 15))
                .foregroundColor(GAC.textMain)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(GAC.surface)
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Step 7 – Summary

    private var step7Summary: some View {
        VStack(alignment: .leading, spacing: 20) {
            stepHeader("Looks good?", subtitle: "Review before adding to your garage")

            if let selectedImage {
                Image(uiImage: selectedImage)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 180)
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            VStack(spacing: 0) {
                summaryRow("Make", value: effectiveMake)
                Divider().background(GAC.border)
                summaryRow("Model", value: effectiveModel)
                if !effectiveYear.isEmpty {
                    Divider().background(GAC.border)
                    summaryRow("Year", value: effectiveYear)
                }
                if !effectiveColor.isEmpty {
                    Divider().background(GAC.border)
                    summaryRow("Color", value: effectiveColor)
                }
                let trimmedNickname = nickname.trimmingCharacters(in: .whitespaces)
                if !trimmedNickname.isEmpty {
                    Divider().background(GAC.border)
                    summaryRow("Nickname", value: trimmedNickname)
                }
            }
            .background(GAC.surface)
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(GAC.border, lineWidth: 1))

            if !selectedMods.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Modifications")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(GAC.textMuted)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 6)], spacing: 6) {
                        ForEach(
                            Array(selectedMods).sorted { $0.displayName < $1.displayName },
                            id: \.self
                        ) { mod in
                            HStack(spacing: 4) {
                                Image(systemName: mod.symbolName).font(.system(size: 11))
                                Text(mod.displayName).font(.system(size: 12, weight: .medium)).lineLimit(1)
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

            let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedNotes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Notes")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(GAC.textMuted)
                    Text(trimmedNotes)
                        .font(.system(size: 14))
                        .foregroundColor(GAC.textMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(GAC.surface)
                        .cornerRadius(10)
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))
                }
            }

            if let errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundColor(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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

    // MARK: Bottom Navigation

    private var bottomNav: some View {
        HStack(spacing: 12) {
            if currentStep > 1 {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { currentStep -= 1 }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold))
                        Text("Back").font(.system(size: 16, weight: .semibold))
                    }
                    .foregroundColor(GAC.textMain)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(GAC.surface)
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(GAC.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            if currentStep == totalSteps {
                Button {
                    Task { await saveToGarage() }
                } label: {
                    SwiftUI.Group {
                        if isSaving {
                            ProgressView().tint(GAC.bg)
                        } else {
                            Text("Add to Garage")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(GAC.bg)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(GAC.blue)
                    .cornerRadius(12)
                }
                .buttonStyle(.plain)
                .disabled(isSaving)
            } else {
                let isSkip = currentStep == 1 && selectedImage == nil
                Button {
                    guard canAdvance else { return }
                    withAnimation(.easeInOut(duration: 0.2)) { currentStep += 1 }
                } label: {
                    HStack(spacing: 6) {
                        Text(isSkip ? "Skip" : "Next")
                            .font(.system(size: 16, weight: .semibold))
                        if !isSkip {
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold))
                        }
                    }
                    .foregroundColor(canAdvance ? GAC.bg : GAC.textFaint)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(canAdvance ? GAC.blue : GAC.surface)
                    .cornerRadius(12)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(canAdvance ? Color.clear : GAC.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(!canAdvance)
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
        .background(GAC.bg.shadow(color: .black.opacity(0.4), radius: 12, x: 0, y: -6).ignoresSafeArea())
    }

    // MARK: Helpers

    @ViewBuilder
    private func stepHeader(_ title: String, subtitle: String?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 26, weight: .bold))
                .foregroundColor(GAC.textMain)
            if let subtitle {
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundColor(GAC.textMuted)
            }
        }
    }

    private func inputField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .font(.system(size: 15))
            .foregroundColor(GAC.textMain)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .background(GAC.surface)
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(GAC.border, lineWidth: 1))
    }

    private func loadCatalog() async {
        print("[DIAG:loadCatalog] started")
        async let makesTask = carDefinitionService.fetchDistinctMakes()
        async let pairsTask = carDefinitionService.fetchDistinctMakeModels()
        if let makes = try? await makesTask {
            makeOptions = CarCatalog.mergedMakes(catalogMakes: makes)
            print("[DIAG:loadCatalog] makes OK → \(makeOptions.count) options")
        } else {
            print("[DIAG:loadCatalog] ❌ fetchDistinctMakes threw — makeOptions stays at supplemental-only default (\(makeOptions.count))")
        }
        do {
            let pairs = try await carDefinitionService.fetchDistinctMakeModels()
            makeModelPairs = pairs
            let acuraCount = pairs.filter { $0.make.lowercased() == "acura" }.count
            print("[DIAG:loadCatalog] pairs OK → \(pairs.count) total, \(acuraCount) Acura models: \(pairs.filter { $0.make.lowercased() == "acura" }.map(\.model))")
        } catch {
            print("[DIAG:loadCatalog] ❌ fetchDistinctMakeModels threw: \(error)")
        }
    }

    private func saveToGarage() async {
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }
        do {
            var imageURL: String?
            if let selectedImage {
                imageURL = try await storageService.upload(
                    selectedImage, to: .carImages, filename: "\(UUID().uuidString).jpg"
                )
            }

            let finalYear: Int? = {
                let y = effectiveYear
                guard !y.isEmpty else { return nil }
                return Int(y)
            }()

            let saved = try await garageService.addCar(
                category: category,
                make: effectiveMake,
                model: effectiveModel,
                year: finalYear,
                color: effectiveColor.isEmpty ? nil : effectiveColor,
                nickname: nickname.trimmingCharacters(in: .whitespaces).isEmpty ? nil : nickname.trimmingCharacters(in: .whitespaces),
                notes: notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : notes.trimmingCharacters(in: .whitespacesAndNewlines),
                imageURL: imageURL
            )

            for modType in selectedMods {
                try? await garageService.addModification(carID: saved.id, type: modType, notes: nil)
            }

            onSave(saved)
            onCancel()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

#Preview {
    GarageCarEditorView(mode: .add(category: .owned), onSave: { _ in })
}
