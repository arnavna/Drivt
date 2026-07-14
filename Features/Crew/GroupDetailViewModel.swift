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
    /// Flipped to `true` once `deleteGroup()` succeeds — the view observes
    /// this to pop itself, same pattern as `ActiveGameViewModel.didLeaveOrDeleteGame`.
    @Published private(set) var didDeleteGroup = false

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
        await runCatchingCancellation {
            async let membersTask    = service.fetchGroupMembers(groupID: group.id)
            async let activitiesTask = service.fetchGroupActivities(groupID: group.id)
            async let challengesTask = service.fetchGroupChallenges(groupID: group.id)

            // Members is the screen's primary content — a real failure
            // there still surfaces the error alert. Activities/challenges
            // are best-effort: a hiccup in either (a decode mismatch, a
            // transient network blip) shouldn't blank out members that
            // already loaded fine — each just falls back to its own
            // existing empty state instead of failing the whole screen.
            members = try await membersTask
            activities = (try? await activitiesTask) ?? []
            challenges = (try? await challengesTask) ?? []
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }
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

    /// Caller (the view) is expected to have already confirmed with the
    /// user — this doesn't ask again.
    func deleteGroup() async {
        do {
            try await service.deleteGroup(groupID: group.id)
            didDeleteGroup = true
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
