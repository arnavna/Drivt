import Foundation
import Combine

// MARK: - Group display item (ViewModel-layer aggregate for GroupsSection)

struct GroupDisplayItem: Identifiable {
    var id: UUID { group.id }
    let group: Group
    let memberCount: Int
    let role: GroupMemberRole
}

// MARK: - ViewModel

/// Drives the Groups list, Create Group flow, and Group Invitations section
/// on the Games page.
@MainActor
final class GroupsViewModel: ObservableObject {
    @Published var groups: [GroupDisplayItem] = []
    @Published var groupInvites: [GroupInvite] = []
    @Published var acceptedFriends: [Profile] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let groupService = GroupService()

    /// In-flight `load()` call, if any — cancelled before a new one starts so
    /// the initial `.task` and a sheet's `onDismiss { load() }` can't race
    /// and interleave.
    private var loadTask: Task<Void, Never>?

    func load() async {
        loadTask?.cancel()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performLoad()
        }
        loadTask = task
        await task.value
    }

    private func performLoad() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            async let rawGroups = groupService.fetchMyGroups()
            async let invites   = groupService.fetchIncomingGroupInvites()
            async let myFriends = groupService.fetchMyFriends()

            let (g, i, mf) = try await (rawGroups, invites, myFriends)
            try Task.checkCancellation()
            groups          = g.map { GroupDisplayItem(group: $0.group, memberCount: $0.memberCount, role: $0.role) }
            groupInvites    = i
            acceptedFriends = mf
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }
    }

    func createGroup(name: String, inviteFriendIDs: [UUID]) async {
        do {
            let group = try await groupService.createGroup(name: name)
            for friendID in inviteFriendIDs {
                try? await groupService.inviteFriend(groupID: group.id, userID: friendID)
            }
            await reloadGroups()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func acceptGroupInvite(_ invite: GroupInvite) async {
        do {
            try await groupService.acceptGroupInvite(invite)
            groupInvites.removeAll { $0.id == invite.id }
            await reloadGroups()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func declineGroupInvite(_ invite: GroupInvite) async {
        do {
            try await groupService.declineGroupInvite(invite)
            groupInvites.removeAll { $0.id == invite.id }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func reloadGroups() async {
        guard let rawGroups = try? await groupService.fetchMyGroups() else { return }
        groups = rawGroups.map { GroupDisplayItem(group: $0.group, memberCount: $0.memberCount, role: $0.role) }
    }
}
