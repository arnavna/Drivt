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

    init(group: Group, userRole: GroupMemberRole) {
        self.group    = group
        self.userRole = userRole
    }

    func load() async {
        isLoading = true
        do {
            async let membersTask    = service.fetchGroupMembers(groupID: group.id)
            async let activitiesTask = service.fetchGroupActivities(groupID: group.id)
            async let challengesTask = service.fetchGroupChallenges(groupID: group.id)
            (members, activities, challenges) = try await (membersTask, activitiesTask, challengesTask)
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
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
