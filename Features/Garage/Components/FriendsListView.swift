import SwiftUI

/// Instagram-style friends list: avatar + handle per row, with a
/// "Friends" pill on the right that confirms before unfriending.
struct FriendsListView: View {
    let friends: [FriendEntry]
    let isLoading: Bool
    let onRemove: (FriendEntry) -> Void
    let onRefresh: () async -> Void

    @State private var pendingRemoval: FriendEntry?

    var body: some View {
        SwiftUI.Group {
            if friends.isEmpty && !isLoading {
                emptyState
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(friends) { entry in
                            row(for: entry)
                            if entry.id != friends.last?.id {
                                Divider().background(GAC.border)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .refreshable { await onRefresh() }
        .confirmationDialog(
            pendingRemoval.map { "Remove \(displayName(for: $0.profile))?" } ?? "",
            isPresented: Binding(
                get: { pendingRemoval != nil },
                set: { if !$0 { pendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove Friend", role: .destructive) {
                if let entry = pendingRemoval { onRemove(entry) }
                pendingRemoval = nil
            }
            Button("Cancel", role: .cancel) { pendingRemoval = nil }
        }
    }

    private func row(for entry: FriendEntry) -> some View {
        HStack(spacing: 12) {
            avatar(for: entry.profile)

            VStack(alignment: .leading, spacing: 2) {
                Text(displayName(for: entry.profile))
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(GAC.textMain)
                if let username = entry.profile.username {
                    Text("@\(username)")
                        .font(.caption)
                        .foregroundColor(GAC.textFaint)
                }
            }

            Spacer()

            Button {
                pendingRemoval = entry
            } label: {
                Text("Friends")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(GAC.textMain)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(GAC.raised)
                    .cornerRadius(8)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(GAC.border, lineWidth: 1))
            }
        }
        .padding(.vertical, 10)
    }

    private func avatar(for profile: Profile) -> some View {
        ZStack {
            Circle().fill(GAC.surface)
            if let urlString = profile.avatarURL, let url = URL(string: urlString) {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Image(systemName: "person.fill")
                        .foregroundColor(GAC.textFaint)
                }
                .clipShape(Circle())
            } else {
                Image(systemName: "person.fill")
                    .foregroundColor(GAC.textFaint)
            }
        }
        .frame(width: 44, height: 44)
        .overlay(Circle().stroke(GAC.border, lineWidth: 1))
    }

    private func displayName(for profile: Profile) -> String {
        profile.displayName ?? profile.username ?? "Unknown"
    }

    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "person.2")
                    .font(.system(size: 28))
                    .foregroundColor(GAC.textFaint)
                Text("No friends yet")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(GAC.textMain)
                Text("Add friends to see them here")
                    .font(.caption)
                    .foregroundColor(GAC.textFaint)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 60)
        }
    }
}

#Preview {
    FriendsListView(
        friends: [
            FriendEntry(
                friendshipID: UUID(),
                profile: Profile(id: UUID(), username: "jdoe", displayName: "Jane Doe", avatarURL: nil, dailyDriverCarID: nil, createdAt: .now)
            ),
        ],
        isLoading: false,
        onRemove: { _ in },
        onRefresh: {}
    )
    .background(GAC.bg)
}
