import Foundation
import Combine

@MainActor
final class GroupDetailViewModel: ObservableObject {
    @Published var members: [GroupMember] = []
    @Published var activities: [ActivityFeedEntry] = []
    @Published var challenges: [Challenge] = []
    @Published var eligibleFriends: [Profile] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    let group: Group
    let userRole: GroupMemberRole
    private let service = GroupService()

    /// In-flight `load()` call, if any — cancelled before a new one starts so
    /// the initial `.task` and the invite sheet's `onDismiss { load() }` can't
    /// race and interleave.
    private var loadTask: Task<Void, Never>?

    init(group: Group, userRole: GroupMemberRole) {
        self.group    = group
        self.userRole = userRole
    }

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
        do {
            members = try await service.fetchGroupMembers(groupID: group.id)
        } catch is CancellationError { return
        } catch { errorMessage = "MEMBERS: \(error)"; return }

        do {
            activities = try await service.fetchGroupActivities(groupID: group.id)
        } catch is CancellationError { return
        } catch { errorMessage = "ACTIVITIES: \(error)"; return }

        do {
            challenges = try await service.fetchGroupChallenges(groupID: group.id)
        } catch is CancellationError { return
        } catch { errorMessage = "CHALLENGES: \(error)"; return }
    }

    func loadEligibleFriends() async {
        eligibleFriends = (try? await service.fetchFriendsNotInGroup(groupID: group.id)) ?? []
    }

    func inviteFriend(userID: UUID) async {
        do {
            try await service.inviteFriend(groupID: group.id, userID: userID)
            eligibleFriends.removeAll { $0.id == userID }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
