import SwiftUI
import Combine

struct CreateGroupView: View {
    let friends: [Profile]
    let onCreate: (String, [UUID]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var groupName        = ""
    @State private var selectedFriendIDs: Set<UUID> = []

    private var nameIsValid: Bool {
        !groupName.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.background.ignoresSafeArea()

                List {
                    Section {
                        TextField("Group name", text: $groupName)
                            .foregroundColor(AppColor.textMain)
                    }
                    .listRowBackground(AppColor.surface)

                    if !friends.isEmpty {
                        Section {
                            ForEach(friends) { friend in
                                FriendSelectionRow(
                                    friend: friend,
                                    isSelected: selectedFriendIDs.contains(friend.id)
                                ) {
                                    if selectedFriendIDs.contains(friend.id) {
                                        selectedFriendIDs.remove(friend.id)
                                    } else {
                                        selectedFriendIDs.insert(friend.id)
                                    }
                                }
                            }
                        } header: {
                            Text("Invite friends (optional)")
                                .foregroundColor(AppColor.textFaint)
                                .font(.caption)
                        }
                        .listRowBackground(AppColor.surface)
                    }
                }
                .listStyle(.insetGrouped)
                .background(AppColor.background)
                .scrollContentBackground(.hidden)
            }
            .navigationTitle("New Group")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        onCreate(groupName.trimmingCharacters(in: .whitespaces), Array(selectedFriendIDs))
                        dismiss()
                    }
                    .disabled(!nameIsValid)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundColor(nameIsValid ? AppColor.brakeOrange : AppColor.textFaint)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

private struct FriendSelectionRow: View {
    let friend: Profile
    let isSelected: Bool
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(AppColor.raised).frame(width: 36, height: 36)
                    Text(String((friend.displayName ?? friend.username ?? "?").prefix(1)).uppercased())
                        .font(.caption.weight(.semibold))
                        .foregroundColor(AppColor.textMuted)
                }
                Text(friend.displayName ?? friend.username ?? "Unknown")
                    .font(.subheadline)
                    .foregroundColor(AppColor.textMain)
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .foregroundColor(isSelected ? AppColor.brakeOrange : AppColor.textFaint)
            }
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    CreateGroupView(friends: [], onCreate: { _, _ in })
}
