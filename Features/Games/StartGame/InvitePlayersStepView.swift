import SwiftUI

/// Step 2 of the Start Game flow: choose either selected friends or an
/// existing group (mutually exclusive in this v1 UI — the underlying
/// service can technically take both). "Create game" actually writes the
/// game + participant rows.
///
/// TODO: friend/group data here is exactly what `FriendService`/
/// `GroupService` currently support — no request/invite-notification UI
/// exists yet, so an invited friend only sees the game once they open the
/// Games tab (see `ActiveGameView`'s join banner), not via a push/alert.
struct InvitePlayersStepView: View {
    @ObservedObject var viewModel: StartGameViewModel
    var onCreated: (Game) -> Void

    private enum Source: String, CaseIterable { case friends = "Friends", group = "Group" }
    @State private var source: Source = .friends

    var body: some View {
        VStack(spacing: 0) {
            Picker("Invite from", selection: $source) {
                ForEach(Source.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(16)
            .onChange(of: source) { _, newValue in
                switch newValue {
                case .friends: viewModel.selectedGroupID = nil
                case .group: viewModel.selectedFriendIDs.removeAll()
                }
            }

            if viewModel.isLoadingOptions {
                Spacer()
                ProgressView().tint(GC.textFaint)
                Spacer()
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        switch source {
                        case .friends: friendsList
                        case .group: groupsList
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }

            if let errorMessage = viewModel.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundColor(.red)
                    .padding(.horizontal, 16)
            }

            createButton
        }
        .background(GC.bg)
    }

    @ViewBuilder
    private var friendsList: some View {
        if viewModel.friends.isEmpty {
            emptyState("No friends yet", "Add friends from the Crew tab to invite them to a game.")
        } else {
            ForEach(viewModel.friends) { friend in
                friendRow(friend)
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

    @ViewBuilder
    private var groupsList: some View {
        if viewModel.groups.isEmpty {
            emptyState("No groups yet", "Group creation isn't wired up yet — invite friends directly for now.")
        } else {
            ForEach(viewModel.groups) { group in
                let isSelected = viewModel.selectedGroupID == group.id
                Button {
                    viewModel.selectedGroupID = isSelected ? nil : group.id
                } label: {
                    HStack {
                        Text(group.name)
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
        }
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
                Text("Create game")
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
    }
}

#Preview {
    InvitePlayersStepView(viewModel: StartGameViewModel(), onCreated: { _ in })
}
