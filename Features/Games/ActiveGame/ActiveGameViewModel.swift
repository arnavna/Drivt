import Foundation
import Combine
import Supabase
import Nuke

enum GameLoadError: LocalizedError {
    case gameNotFound

    var errorDescription: String? {
        "This game no longer exists. It may have been deleted."
    }
}

@MainActor
final class ActiveGameViewModel: ObservableObject {
    let gameID: UUID

    @Published private(set) var details: GameDetails?
    @Published private(set) var currentUserID: UUID?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published private(set) var isJoining = false
    @Published private(set) var isLeavingOrDeleting = false
    /// Flipped to `true` once a delete/leave call succeeds — the view
    /// observes this to pop itself, since the game record (or this
    /// user's participant row) is gone and there's nothing left to show.
    @Published private(set) var didLeaveOrDeleteGame = false
    /// Keyed by `car_spots.id` → its `car_spotted` activity row id — same
    /// purpose and same fallback-to-spot-id-on-miss reasoning as
    /// `GarageViewModel.activityIDsBySpot`. "Recent qualifying spots"
    /// rows need this to open a real, commentable detail sheet — comments
    /// key off `activities.id`, not the game entry or spot id, and using
    /// either of those directly would silently show zero comments and
    /// fail to post new ones (the foreign key requires a real activity).
    @Published private(set) var activityIDsBySpot: [UUID: UUID] = [:]
    /// Every scoring event in this game, oldest first — feeds
    /// `GameSparklineSection`. Deliberately fetched fresh in `load()` only,
    /// not persisted in `GameDetailsSnapshot` alongside the rest of
    /// `details` — this is a supplementary visualization, not core
    /// functionality, so a briefly-empty sparkline before `load()` resolves
    /// (no stale offline copy) is an acceptable tradeoff for not growing
    /// the cached snapshot.
    @Published private(set) var pointsHistory: [GamePointsHistoryEntry] = []

    private let gameService = GameService()
    private let activityService = ActivityService()

    /// Warms Nuke's cache for participant/leaderboard avatars and
    /// qualifying-spot photos — same purpose as `HomeViewModel.imagePrefetcher`.
    private let imagePrefetcher = ImagePrefetcher()

    init(gameID: UUID) {
        self.gameID = gameID
        // Off the main thread and non-blocking — see `hydrateFromCache()`.
        Task { [weak self] in
            await self?.hydrateFromCache()
        }
    }

    /// Reads the last-saved `GameDetailsSnapshot` for this `gameID` (if
    /// any) — same stale-while-revalidate pattern as
    /// `HomeViewModel.hydrateFromCache()`. `ActiveGameView`'s `.task` calls
    /// `load()` immediately after and may race ahead of this disk read; the
    /// `details == nil` guard makes that safe either way.
    private func hydrateFromCache() async {
        guard let snapshot = await GameDetailsSnapshot.load(gameID: gameID), details == nil else { return }
        details = GameDetails(
            game: snapshot.game,
            leaderboard: snapshot.leaderboard,
            participants: snapshot.participants,
            recentSpots: snapshot.recentSpots
        )
        activityIDsBySpot = snapshot.activityIDsBySpot
        preheatImages()
    }

    /// Warms the image pipeline for every participant/leaderboard avatar
    /// and qualifying-spot photo currently loaded — called after both a
    /// cache hydration and a fresh `load()`.
    private func preheatImages() {
        guard let details else { return }
        let avatarURLs = details.leaderboard.compactMap(\.avatarURL) + details.participants.compactMap(\.profile.avatarURL)
        let spotURLs = details.recentSpots.compactMap(\.imageURL)
        imagePrefetcher.startPrefetching(with: (avatarURLs + spotURLs).compactMap(URL.init))
    }

    func load() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            currentUserID = try? await supabase.auth.session.user.id
            do {
                details = try await gameService.fetchGameDetails(gameID: gameID)
            } catch let error as PostgrestError where error.code == "PGRST116" {
                // `.single()` on a game that's been deleted (e.g. the owner
                // deleted it between the invite being sent and the invitee
                // opening/accepting it) surfaces as PostgREST's raw "no rows
                // returned" — swap in a message that actually explains what
                // happened instead of a JSON-shaped error string.
                throw GameLoadError.gameNotFound
            }
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }

        // Best-effort, same reasoning as Garage's own version of this
        // fetch — a hiccup here just leaves activityIDsBySpot empty, and
        // the detail sheet falls back to the spot's own id (comments show
        // 0 / can't post) rather than blocking the rest of the page.
        // Only the first 5 — matches recentSpotsSection's own display cap
        // (ActiveGameView.swift), no reason to resolve activity ids for
        // spots that never render a row at all.
        let visibleSpots = details?.recentSpots.prefix(5) ?? []
        if !visibleSpots.isEmpty {
            activityIDsBySpot = (try? await activityService.fetchActivityIDs(
                forSpotIDs: visibleSpots.map(\.spotID)
            )) ?? [:]
        }

        // Best-effort, same reasoning as the activity-id lookup above — a
        // hiccup here just leaves the sparkline showing its "keep spotting"
        // placeholder rather than blocking the rest of the page.
        pointsHistory = (try? await gameService.fetchGamePointsHistory(gameID: gameID)) ?? []

        if let details {
            GameDetailsSnapshot(
                game: details.game,
                leaderboard: details.leaderboard,
                participants: details.participants,
                recentSpots: details.recentSpots,
                activityIDsBySpot: activityIDsBySpot
            ).save(gameID: gameID)
        }
        preheatImages()
    }

    var myParticipant: GameParticipantProfile? {
        guard let currentUserID else { return nil }
        return details?.participants.first { $0.participant.userID == currentUserID }
    }

    /// Shown as a "Join game" banner — invited but hasn't joined yet.
    var needsToJoin: Bool {
        myParticipant?.participant.status == .invited
    }

    var myLeaderboardEntry: GameLeaderboardEntry? {
        guard let currentUserID else { return nil }
        return details?.leaderboard.first { $0.userID == currentUserID }
    }

    /// Drives the bottom action button's label/behavior — the creator
    /// deletes the whole game, everyone else just leaves it.
    var isOwner: Bool {
        guard let currentUserID, let details else { return false }
        return details.game.creatorID == currentUserID
    }

    func join() async {
        isJoining = true
        defer { isJoining = false }
        do {
            try await gameService.joinGame(gameID: gameID)
            await load()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteGame() async {
        isLeavingOrDeleting = true
        defer { isLeavingOrDeleting = false }
        do {
            try await gameService.deleteGame(gameID: gameID)
            didLeaveOrDeleteGame = true
            GameDetailsSnapshot.clear(gameID: gameID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func leaveGame() async {
        isLeavingOrDeleting = true
        defer { isLeavingOrDeleting = false }
        do {
            try await gameService.leaveGame(gameID: gameID)
            didLeaveOrDeleteGame = true
            GameDetailsSnapshot.clear(gameID: gameID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
