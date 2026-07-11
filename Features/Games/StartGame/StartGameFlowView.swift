import SwiftUI

/// The "Start a Game" flow, presented as a sheet from `GamesView` — one
/// screen, matching `New Game.dc.html` from the "Games page redesign"
/// Claude Design project exactly (layout, spacing, copy, colors).
///
/// Games are always played through a group now: "Invite Friends & Create
/// Group" opens the real `CreateGroupView` friend-picker/name flow, and
/// the resulting group is auto-selected. Only the 3 most-recently-used
/// groups show above that button — see `StartGameViewModel.loadOptions`.
struct StartGameFlowView: View {
    var onCreated: (Game) -> Void

    @StateObject private var viewModel = StartGameViewModel()
    @Environment(\.dismiss) private var dismiss
    @State private var isShowingCarPicker = false
    @State private var isShowingCreateGroup = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    navRow
                    titleSection
                    winConditionSection
                    winConditionConfig
                    whosPlayingSection

                    if let errorMessage = viewModel.errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundColor(.red)
                            .padding(.horizontal, 20)
                            .padding(.bottom, 12)
                    }
                }
            }
            .background(GC.bg.ignoresSafeArea())
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom) {
                createButton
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
            .sheet(isPresented: $isShowingCreateGroup) {
                CreateGroupView(friends: viewModel.friends) { name, friendIDs in
                    Task { await viewModel.createGroupAndSelect(name: name, inviteFriendIDs: friendIDs) }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { await viewModel.loadOptions() }
    }

    // MARK: - Nav

    private var navRow: some View {
        ZStack {
            Text("New Game")
                .font(.system(size: 17, weight: .bold))
                .foregroundColor(GC.textMain)
            HStack {
                Button("Cancel") { dismiss() }
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(GC.orangeText)
                Spacer()
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
        .padding(.bottom, 24)
    }

    // MARK: - Title

    private var titleSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionLabel("Game Title")
                .padding(.bottom, 8)
            // Fixed, not editable, for now.
            Text(viewModel.title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundColor(GC.textMain)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(GC.overlay(0.05))
                .cornerRadius(16)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(GC.overlay(0.08), lineWidth: 1))
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 30)
    }

    // MARK: - Win condition

    private var winConditionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("Win Condition")
            ForEach(GameWinCondition.allCases, id: \.self) { condition in
                winConditionRow(condition)
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 30)
    }

    private func winConditionRow(_ condition: GameWinCondition) -> some View {
        let isSelected = viewModel.winCondition == condition
        return Button {
            viewModel.winCondition = condition
        } label: {
            HStack(alignment: .top, spacing: 14) {
                radioIndicator(isSelected: isSelected)
                VStack(alignment: .leading, spacing: 3) {
                    Text(condition.displayName)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(GC.textMain)
                    Text(condition.shortDescription)
                        .font(.system(size: 13.5))
                        .foregroundColor(GC.textOnDark(0.5))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(16)
            .background(isSelected ? GC.orange.opacity(0.09) : GC.overlay(0.035))
            .cornerRadius(18)
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(isSelected ? GC.orange.opacity(0.4) : GC.overlay(0.07), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var winConditionConfig: some View {
        switch viewModel.winCondition {
        case .mostPointsByEndTime:
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel("Duration")
                HStack(spacing: 10) {
                    ForEach(StartGameViewModel.durationPresets, id: \.self) { days in
                        durationPill(days)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)

        case .firstToSpecificCar:
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel("Target Car")
                Button {
                    isShowingCarPicker = true
                } label: {
                    HStack {
                        Text(viewModel.targetCarLabel ?? "Choose a car")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(viewModel.targetCarLabel == nil ? GC.textOnDark(0.4) : GC.textMain)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption)
                            .foregroundColor(GC.textOnDark(0.4))
                    }
                    .padding(16)
                    .background(GC.overlay(0.035))
                    .cornerRadius(16)
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(GC.overlay(0.07), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
    }

    private func durationPill(_ days: Int) -> some View {
        let isSelected = viewModel.durationDays == days
        return Button {
            viewModel.durationDays = days
        } label: {
            Text("\(days)d")
                .font(.system(size: 16, weight: isSelected ? .heavy : .bold))
                .foregroundColor(isSelected ? Color(hex: "1A0C08") : GC.textOnDark(0.6))
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(isSelected ? GC.orange : GC.overlay(0.05))
                .cornerRadius(14)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(isSelected ? Color.clear : GC.overlay(0.08), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Who's playing

    private var whosPlayingSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            sectionLabel("Who's Playing")

            if viewModel.isLoadingOptions {
                HStack {
                    Spacer()
                    ProgressView().tint(GC.textOnDark(0.5))
                    Spacer()
                }
                .padding(.vertical, 8)
            } else {
                ForEach(viewModel.groups) { group in
                    groupRow(group)
                }
                inviteFriendsRow
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 30)
    }

    private func groupRow(_ group: PlayerGroup) -> some View {
        let isSelected = viewModel.selectedGroupID == group.id
        return Button {
            viewModel.selectedGroupID = isSelected ? nil : group.id
        } label: {
            HStack(spacing: 14) {
                radioIndicator(isSelected: isSelected)
                ZStack {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(GC.overlay(0.06))
                        .frame(width: 38, height: 38)
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 15))
                        .foregroundColor(GC.textOnDark(0.6))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(group.name)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(GC.textMain)
                    Text("\(group.memberCount) member\(group.memberCount == 1 ? "" : "s")")
                        .font(.system(size: 13))
                        .foregroundColor(GC.textOnDark(0.5))
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(isSelected ? GC.orange.opacity(0.09) : GC.overlay(0.035))
            .cornerRadius(18)
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(isSelected ? GC.orange.opacity(0.4) : GC.overlay(0.07), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var inviteFriendsRow: some View {
        Button {
            isShowingCreateGroup = true
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11)
                        .fill(GC.orange.opacity(0.14))
                        .frame(width: 38, height: 38)
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(GC.orangeText)
                }
                Text("Invite Friends & Create Group")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(GC.orangeText)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(GC.overlay(0.035))
            .cornerRadius(18)
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(GC.overlay(0.07), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    // MARK: - Shared

    private func radioIndicator(isSelected: Bool) -> some View {
        ZStack {
            Circle()
                .stroke(isSelected ? GC.orange : GC.textOnDark(0.3), lineWidth: 2)
                .frame(width: 22, height: 22)
            if isSelected {
                Circle()
                    .fill(GC.orange)
                    .frame(width: 11, height: 11)
            }
        }
        .frame(width: 22, height: 22)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 13, weight: .bold))
            .foregroundColor(GC.textOnDark(0.4))
            .textCase(.uppercase)
            .kerning(0.6)
    }

    private var createButton: some View {
        Button {
            Task {
                if let game = await viewModel.createGame() {
                    onCreated(game)
                }
            }
        } label: {
            ZStack {
                if viewModel.isCreating {
                    ProgressView().tint(.white)
                } else {
                    HStack {
                        Spacer()
                        Text("Create")
                            .font(.system(size: 16, weight: .heavy))
                            .foregroundColor(.white)
                        Spacer()
                    }
                    HStack {
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .padding(.trailing, 22)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(viewModel.canCreate ? GC.orange : GC.overlay(0.08))
            .cornerRadius(17)
        }
        .disabled(!viewModel.canCreate || viewModel.isCreating)
        .padding(.horizontal, 20)
        .padding(.top, 12)
        .padding(.bottom, 28)
        .background(GC.bg)
    }
}

#Preview {
    StartGameFlowView(onCreated: { _ in })
}
