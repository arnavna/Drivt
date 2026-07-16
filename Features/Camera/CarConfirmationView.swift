import SwiftUI

struct CarConfirmationView: View {
    @ObservedObject var viewModel: CameraSpottingViewModel
    let image: UIImage

    // Snapshot the AI-populated values the moment this screen appears so
    // "Revert to AI Guess" knows what to go back to.
    @State private var initialMake = ""
    @State private var initialModel = ""
    @State private var initialColor = ""

    @State private var showMakePicker = false
    @State private var showModelPicker = false
    @State private var showColorPicker = false
    @State private var showYearPicker = false
    // Wheel picker needs a concrete Int binding — synced to viewModel.year on confirm.
    @State private var pendingYear = Calendar.current.component(.year, from: Date())

    var body: some View {
        VStack(spacing: 0) {
            header

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    photo
                        .padding(.horizontal, 16)

                    if viewModel.aiResult != nil {
                        aiMatchCard
                            .padding(.horizontal, 16)
                    }

                    if isEdited {
                        revertButton
                            .padding(.horizontal, 16)
                    }

                    detailRowsCard
                        .padding(.horizontal, 16)

                    captionField
                        .padding(.horizontal, 16)
                }
                .padding(.top, 12)
                .padding(.bottom, 8)
            }

            bottomBar
        }
        .onAppear {
            initialMake = viewModel.make
            initialModel = viewModel.model
            initialColor = viewModel.color
            pendingYear = viewModel.aiResult?.estimatedYearStart
                ?? Calendar.current.component(.year, from: Date())
            if viewModel.requiresRetake { viewModel.isShowingRetakeAlert = true }
        }
        .onChange(of: viewModel.requiresRetake) { _, newValue in
            if newValue { viewModel.isShowingRetakeAlert = true }
        }
        .alert(
            "That entry doesn't match the car in the image.",
            isPresented: $viewModel.isShowingRetakeAlert
        ) {
            Button("Retake photo", action: viewModel.retake)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Please take another photo to verify this spot.")
        }
    }

    // MARK: - Helpers

    private var isEdited: Bool {
        guard viewModel.aiResult != nil else { return false }
        return viewModel.make != initialMake
            || viewModel.model != initialModel
            || viewModel.color != initialColor
            || !viewModel.year.isEmpty
    }

    private var yearPlaceholder: String {
        guard let s = viewModel.aiResult?.estimatedYearStart,
              let e = viewModel.aiResult?.estimatedYearEnd else { return "Select year" }
        return s == e ? "Est. \(s)" : "Est. \(s)–\(e)"
    }

    private var yearPickerRange: ClosedRange<Int> {
        let current = Calendar.current.component(.year, from: Date())
        return 1970...(current + 1)
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Button(action: viewModel.retake) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("Retake")
                }
                .font(.subheadline.weight(.medium))
                .foregroundColor(AppColor.textMuted)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            Spacer()
            Text("Spot a car")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppColor.textMain)
            Spacer()
            Color.clear.frame(width: 56, height: 1)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    // MARK: - Photo

    private var photo: some View {
        Image(uiImage: image)
            .resizable()
            .aspectRatio(contentMode: .fill)
            .frame(height: 200)
            .frame(maxWidth: .infinity)
            .clipped()
            .cornerRadius(16)
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppColor.border, lineWidth: 1))
    }

    // MARK: - AI Match card

    @ViewBuilder
    private var aiMatchCard: some View {
        if let ai = viewModel.aiResult {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    Image(systemName: "sparkles")
                        .font(.caption)
                        .foregroundColor(AppColor.garageBlue)
                    Text("AI Match")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(AppColor.textFaint)
                        .textCase(.uppercase)
                        .kerning(0.4)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 4) {
                        confidenceBadge(ai.confidence)
                        if let tier = viewModel.matchedDefinition?.definition.rarityTier {
                            rarityBadge(tier)
                        }
                    }
                }

                if !viewModel.locationLabel.isEmpty {
                    HStack(spacing: 5) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.caption)
                            .foregroundColor(AppColor.brakeOrange)
                        Text(viewModel.locationLabel)
                            .font(.caption.weight(.medium))
                            .foregroundColor(AppColor.textMuted)
                            .lineLimit(1)
                    }
                }
            }
            .padding(14)
            .background(AppColor.raised)
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
        }
    }

    private func confidenceBadge(_ confidence: Double) -> some View {
        let pct = Int((confidence * 100).rounded())
        let color: Color = confidence >= CarRecognitionResult.highConfidenceThreshold
            ? AppColor.successGreen
            : confidence >= 0.5 ? AppColor.amber : AppColor.textFaint
        return Text("\(pct)% match")
            .font(.caption2.weight(.semibold))
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(color.opacity(0.12))
            .cornerRadius(4)
    }

    private func rarityBadge(_ tier: RarityTier) -> some View {
        Text(tier.displayName.uppercased())
            .font(.caption2.weight(.bold))
            .foregroundColor(tier.badgeColor)
            .kerning(0.3)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tier.badgeColor.opacity(0.16))
            .clipShape(Capsule())
    }

    // MARK: - Revert button

    private var revertButton: some View {
        Button {
            viewModel.make = initialMake
            viewModel.model = initialModel
            viewModel.color = initialColor
            viewModel.year = ""
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "sparkles")
                    .font(.caption)
                Text("Revert to AI Guess")
                    .font(.caption.weight(.semibold))
            }
            .foregroundColor(AppColor.brakeOrange)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Detail rows card

    private var detailRowsCard: some View {
        VStack(spacing: 0) {
            detailRow(label: "Make", value: viewModel.make, placeholder: "Select make") {
                showMakePicker = true
            }
            .sheet(isPresented: $showMakePicker) {
                SpotSearchablePickerSheet(
                    title: "Choose make",
                    options: viewModel.makeOptions,
                    selection: $viewModel.make
                )
            }

            Divider().background(AppColor.border)

            detailRow(label: "Model", value: viewModel.model, placeholder: "Enter model") {
                showModelPicker = true
            }
            .sheet(isPresented: $showModelPicker) {
                SpotTextEditSheet(
                    title: "Model",
                    value: $viewModel.model,
                    placeholder: "e.g. Civic"
                )
            }

            Divider().background(AppColor.border)

            detailRow(label: "Color", value: viewModel.color, placeholder: "Select color") {
                showColorPicker = true
            }
            .sheet(isPresented: $showColorPicker) {
                SpotSearchablePickerSheet(
                    title: "Choose color",
                    options: viewModel.colorOptions,
                    selection: $viewModel.color
                )
            }

            Divider().background(AppColor.border)

            detailRow(label: "Year", value: viewModel.year, placeholder: yearPlaceholder) {
                if let y = Int(viewModel.year) { pendingYear = y }
                showYearPicker = true
            }
            .sheet(isPresented: $showYearPicker) {
                SpotYearPickerSheet(
                    range: yearPickerRange,
                    selected: $pendingYear,
                    onConfirm: { viewModel.year = "\(pendingYear)" },
                    onClear: { viewModel.year = "" }
                )
            }
        }
        .background(AppColor.raised)
        .cornerRadius(12)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
    }

    private func detailRow(
        label: String,
        value: String,
        placeholder: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack {
                Text(label)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(AppColor.textMuted)
                    .frame(width: 80, alignment: .leading)
                Text(value.isEmpty ? placeholder : value)
                    .font(.system(size: 14, weight: value.isEmpty ? .regular : .semibold))
                    .foregroundColor(value.isEmpty ? AppColor.textFaint : AppColor.textMain)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.caption)
                    .foregroundColor(AppColor.textFaint)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Caption

    private var captionField: some View {
        TextField("Add a caption…", text: $viewModel.caption, axis: .vertical)
            .lineLimit(1...2)
            .font(.system(size: 14))
            .foregroundColor(AppColor.textMain)
            .padding(12)
            .background(AppColor.raised)
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
    }

    // MARK: - Bottom bar (pinned)

    private var bottomBar: some View {
        VStack(spacing: 8) {
            Divider().background(AppColor.border)

            SwiftUI.Group {
                if let reason = viewModel.mismatchReason {
                    SpotRetakeRequiredBanner(reason: reason, onRetake: viewModel.retake)
                } else if viewModel.isLikelyScreenPhoto {
                    SpotScreenPhotoWarningBanner(onRetake: viewModel.retake)
                } else if viewModel.claimStatus != .notClaimed {
                    SpotAlreadyClaimedBanner(claimStatus: viewModel.claimStatus)
                } else {
                    SpotPointsBanner(
                        status: viewModel.effectiveVerificationStatus,
                        earnsPoints: viewModel.earnsPoints
                    )
                }
            }
            .padding(.horizontal, 16)

            SpotSubmitButton(
                isEnabled: viewModel.canSubmit && !viewModel.requiresRetake,
                action: viewModel.submit
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 20)
        }
        .padding(.top, 8)
        .background(AppColor.background)
    }
}

