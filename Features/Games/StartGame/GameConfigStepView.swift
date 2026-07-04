import SwiftUI

/// Step 1 of the Start Game flow: title, win condition, and that
/// condition's specific target. "Next" hands off to
/// `InvitePlayersStepView` — nothing is created yet.
struct GameConfigStepView: View {
    @ObservedObject var viewModel: StartGameViewModel
    @State private var isShowingCarPicker = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                titleField
                winConditionPicker
                winConditionConfig
                Spacer(minLength: 12)
            }
            .padding(16)
        }
        .safeAreaInset(edge: .bottom) {
            nextButton
        }
        .sheet(isPresented: $isShowingCarPicker) {
            SpecificCarPickerView(
                options: viewModel.availableCarOptions,
                selectedMake: viewModel.targetCarMake,
                selectedModel: viewModel.targetCarModel
            ) { make, model in
                viewModel.targetCarMake = make
                viewModel.targetCarModel = model
            }
        }
    }

    private var titleField: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("Game title")
            TextField("Spot Race", text: $viewModel.title)
                .font(.subheadline.weight(.medium))
                .foregroundColor(GC.textMain)
                .padding(12)
                .background(GC.raised)
                .cornerRadius(10)
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(GC.border, lineWidth: 1))
        }
    }

    private var winConditionPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("Win condition")
            VStack(spacing: 8) {
                ForEach(GameWinCondition.allCases, id: \.self) { condition in
                    winConditionRow(condition)
                }
            }
        }
    }

    private func winConditionRow(_ condition: GameWinCondition) -> some View {
        let isSelected = viewModel.winCondition == condition
        return Button {
            viewModel.winCondition = condition
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundColor(isSelected ? GC.orange : GC.textFaint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(condition.displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(GC.textMain)
                    Text(condition.shortDescription)
                        .font(.caption)
                        .foregroundColor(GC.textMuted)
                }
                Spacer()
            }
            .padding(12)
            .background(isSelected ? GC.raised : GC.surface)
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isSelected ? GC.orange.opacity(0.6) : GC.border, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var winConditionConfig: some View {
        switch viewModel.winCondition {
        case .mostPointsByEndTime:
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("Duration")
                presetRow(
                    values: StartGameViewModel.durationPresets,
                    selected: viewModel.durationDays,
                    label: { "\($0)d" }
                ) { viewModel.durationDays = $0 }
                Text("Custom duration coming soon.")
                    .font(.caption2)
                    .foregroundColor(GC.textFaint)
            }

        case .firstToPoints:
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("Point target")
                presetRow(
                    values: StartGameViewModel.pointTargetPresets,
                    selected: viewModel.targetPoints,
                    label: { "\($0)" }
                ) { viewModel.targetPoints = $0 }
                Text("Custom target coming soon.")
                    .font(.caption2)
                    .foregroundColor(GC.textFaint)
            }

        case .firstToRarity:
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("Rarity target")
                VStack(spacing: 8) {
                    ForEach(StartGameViewModel.rarityTargets, id: \.self) { tier in
                        let isSelected = viewModel.targetRarityTier == tier
                        Button {
                            viewModel.targetRarityTier = tier
                        } label: {
                            HStack {
                                Text("\(tier.rawValue.capitalized) or higher")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(GC.textMain)
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(GC.orange)
                                }
                            }
                            .padding(12)
                            .background(isSelected ? GC.raised : GC.surface)
                            .cornerRadius(10)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(isSelected ? GC.orange.opacity(0.6) : GC.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

        case .firstToSpecificCar:
            VStack(alignment: .leading, spacing: 8) {
                sectionLabel("Target car")
                Button {
                    isShowingCarPicker = true
                } label: {
                    HStack {
                        Text(viewModel.targetCarLabel ?? "Choose a car")
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(viewModel.targetCarLabel == nil ? GC.textFaint : GC.textMain)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(GC.textFaint)
                    }
                    .padding(12)
                    .background(GC.surface)
                    .cornerRadius(10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(GC.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func presetRow(
        values: [Int], selected: Int, label: @escaping (Int) -> String, onSelect: @escaping (Int) -> Void
    ) -> some View {
        HStack(spacing: 8) {
            ForEach(values, id: \.self) { value in
                let isSelected = value == selected
                Button(label(value)) { onSelect(value) }
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(isSelected ? GC.bg : GC.textMain)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(isSelected ? GC.orange : GC.surface)
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(isSelected ? Color.clear : GC.border, lineWidth: 1)
                    )
            }
        }
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundColor(GC.textFaint)
            .textCase(.uppercase)
            .kerning(0.4)
    }

    private var nextButton: some View {
        Button {
            viewModel.step = .invite
        } label: {
            Text("Next")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(GC.bg)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(viewModel.canProceedToInvite ? GC.orange : GC.border)
                .cornerRadius(12)
        }
        .disabled(!viewModel.canProceedToInvite)
        .padding(16)
        .background(GC.bg)
    }
}

#Preview {
    GameConfigStepView(viewModel: StartGameViewModel())
        .background(GC.bg)
}
