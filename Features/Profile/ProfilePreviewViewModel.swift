import Foundation
import Combine
import Auth
import Supabase

/// Backs `ProfilePreviewView`. Friends/groups counts are only meaningful
/// (and only cheap/RLS-safe) for the signed-in user's own profile — see
/// `isOwnProfile` — so they're left `nil` (and hidden by the view) when
/// previewing someone else.
@MainActor
final class ProfilePreviewViewModel: ObservableObject {
    let userID: UUID

    @Published private(set) var profile: Profile?
    @Published private(set) var spottedCount: Int?
    @Published private(set) var garageCount: Int?
    @Published private(set) var friendsCount: Int?
    @Published private(set) var groupsCount: Int?
    @Published private(set) var recentSpots: [Spot] = []
    @Published private(set) var isOwnProfile = false
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let userService = UserService()
    private let garageService = GarageService()
    private let groupService = GroupService()

    init(userID: UUID) {
        self.userID = userID
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            let myID = try? await supabase.auth.session.user.id
            let isOwn = myID == userID

            async let profileTask = userService.fetchProfile(id: userID)
            async let spottedTask = garageService.fetchSpotsCount(spotterID: userID)
            async let garageTask  = garageService.fetchCarsCount(ownerID: userID)
            async let recentTask  = garageService.fetchRecentSpots(spotterID: userID, limit: 5)

            let (fetchedProfile, spotted, garage, recent) = try await (
                profileTask, spottedTask, garageTask, recentTask
            )
            profile = fetchedProfile
            spottedCount = spotted
            garageCount = garage
            recentSpots = recent
            isOwnProfile = isOwn

            if isOwn {
                async let friendsTask = garageService.fetchFriendsCount()
                async let groupsTask  = groupService.fetchMyGroups()
                let (friends, groups) = try await (friendsTask, groupsTask)
                friendsCount = friends
                groupsCount = groups.count
            } else {
                friendsCount = nil
                groupsCount = nil
            }
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }
    }
}
