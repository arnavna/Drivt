import SwiftUI

/// Friends list for any user's profile — own or someone else's. Reached
/// via the "Friends" stat tap on any profile header. Each row shows a
/// dynamic action button reflecting the current user's relationship with
/// that person: "Invite" (no connection), "Pending" (request sent),
/// or "Remove" (already friends). The current user's own row shows no
/// button. All actions are optimistic with silent revert on failure.
struct UserFriendsListView: View {
    let userID: UUID
    let displayName: String

    private enum RowAction {
        case remove(friendshipID: UUID)
        case pending
        case invite
        case none
    }

    @State private var friends: [Profile] = []
    @State private var rowActions: [UUID: RowAction] = [:]
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var previewedUserID: UUID?
    @State private var pendingRemoval: Profile?
    @State private var inFlight: Set<UUID> = []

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
        .sheet(item: $previewedUserID) { id in
            ProfilePreviewView(userID: id)
        }
        .confirmationDialog(
            pendingRemoval.map { "Remove \($0.displayName ?? $0.username ?? "friend")?" } ?? "",
            isPresented: Binding(
                get: { pendingRemoval != nil },
                set: { if !$0 { pendingRemoval = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Remove Friend", role: .destructive) {
                if let profile = pendingRemoval { Task { await performRemove(profile) } }
                pendingRemoval = nil
            }
            Button("Cancel", role: .cancel) { pendingRemoval = nil }
        }
    }

    private func row(for friend: Profile) -> some View {
        HStack(spacing: 12) {
            Button { previewedUserID = friend.id } label: {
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
            }
            .buttonStyle(.plain)

            if let action = rowActions[friend.id] {
                actionButton(for: friend, action: action)
            }
        }
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func actionButton(for profile: Profile, action: RowAction) -> some View {
        switch action {
        case .none:
            EmptyView()
        case .remove:
            Button { pendingRemoval = profile } label: {
                Text("Remove")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.red)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(Color.black)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.red.opacity(0.6), lineWidth: 1))
            }
        case .pending:
            Text("Pending")
                .font(.caption.weight(.semibold))
                .foregroundColor(AppColor.textFaint)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(AppColor.raised)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(AppColor.border, lineWidth: 1))
        case .invite:
            Button {
                Task { await performInvite(profile) }
            } label: {
                Text("Invite")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(AppColor.garageBlue)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .disabled(inFlight.contains(profile.id))
        }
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
            async let theirFriendsTask  = friendService.fetchFriends(userID: userID)
            async let myFriendsTask     = friendService.fetchFriendEntries()
            async let pendingIDsTask    = friendService.fetchSentPendingRecipientIDs()
            async let myIDTask          = friendService.currentUserID()

            let (theirFriends, myFriends, pendingIDs, myID) = try await (
                theirFriendsTask, myFriendsTask, pendingIDsTask, myIDTask
            )

            let friendMap = Dictionary(
                uniqueKeysWithValues: myFriends.map { ($0.profile.id, $0.friendshipID) }
            )

            self.friends = theirFriends
            self.rowActions = Dictionary(uniqueKeysWithValues: theirFriends.map { profile in
                let action: RowAction
                if profile.id == myID {
                    action = .none
                } else if let fid = friendMap[profile.id] {
                    action = .remove(friendshipID: fid)
                } else if pendingIDs.contains(profile.id) {
                    action = .pending
                } else {
                    action = .invite
                }
                return (profile.id, action)
            })
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }
    }

    private func performInvite(_ profile: Profile) async {
        inFlight.insert(profile.id)
        defer { inFlight.remove(profile.id) }
        rowActions[profile.id] = .pending
        do {
            try await friendService.sendFriendRequest(to: profile.id)
        } catch {
            rowActions[profile.id] = .invite
        }
    }

    private func performRemove(_ profile: Profile) async {
        guard case .remove(let fid) = rowActions[profile.id] else { return }
        rowActions[profile.id] = .invite
        do {
            try await friendService.removeFriendship(friendshipID: fid)
        } catch {
            rowActions[profile.id] = .remove(friendshipID: fid)
        }
    }
}

#Preview {
    NavigationStack {
        UserFriendsListView(userID: UUID(), displayName: "Jane")
    }
}
