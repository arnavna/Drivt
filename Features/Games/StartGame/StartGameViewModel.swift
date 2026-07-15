import Foundation
import Combine

@MainActor
final class StartGameViewModel: ObservableObject {
    static let durationPresets = [1, 3, 7]

    /// Fixed, not user-editable, for now — see `StartGameFlowView`.
    let title = "Spot Race"

    @Published var winCondition: GameWinCondition = .mostPointsByEndTime
    /// Only meaningful for `.mostPointsByEndTime` — see `GameRepeatPolicy`.
    /// Standard by default; the Mode picker only shows for that win
    /// condition (see `StartGameFlowView`).
    @Published var repeatPolicy: GameRepeatPolicy = .perUser
    @Published var durationDays = 3
    @Published var targetRarityTier: RarityTier?

    /// Accepted friends — used only as the picker inside the "Invite
    /// Friends & Create Group" flow (`CreateGroupView`), not for a direct
    /// friends-only game invite; games are always played through a group.
    @Published private(set) var friends: [Profile] = []
    /// The signed-in user's groups, most-recently-used-in-a-game first,
    /// capped to 3 — see `loadOptions`.
    @Published private(set) var groups: [PlayerGroup] = []
    @Published var selectedGroupID: UUID?

    @Published var isLoadingOptions = false
    @Published var isCreating = false
    @Published var errorMessage: String?

    private let gameService = GameService()
    private let friendService = FriendService()
    private let groupService = GroupService()

    var configIsValid: Bool {
        switch winCondition {
        case .mostPointsByEndTime:   return true
        case .firstToSpecificRarity: return targetRarityTier != nil
        }
    }

    var canCreate: Bool {
        configIsValid && selectedGroupID != nil
    }

    func loadOptions() async {
        isLoadingOptions = true
        defer { isLoadingOptions = false }

        friends = (try? await friendService.fetchAcceptedFriends()) ?? []

        let fetchedGroups = (try? await groupService.fetchMyGroups()) ?? []
        let allGroups = fetchedGroups.map { row in
            PlayerGroup(
                id: row.group.id,
                name: row.group.name,
                creatorID: row.group.ownerID,
                createdAt: row.group.createdAt,
                memberCount: row.memberCount
            )
        }
        let recencyByGroupID = (try? await gameService.fetchMostRecentGameDates(forGroupIDs: allGroups.map(\.id))) ?? [:]
        groups = Self.topRecentGroups(allGroups, recencyByGroupID: recencyByGroupID)
    }

    /// Sorts by most-recent game usage (falling back to the group's own
    /// `createdAt` for a group never used in a game yet), capped to 3 — the
    /// "Who's Playing" list only ever shows the top 3, per product decision.
    private static func topRecentGroups(_ groups: [PlayerGroup], recencyByGroupID: [UUID: Date]) -> [PlayerGroup] {
        Array(
            groups
                .sorted { (recencyByGroupID[$0.id] ?? $0.createdAt) > (recencyByGroupID[$1.id] ?? $1.createdAt) }
                .prefix(3)
        )
    }

    /// Creates a real group (with pending friend invites) from the "Invite
    /// Friends & Create Group" action, then immediately selects it —
    /// mirrors `GroupsViewModel.createGroup`, but returns enough to update
    /// this screen's own `groups`/`selectedGroupID` without a full reload.
    func createGroupAndSelect(name: String, inviteFriendIDs: [UUID]) async {
        do {
            let group = try await groupService.createGroup(name: name)
            for friendID in inviteFriendIDs {
                // Best-effort per invitee — one bad id shouldn't fail group creation.
                try? await groupService.inviteFriend(groupID: group.id, userID: friendID)
            }
            // Just the creator so far — invited friends are `pending` until
            // they accept (see `GroupService.inviteFriend`/`acceptGroupInvite`).
            let newGroup = PlayerGroup(
                id: group.id, name: group.name, creatorID: group.ownerID, createdAt: group.createdAt,
                memberCount: 1
            )
            groups = Array(([newGroup] + groups.filter { $0.id != newGroup.id }).prefix(3))
            selectedGroupID = newGroup.id
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    @discardableResult
    func createGame() async -> Game? {
        isCreating = true
        errorMessage = nil
        defer { isCreating = false }
        do {
            return try await gameService.createSpotRaceGame(
                title: title,
                winCondition: winCondition,
                repeatPolicy: winCondition == .mostPointsByEndTime ? repeatPolicy : .perUser,
                durationDays: winCondition == .mostPointsByEndTime ? durationDays : nil,
                targetRarityTier: winCondition == .firstToSpecificRarity ? targetRarityTier : nil,
                groupID: selectedGroupID
            )
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}
