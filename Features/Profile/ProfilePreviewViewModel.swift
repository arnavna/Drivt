import Foundation
import Combine
import Auth
import Supabase

/// Backs `ProfilePreviewView`. Groups is only meaningful (and only
/// cheap/RLS-safe) for the signed-in user's own profile — see
/// `isOwnProfile` — so it's left `nil` (and hidden by the view) when
/// previewing someone else. Friends is also shown for other users, but only
/// when `canViewDetails` — see `Services/UserService.swift`'s
/// `stats_private` column and the `20260707000000_stats_privacy` migration,
/// which opens up reading an accepted friendship row when either side has
/// public stats.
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
    @Published private(set) var statsPrivate = false
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let userService = UserService()
    private let garageService = GarageService()
    private let groupService = GroupService()
    private let friendService = FriendService()

    init(userID: UUID) {
        self.userID = userID
    }

    /// Whether the viewer may open detailed stat/garage/friends screens for
    /// this profile — always true for your own, otherwise only when the
    /// owner has left stats public.
    var canViewDetails: Bool {
        isOwnProfile || !statsPrivate
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            let myID = try? await supabase.auth.session.user.id
            let isOwn = myID == userID

            async let profileTask      = userService.fetchProfile(id: userID)
            async let statsPrivateTask = userService.fetchStatsPrivacy(id: userID)
            async let spottedTask      = garageService.fetchSpotsCount(spotterID: userID)
            async let garageTask       = garageService.fetchCarsCount(ownerID: userID)
            async let recentTask       = garageService.fetchRecentSpots(spotterID: userID, limit: 5)

            let (fetchedProfile, isPrivate, spotted, garage, recent) = try await (
                profileTask, statsPrivateTask, spottedTask, garageTask, recentTask
            )
            profile = fetchedProfile
            statsPrivate = isPrivate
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
            } else if !isPrivate {
                // Only queried when public — RLS would otherwise return an
                // incomplete, misleading subset rather than a clean zero.
                friendsCount = try await friendService.fetchFriends(userID: userID).count
                groupsCount = nil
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
