import SwiftUI

/// The full "Start a Game" flow, presented as a sheet from `GamesView` —
/// one consolidated screen (config + audience together), matching the
/// reference design. `onCreated` fires once the game row (and its
/// participants) actually exist in the database.
///
/// Groups are the primary "who's playing" picker (single-select, radio
/// style); "Invite Friends & Create Group" is a secondary action that
/// reveals the existing friend multi-select inline rather than a second
/// screen. Friend and group selection stay mutually exclusive, same as
/// the old two-step flow — see `StartGameViewModel.canCreate`.
struct StartGameFlowView: View {
    var onCreated: (Game) -> Void

    @StateObject private var viewModel = StartGameViewModel()
    @Environment(\.dismiss) private var dismiss
    @State private var isShowingCarPicker = false
    @State private var isShowingFriendPicker = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    titleField
                    winConditionPicker
                    winConditionConfig
                    whosPlayingSection

                    if let errorMessage = viewModel.errorMessage {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundColor(.red)
                    }

                    Spacer(minLength: 12)
                }
                .padding(16)
            }
            .background(GC.bg.ignoresSafeArea())
            .navigationTitle("New Game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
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
        }
        .preferredColorScheme(.dark)
        .task { await viewModel.loadOptions() }
    }

    // MARK: - Title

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

    // MARK: - Win condition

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

    // MARK: - Who's playing

    private var whosPlayingSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionLabel("Who's playing")

            if viewModel.isLoadingOptions {
                HStack {
                    Spacer()
                    ProgressView().tint(GC.textFaint)
                    Spacer()
                }
                .padding(.vertical, 8)
            } else {
                if viewModel.groups.isEmpty {
                    Text("No groups yet — invite friends directly below.")
                        .font(.caption)
                        .foregroundColor(GC.textFaint)
                } else {
                    VStack(spacing: 8) {
                        ForEach(viewModel.groups) { group in
                            groupRow(group)
                        }
                    }
                }

                inviteFriendsButton

                if isShowingFriendPicker {
                    friendsList
                        .padding(.top, 4)
                }
            }
        }
    }

    private func groupRow(_ group: PlayerGroup) -> some View {
        let isSelected = viewModel.selectedGroupID == group.id
        return Button {
            viewModel.selectedGroupID = isSelected ? nil : group.id
            if !isSelected { viewModel.selectedFriendIDs.removeAll() }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundColor(isSelected ? GC.orange : GC.textFaint)
                Text(group.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(GC.textMain)
                Spacer()
            }
            .padding(12)
            .background(isSelected ? GC.raised : GC.surface)
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(isSelected ? GC.orange.opacity(0.6) : GC.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private var inviteFriendsButton: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { isShowingFriendPicker.toggle() }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "person.badge.plus")
                    .font(.subheadline.weight(.semibold))
                Text("Invite Friends & Create Group")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Image(systemName: isShowingFriendPicker ? "chevron.up" : "chevron.down")
                    .font(.caption.weight(.semibold))
            }
            .foregroundColor(GC.orange)
            .padding(12)
            .background(GC.surface)
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(GC.orange.opacity(0.3), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var friendsList: some View {
        if viewModel.friends.isEmpty {
            emptyState("No friends yet", "Add friends from the Crew tab to invite them to a game.")
        } else {
            VStack(spacing: 8) {
                ForEach(viewModel.friends) { friend in
                    friendRow(friend)
                }
            }
        }
    }

    private func friendRow(_ friend: Profile) -> some View {
        let isSelected = viewModel.selectedFriendIDs.contains(friend.id)
        return Button {
            if isSelected {
                viewModel.selectedFriendIDs.remove(friend.id)
            } else {
                viewModel.selectedFriendIDs.insert(friend.id)
                viewModel.selectedGroupID = nil
            }
        } label: {
            HStack(spacing: 12) {
                Circle()
                    .fill(GC.raised)
                    .frame(width: 34, height: 34)
                    .overlay(
                        Text(initials(for: friend))
                            .font(.caption.bold())
                            .foregroundColor(GC.textMain)
                    )
                Text(friend.displayName ?? friend.username ?? "Player")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(GC.textMain)
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(isSelected ? GC.orange : GC.textFaint)
            }
            .padding(12)
            .background(GC.raised)
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(GC.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func emptyState(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(GC.textMain)
            Text(subtitle)
                .font(.caption)
                .foregroundColor(GC.textMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(GC.raised)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(GC.border, lineWidth: 1))
    }

    private func initials(for profile: Profile) -> String {
        let name = profile.displayName ?? profile.username ?? "?"
        return String(name.prefix(2)).uppercased()
    }

    // MARK: - Shared

    private func sectionLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundColor(GC.textFaint)
            .textCase(.uppercase)
            .kerning(0.4)
    }

    private var createButton: some View {
        Button {
            Task {
                if let game = await viewModel.createGame() {
                    onCreated(game)
                }
            }
        } label: {
            if viewModel.isCreating {
                ProgressView().tint(GC.bg)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(GC.orange)
                    .cornerRadius(12)
            } else {
                Text("Create Game")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(GC.bg)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(viewModel.canCreate ? GC.orange : GC.border)
                    .cornerRadius(12)
            }
        }
        .disabled(!viewModel.canCreate || viewModel.isCreating)
        .padding(16)
        .background(GC.bg)
    }
}

#Preview {
    StartGameFlowView(onCreated: { _ in })
}
