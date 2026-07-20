import SwiftUI
import PhotosUI
import NukeUI
import Nuke

/// Add/edit sheet for an owned or dream car. Both modes now use the
/// 7-step wizard — `.edit` pre-populates every field from the existing
/// car and switches the save action to UPDATE instead of INSERT.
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
            AddCarWizardView(category: car.carType, editingCar: car, onSave: onSave, onCancel: { dismiss() })
        }
    }
}

// MARK: - Add / Edit Wizard

private struct AddCarWizardView: View {
    let category: CarCategory
    let editingCar: GarageCar?
    let onSave: (GarageCar) -> Void
    let onCancel: () -> Void

    // Edit-mode identifiers — non-nil when editing an existing car.
    @State private var editingCarID: UUID?
    @State private var existingImageURL: String?
    @State private var existingModRecords: [CarModification] = []

    private let totalSteps = 7
    @State private var currentStep = 1

    // Step 1
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var selectedImage: UIImage?
    @State private var rawImageForCropping: UIImage?
    @State private var showImageCropper = false
    @State private var cropperID = UUID()
    @State private var isLoadingPhoto = false
    @State private var usesSilhouette = false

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
    @State private var customColorPickerColor: Color = .white
    @State private var showColorPicker = false
    @State private var selectedMods: Set<ModificationType> = []

    private let swatchSize: CGFloat = 50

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

    init(
        category: CarCategory,
        editingCar: GarageCar? = nil,
        onSave: @escaping (GarageCar) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.category = category
        self.editingCar = editingCar
        self.onSave = onSave
        self.onCancel = onCancel
        // Pre-populate step fields from the existing car when editing.
        _editingCarID = State(initialValue: editingCar?.id)
        _existingImageURL = State(initialValue: editingCar?.imageURL)
        _make = State(initialValue: editingCar?.make ?? "")
        _model = State(initialValue: editingCar?.model ?? "")
        _yearText = State(initialValue: editingCar.flatMap { $0.year.map(String.init) } ?? "")
        // Hex colors from a previous custom pick are restored into the picker;
        // standard named colors restore normally.
        let carColor = editingCar?.color ?? ""
        if carColor.hasPrefix("#"), let hexColor = Color(hexString: carColor) {
            _color = State(initialValue: "Other")
            _customColorPickerColor = State(initialValue: hexColor)
        } else {
            _color = State(initialValue: carColor)
        }
        _nickname = State(initialValue: editingCar?.nickname ?? "")
        _notes = State(initialValue: editingCar?.notes ?? "")
        _usesSilhouette = State(initialValue: editingCar?.usesSilhouette ?? false)
    }

