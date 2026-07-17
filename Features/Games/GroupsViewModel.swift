import Foundation
import Combine
import Supabase
import Nuke

// MARK: - Group display item (ViewModel-layer aggregate for GroupsSection)

struct GroupDisplayItem: Identifiable, Codable {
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

    /// Egress + layout guard for the appear/tab-switch path — same rationale
    /// as `GamesViewModel.lastFetchTime` / `GarageViewModel.lastFetchTime`.
    /// The Games tab's `.task` re-fires every time the tab is re-selected,
    /// but this `@StateObject` instance (and thus this timestamp) survives
    /// across switches. `loadIfStale()` (the appear path) skips the reload
    /// within `appearRefreshCooldown`, leaving the groups list untouched.
    /// Stamped by `performLoad` on every fetch, so the sheet `onDismiss`
    /// call sites (which call `load()` directly, ungated) also reset the
    /// clock. First appearance (`lastFetchTime == nil`) always loads.
    private var lastFetchTime: Date?
    private static let appearRefreshCooldown: TimeInterval = 5 * 60

    /// Warms Nuke's cache for group-invite and friend avatars — same
    /// purpose as `HomeViewModel.imagePrefetcher`.
    private let imagePrefetcher = ImagePrefetcher()

    init() {
        // Off the main thread and non-blocking — see `hydrateFromCache()`.
        Task { [weak self] in
            await self?.hydrateFromCache()
        }
    }

    /// Reads the last-saved `GroupsFeedSnapshot` (if any) — same stale-
    /// while-revalidate pattern as `HomeViewModel.hydrateFromCache()`.
    /// `loadIfStale()`/`load()` still run via `GamesView`'s `.task`
    /// immediately after (and may race ahead of this disk read) and
    /// overwrite this once the network call resolves.
    private func hydrateFromCache() async {
        guard let userID = try? await supabase.auth.session.user.id,
              let snapshot = await GroupsFeedSnapshot.load(userID: userID)
        else { return }
        // Never stomp a network load that already landed — see
        // `HomeViewModel.hydrateFromCache()`'s same guard.
        guard groups.isEmpty else { return }
        groups = snapshot.groups
        groupInvites = snapshot.groupInvites
        acceptedFriends = snapshot.acceptedFriends
        preheatImages()
    }

    /// Warms the image pipeline for every friend avatar currently loaded —
    /// called after both a cache hydration and a fresh `load()`. Group
    /// invites don't carry an inviter avatar URL (`GroupInvite.InviterProfile`
    /// is name-only), so there's nothing to preheat for those.
    private func preheatImages() {
        let urls = acceptedFriends.compactMap(\.avatarURL).compactMap(URL.init)
        imagePrefetcher.startPrefetching(with: urls)
    }

    /// Appear/tab-switch entry point (called by `GamesView`'s `.task`).
    /// Skips the reload on a quick tab round-trip within `appearRefreshCooldown`
    /// so the groups list stays untouched — see `lastFetchTime`. Every other
    /// call site calls `load()` directly instead, so those explicit triggers
    /// always reload.
    func loadIfStale() async {
        let withinCooldown = lastFetchTime.map { Date().timeIntervalSince($0) < Self.appearRefreshCooldown } ?? false
        guard !withinCooldown else { return }
        await load()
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
        // Stamped up front (like `GamesViewModel.performLoad`) so the appear
        // cooldown measures from when a fetch starts, and repeated failed
        // reloads can't hammer the backend — see `lastFetchTime`.
        lastFetchTime = Date()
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

            if let userID = try? await supabase.auth.session.user.id {
                GroupsFeedSnapshot(groups: groups, groupInvites: groupInvites, acceptedFriends: acceptedFriends)
                    .save(userID: userID)
            }
            preheatImages()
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
