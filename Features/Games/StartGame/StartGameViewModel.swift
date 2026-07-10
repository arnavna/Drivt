import Foundation
import Combine

@MainActor
final class StartGameViewModel: ObservableObject {
    enum Step {
        case configure
        case invite
    }

    static let durationPresets = [1, 3, 7]

    @Published var step: Step = .configure

    @Published var title = "Spot Race"
    @Published var winCondition: GameWinCondition = .mostPointsByEndTime
    @Published var durationDays = 3
    @Published var targetCarMake: String?
    @Published var targetCarModel: String?

    @Published private(set) var friends: [Profile] = []
    @Published private(set) var groups: [PlayerGroup] = []
    @Published var selectedFriendIDs: Set<UUID> = []
    @Published var selectedGroupID: UUID?

    @Published private(set) var availableCarOptions: [(make: String, model: String)] = []

    @Published var isLoadingOptions = false
    @Published var isCreating = false
    @Published var errorMessage: String?

    private let gameService = GameService()
    private let friendService = FriendService()
    private let groupService = GroupService()
    private let carDefinitionService = CarDefinitionService()

    var canProceedToInvite: Bool {
        !title.trimmingCharacters(in: .whitespaces).isEmpty && configIsValid
    }

    private var configIsValid: Bool {
        switch winCondition {
        case .mostPointsByEndTime: return true
        case .firstToSpecificCar:  return targetCarMake != nil && targetCarModel != nil
        }
    }

    /// Gates the single Create button in the consolidated flow — both the
    /// config (title + win-condition target) and a chosen audience
    /// (friends or a group) must be valid at once, since there's no
    /// separate "Next" step to have already checked the former.
    var canCreate: Bool {
        canProceedToInvite && (!selectedFriendIDs.isEmpty || selectedGroupID != nil)
    }

    var targetCarLabel: String? {
        guard let targetCarMake, let targetCarModel else { return nil }
        return "\(targetCarMake) \(targetCarModel)"
    }

    func loadOptions() async {
        isLoadingOptions = true
        defer { isLoadingOptions = false }

        friends = (try? await friendService.fetchAcceptedFriends()) ?? []

        let fetchedGroups = (try? await groupService.fetchMyGroups()) ?? []
        groups = fetchedGroups.map { row in
            PlayerGroup(
                id: row.group.id,
                name: row.group.name,
                creatorID: row.group.ownerID,
                createdAt: row.group.createdAt
            )
        }

        availableCarOptions = (try? await carDefinitionService.fetchDistinctMakeModels()) ?? []
    }

    @discardableResult
    func createGame() async -> Game? {
        isCreating = true
        errorMessage = nil
        defer { isCreating = false }
        do {
            return try await gameService.createSpotRaceGame(
                title: title.trimmingCharacters(in: .whitespaces),
                winCondition: winCondition,
                durationDays: winCondition == .mostPointsByEndTime ? durationDays : nil,
                targetCarMake: winCondition == .firstToSpecificCar ? targetCarMake : nil,
                targetCarModel: winCondition == .firstToSpecificCar ? targetCarModel : nil,
                groupID: selectedGroupID,
                invitedFriendIDs: Array(selectedFriendIDs)
            )
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
}