    private var isDreamCar: Bool { category == .dream }
    private var isEditing: Bool { editingCarID != nil }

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
        guard color == "Other" else { return color }
        return customColorPickerColor.toHexString() ?? "#FFFFFF"
    }

    private var modelOptions: [String] {
        guard !effectiveMake.isEmpty, make != "Other" else { return [] }
        let models = makeModelPairs
            .filter { $0.make.lowercased() == effectiveMake.lowercased() }
            .map { $0.model }
        let sorted = Array(Set(models)).sorted()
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
            .navigationTitle(isEditing
                ? (isDreamCar ? "Edit dream car" : "Edit car")
                : (isDreamCar ? "Add dream car" : "Add car"))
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
            guard newItem != nil else { return }
            isLoadingPhoto = true
            Task {
                defer { isLoadingPhoto = false }
                guard let data = try? await newItem?.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else { return }
                let prepared = await Task.detached(priority: .userInitiated) {
                    let maxDimension: CGFloat = 2000
                    let size = image.size
                    let scale = min(1, maxDimension / max(size.width, size.height))
                    let targetSize = CGSize(width: size.width * scale, height: size.height * scale)
                    let renderer = UIGraphicsImageRenderer(size: targetSize)
                    return renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: targetSize)) }
                }.value
                rawImageForCropping = prepared
                cropperID = UUID()
                showImageCropper = true
            }
        }
        .fullScreenCover(isPresented: $showImageCropper) {
            if let rawImageForCropping {
                CarImageCropperView(
                    image: rawImageForCropping,
                    onCancel: {
                        showImageCropper = false
                        self.rawImageForCropping = nil
                        selectedPhotoItem = nil
                    },
                    onConfirm: { cropped in
                        selectedImage = cropped
                        showImageCropper = false
                        self.rawImageForCropping = nil
                    }
                )
                .id(cropperID)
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
            stepHeader("Add a photo", subtitle: "Show off your car (you can skip this for now)")

            ZStack {
                RoundedRectangle(cornerRadius: 16)
                    .fill(GAC.surface)
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(GAC.border, lineWidth: 1))

                // Pure SwiftUI image layer — decoupled from PhotosPicker so
                // UIKit's picker internals can't interfere with re-renders.
                if isLoadingPhoto {
                    AppSpinner(size: 32)
                } else if let selectedImage {
                    Image(uiImage: selectedImage)
                        .resizable()
                        .scaledToFill()
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                } else if let urlString = existingImageURL,
                          let url = URL(string: urlString)?.supabaseThumbnail(width: 400, height: 170) {
                    LazyImage(url: url) { state in
                        if let image = state.image {
                            image.resizable().scaledToFill()
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                        } else {
                            AppSpinner(size: 32)
                        }
                    }
                    .processors([ImageProcessors.Resize(size: CGSize(width: 400, height: 170))])
                    .animation(.easeInOut(duration: 0.25))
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

                // Transparent PhotosPicker on top as a pure tap target.
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .aspectRatio(2.35, contentMode: .fit)
            .frame(maxWidth: .infinity)

            if selectedImage != nil || existingImageURL != nil {
                HStack {
                    Button {
                        selectedImage = nil
                        selectedPhotoItem = nil
                        existingImageURL = nil
                    } label: {
                        Label("Remove photo", systemImage: "xmark.circle")
                            .font(.subheadline)
                            .foregroundColor(GAC.textMuted)
                    }
                    Spacer()
                    HStack(spacing: 8) {
                        Text("Silhouette")
                            .font(.subheadline)
                            .foregroundColor(GAC.textMuted)
                        Toggle("", isOn: $usesSilhouette)
                            .labelsHidden()
                            .tint(GAC.blue)
                    }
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
            stepHeader("What year?", subtitle: "Optional. Skip if you're not sure.")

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
            stepHeader("Customize", subtitle: "Color and mods (both optional)")

            VStack(alignment: .leading, spacing: 10) {
                colorSectionHeader

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 54), spacing: 6)], spacing: 12) {
                    ForEach(CarCatalog.colors, id: \.self) { colorName in
                        colorSwatch(colorName)
                    }
                    otherSwatch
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

    // "Color: ColorName" section header — name is inline and styled in the swatch color.
    private var colorSectionHeader: some View {
        HStack(spacing: 0) {
            Text("Color")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(GAC.textMuted)
            if !color.isEmpty {
                Text(": ")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(GAC.textMuted)
                colorNameLabel
            }
        }
    }

    @ViewBuilder
    private var colorNameLabel: some View {
        let content = colorLabelContent
        Text(content.0)
            .font(.system(size: 13, weight: .semibold))
            .foregroundColor(content.1)
            .shadow(color: content.1.needsContrastShadow ? .black.opacity(0.65) : .clear, radius: 2, x: 0, y: 1)
    }

    private var colorLabelContent: (String, Color) {
        if color == "Other" {
            let hex = customColorPickerColor.toHexString() ?? "#FFFFFF"
            return (Color.colorFamilyName(hex: hex), customColorPickerColor)
        }
        if let entry = CarCatalog.colorSwatchMap.first(where: { $0.name == color }) {
            return (color, entry.color)
        }
        return (color, GAC.textMain)
    }

    private func colorSwatch(_ colorName: String) -> some View {
        let isSelected = color == colorName
        let swatchColor = CarCatalog.colorSwatchMap.first { $0.name == colorName }?.color ?? .gray
        return ZStack {
            Circle()
                .strokeBorder(GAC.textMain, lineWidth: 2.5)
                .frame(width: swatchSize + 10, height: swatchSize + 10)
                .opacity(isSelected ? 1 : 0)
            Circle()
                .fill(swatchColor)
                .frame(width: swatchSize, height: swatchSize)
                .overlay(Circle().strokeBorder(GAC.border.opacity(0.4), lineWidth: 0.5))
        }
        .frame(width: swatchSize + 10, height: swatchSize + 10)
        .onTapGesture {
            withAnimation(.easeInOut(duration: 0.12)) {
                color = isSelected ? "" : colorName
            }
        }
        .animation(.easeInOut(duration: 0.12), value: color)
    }

    private var otherSwatch: some View {
        let isSelected = color == "Other"
        return ZStack {
            Circle()
                .strokeBorder(GAC.textMain, lineWidth: 2.5)
                .frame(width: swatchSize + 10, height: swatchSize + 10)
                .opacity(isSelected ? 1 : 0)
            Button {
                withAnimation(.easeInOut(duration: 0.12)) { color = "Other" }
                showColorPicker = true
            } label: {
                ZStack {
                    if isSelected {
                        Circle().fill(customColorPickerColor)
                    } else {
                        Circle().fill(
                            AngularGradient(
                                colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink, .red],
                                center: .center
                            )
                        )
                    }
                    Image(systemName: "paintpalette.fill")
                        .font(.system(size: 18))
                        .foregroundColor(.white)
                        .shadow(color: .black.opacity(0.45), radius: 2)
                }
                .frame(width: swatchSize, height: swatchSize)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(GAC.border.opacity(0.4), lineWidth: 0.5))
            }
            .buttonStyle(.plain)
        }
        .frame(width: swatchSize + 10, height: swatchSize + 10)
        .animation(.easeInOut(duration: 0.12), value: color)
        .sheet(isPresented: $showColorPicker) {
            ColorPickerBridge(color: $customColorPickerColor)
                .ignoresSafeArea()
        }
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

            TextField("What's the story with this one?", text: $notes, axis: .vertical)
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
            stepHeader(
                isEditing ? "Review changes" : "Looks good?",
                subtitle: isEditing ? "Make sure everything looks right" : "Review before adding to your garage"
            )

            if let selectedImage {
                Image(uiImage: selectedImage)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity, minHeight: 180, maxHeight: 180)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            } else if let urlString = existingImageURL,
                      let url = URL(string: urlString)?.supabaseThumbnail(width: 400, height: 180) {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                    } else {
                        AppSpinner(size: 32)
                    }
                }
                .processors([ImageProcessors.Resize(size: CGSize(width: 400, height: 180))])
                .animation(.easeInOut(duration: 0.25))
                .frame(maxWidth: .infinity, minHeight: 180, maxHeight: 180)
                .clipped()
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
                    HStack {
                        Text("Color")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(GAC.textMuted)
                            .frame(width: 80, alignment: .leading)
                        CarColorValueView(colorValue: effectiveColor)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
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
                            Text(isEditing ? "Save Changes" : "Add to Garage")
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
                // "Skip" only on step 1 when there's no photo at all (neither
                // newly picked nor an existing URL from the car being edited).
                let isSkip = currentStep == 1 && selectedImage == nil && existingImageURL == nil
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
        // Pre-warm Nuke's disk cache for the existing image as soon as the
        // editor opens — runs concurrently with the catalog fetches so the
        // image is ready by the time the user reaches step 1 or step 7.
        if let urlString = existingImageURL, let url = URL(string: urlString) {
            Task { _ = try? await ImagePipeline.shared.image(for: url) }
        }

        async let makesTask = carDefinitionService.fetchDistinctMakes()
        async let pairsTask = carDefinitionService.fetchDistinctMakeModels()
        if let makes = try? await makesTask {
            makeOptions = CarCatalog.mergedMakes(catalogMakes: makes)
        }
        if let pairs = try? await pairsTask {
            makeModelPairs = pairs
        }
        // In edit mode, fetch existing modifications to pre-select chips
        // in step 5 and to enable diffing (remove/add) on save.
        if let carID = editingCarID,
           let mods = try? await garageService.fetchModifications(for: carID) {
            existingModRecords = mods
            selectedMods = Set(mods.map { $0.type })
        }
    }

    private func saveToGarage() async {
        errorMessage = nil
        isSaving = true
        defer { isSaving = false }
        do {
            // Upload a new photo if the user picked one; otherwise keep the
            // existing URL (nil for a brand-new car with no photo).
            var imageURL: String? = isEditing ? existingImageURL : nil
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

            let trimmedNickname = nickname.trimmingCharacters(in: .whitespaces)
            let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)

            let saved: GarageCar
            if let carID = editingCarID {
                // UPDATE path: write the car row then diff modifications.
                saved = try await garageService.updateCar(
                    id: carID,
                    make: effectiveMake,
                    model: effectiveModel,
                    year: finalYear,
                    color: effectiveColor.isEmpty ? nil : effectiveColor,
                    nickname: trimmedNickname.isEmpty ? nil : trimmedNickname,
                    notes: trimmedNotes.isEmpty ? nil : trimmedNotes,
                    imageURL: imageURL,
                    usesSilhouette: usesSilhouette
                )
                let existingTypes = Set(existingModRecords.map { $0.type })
                for mod in existingModRecords where !selectedMods.contains(mod.type) {
                    try? await garageService.removeModification(id: mod.id)
                }
                for modType in selectedMods where !existingTypes.contains(modType) {
                    try? await garageService.addModification(carID: carID, type: modType, notes: nil)
                }
            } else {
                // INSERT path: create the car then attach all chosen mods.
                saved = try await garageService.addCar(
                    category: category,
                    make: effectiveMake,
                    model: effectiveModel,
                    year: finalYear,
                    color: effectiveColor.isEmpty ? nil : effectiveColor,
                    nickname: trimmedNickname.isEmpty ? nil : trimmedNickname,
                    notes: trimmedNotes.isEmpty ? nil : trimmedNotes,
                    imageURL: imageURL,
                    usesSilhouette: usesSilhouette
                )
                for modType in selectedMods {
                    try? await garageService.addModification(carID: saved.id, type: modType, notes: nil)
                }
            }

            onSave(saved)
            onCancel()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// Thin bridge that owns UIColorPickerViewController and pipes color
// selections back via a binding. All presentation is handled by SwiftUI's
// .sheet modifier — no present/dismiss logic lives here, which eliminates
// the hasPresentedPicker flag and the side-effects it caused (stuck state
// on double-tap, phantom re-presentation after step navigation).
private struct ColorPickerBridge: UIViewControllerRepresentable {
    @Binding var color: Color
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIColorPickerViewController {
        let picker = UIColorPickerViewController()
        picker.selectedColor = UIColor(color)
        picker.supportsAlpha = false
        picker.view.backgroundColor = .systemBackground
        picker.delegate = context.coordinator
        picker.isModalInPresentation = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIColorPickerViewController, context: Context) {
        uiViewController.isModalInPresentation = false
    }

    class Coordinator: NSObject, UIColorPickerViewControllerDelegate {
        let parent: ColorPickerBridge
        init(_ parent: ColorPickerBridge) { self.parent = parent }

        func colorPickerViewController(
            _ viewController: UIColorPickerViewController,
            didSelect color: UIColor,
            continuously: Bool
        ) {
            parent.color = Color(color)
        }

        func colorPickerViewControllerDidFinish(_ viewController: UIColorPickerViewController) {
            parent.dismiss()
        }
    }
}

#Preview {
    GarageCarEditorView(mode: .add(category: .owned), onSave: { _ in })
}
