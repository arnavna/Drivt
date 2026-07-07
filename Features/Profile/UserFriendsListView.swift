import SwiftUI

/// Read-only friends list for someone else's profile, reached via the
/// "Friends" stat on their profile preview when their stats are public.
/// Unlike the self-scoped `FriendsListView`, there's no remove affordance —
/// tapping a row just opens that friend's own profile preview.
struct UserFriendsListView: View {
    let userID: UUID
    let displayName: String

    @State private var friends: [Profile] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var previewedUserID: UUID?

    private let friendService = FriendService()

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            if isLoading {
                ProgressView().tint(AppColor.textFaint)
            } else if let errorMessage {
                Text(errorMessage)
                    .font(.subheadline)
                    .foregroundColor(AppColor.textMuted)
                    .padding(24)
            } else if friends.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(friends) { friend in
                            row(for: friend)
                            if friend.id != friends.last?.id {
                                Divider().background(AppColor.border)
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
        }
        .navigationTitle("\(displayName)'s Friends")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(item: $previewedUserID) { userID in
            ProfilePreviewView(userID: userID)
        }
    }

    private func row(for friend: Profile) -> some View {
        Button {
            previewedUserID = friend.id
        } label: {
            HStack(spacing: 12) {
                AvatarView(profile: friend, size: 44)

                VStack(alignment: .leading, spacing: 2) {
                    Text(friend.displayName ?? friend.username ?? "Driver")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(AppColor.textMain)
                    if let username = friend.username {
                        Text("@\(username)")
                            .font(.caption)
                            .foregroundColor(AppColor.textFaint)
                    }
                }

                Spacer()
            }
            .padding(.vertical, 10)
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "person.2")
                .font(.system(size: 28))
                .foregroundColor(AppColor.textFaint)
            Text("No friends yet")
                .font(.subheadline.weight(.medium))
                .foregroundColor(AppColor.textMain)
            Text("\(displayName) hasn't added any friends yet")
                .font(.caption)
                .foregroundColor(AppColor.textFaint)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            friends = try await friendService.fetchFriends(userID: userID)
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }
    }
}

#Preview {
    NavigationStack {
        UserFriendsListView(userID: UUID(), displayName: "Jane")
    }
}