// MARK: - Searchable picker sheet (Make / Color)

private struct SpotSearchablePickerSheet: View {
    let title: String
    let options: [String]
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [String] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return options }
        let prefix = options.filter { $0.lowercased().hasPrefix(q) }.sorted()
        let rest = options
            .filter { !$0.lowercased().hasPrefix(q) && $0.lowercased().contains(q) }
            .sorted()
        return prefix + rest
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.background.ignoresSafeArea()
                List {
                    ForEach(filtered, id: \.self) { option in
                        Button {
                            selection = option
                            dismiss()
                        } label: {
                            HStack {
                                Text(option)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(AppColor.textMain)
                                Spacer()
                                if option == selection {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(AppColor.brakeOrange)
                                }
                            }
                        }
                        .listRowBackground(AppColor.raised)
                    }
                }
                .scrollContentBackground(.hidden)
                .searchable(text: $query, prompt: "Search")
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Text edit sheet (Model)

private struct SpotTextEditSheet: View {
    let title: String
    @Binding var value: String
    let placeholder: String
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.background.ignoresSafeArea()
                VStack(alignment: .leading, spacing: 16) {
                    TextField(placeholder, text: $draft)
                        .font(.body)
                        .foregroundColor(AppColor.textMain)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.words)
                        .padding(14)
                        .background(AppColor.raised)
                        .cornerRadius(12)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        value = draft.trimmingCharacters(in: .whitespaces)
                        dismiss()
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .onAppear { draft = value }
    }
}

// MARK: - Year wheel picker sheet

private struct SpotYearPickerSheet: View {
    let range: ClosedRange<Int>
    @Binding var selected: Int
    let onConfirm: () -> Void
    let onClear: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.background.ignoresSafeArea()
                Picker("Year", selection: $selected) {
                    ForEach(Array(range).reversed(), id: \.self) { year in
                        Text(verbatim: "\(year)").tag(year)
                    }
                }
                .pickerStyle(.wheel)
                .labelsHidden()
            }
            .navigationTitle("Select year")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear") {
                        onClear()
                        dismiss()
                    }
                    .foregroundColor(AppColor.textFaint)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onConfirm()
                        dismiss()
                    }
                    .foregroundColor(AppColor.brakeOrange)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

#Preview {
    ZStack {
        AppColor.background.ignoresSafeArea()
        CarConfirmationView(
            viewModel: CameraSpottingViewModel(),
            image: UIImage(systemName: "car.side.fill") ?? UIImage()
        )
    }
}
