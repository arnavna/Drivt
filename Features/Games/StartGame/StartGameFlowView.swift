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
    @State private var isShowingCreateGroup = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    navRow
                    titleSection
                    // `winConditionSection` (the picker between this and
                    // "First to spot a specific rarity") is deliberately
                    // not shown — that mode is being retired from new-game
                    // selection for now (existing games using it, and all
                    // the underlying win-condition code, are untouched).
                    // With only one real choice left, showing a picker for
                    // it would be more confusing than just not showing one;
                    // `viewModel.winCondition` already defaults to
                    // `.mostPointsByEndTime`, so nothing else needs to change.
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
                bottomBar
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

    // Plain heading, not styled as an input — this is always just the
    // selected game type's name (currently only "Spot Race" exists), never
    // user-editable, so it shouldn't carry the same card/border treatment
    // real fields below it use.
    private var titleSection: some View {
        Text(viewModel.title)
            .font(.system(size: 22, weight: .bold))
            .foregroundColor(GC.textMain)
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
            // Repeat policy only means anything for this win condition —
            // "first to a rarity" already ends on its first qualifying
            // spot game-wide, so there's never a second spot to repeat
            // against either way.
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel("Mode")
                HStack(spacing: 10) {
                    ForEach(GameRepeatPolicy.allCases, id: \.self) { policy in
                        modePill(policy)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)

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

        case .firstToSpecificRarity:
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel("Target Rarity")
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(RarityTier.allCases, id: \.self) { tier in
                        rarityPill(tier)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 30)
        }
    }

    private func rarityPill(_ tier: RarityTier) -> some View {
        let isSelected = viewModel.targetRarityTier == tier
        return Button {
            viewModel.targetRarityTier = tier
        } label: {
            Text(tier.displayName)
                .font(.system(size: 13, weight: isSelected ? .heavy : .bold))
                .multilineTextAlignment(.center)
                .foregroundColor(isSelected ? Color(hex: "1A0C08") : GC.textOnDark(0.6))
                .frame(maxWidth: .infinity)
                .frame(height: 50)
                .background(isSelected ? tier.badgeColor : GC.overlay(0.05))
                .cornerRadius(14)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(isSelected ? Color.clear : GC.overlay(0.08), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    private func modePill(_ policy: GameRepeatPolicy) -> some View {
        let isSelected = viewModel.repeatPolicy == policy
        return Button {
            viewModel.repeatPolicy = policy
        } label: {
            Text(policy.displayName)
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

    // MARK: - Bottom bar

    // Mode description card lives here, not in winConditionConfig, per
    // the product ask: it should sit right above Create, always visible
    // together with it regardless of scroll position — not scroll away
    // with the rest of the form content.
    private var bottomBar: some View {
        VStack(spacing: 12) {
            if viewModel.winCondition == .mostPointsByEndTime {
                modeDescriptionCard
                    .padding(.horizontal, 20)
            }
            createButton
                .padding(.horizontal, 20)
        }
        .padding(.top, 12)
        .padding(.bottom, 28)
        .background(GC.bg)
    }

    private var modeDescriptionCard: some View {
        Text(viewModel.repeatPolicy.shortDescription)
            .font(.system(size: 13))
            .foregroundColor(GC.textOnDark(0.7))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(GC.overlay(0.06))
            .cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(GC.overlay(0.1), lineWidth: 1))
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
    }
}

#Preview {
    StartGameFlowView(onCreated: { _ in })
}
