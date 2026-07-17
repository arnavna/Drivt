import Foundation
import MapKit
import Combine
import Auth
import Supabase
import Nuke

// MARK: - Pin model

struct MapActivityPin: Identifiable {
    /// Same id as `spotActivity.id` — the `activities` row id, not
    /// `car_spots.id` (see `spotActivity.spotID` for that one).
    let id: UUID
    let coordinate: CLLocationCoordinate2D
    let isCurrentUser: Bool
    /// The full spot post backing this pin — reused as-is by
    /// `ActivityCarSpotCard` in Detail Mode when the pin is tapped into
    /// `.postDetail`, the same model Home's feed cards render. Its own
    /// `spot.carDefinition` (rarity/year/top-speed) is what drives
    /// `SpotStatsView` there, so this pin doesn't need to carry those
    /// separately.
    let spotActivity: SpotActivity
    var likeSummary: SpotLikeSummary
    var commentCount: Int

    var actorID: UUID { spotActivity.actorID }
    var actorName: String { spotActivity.personName }
    var avatarURL: String? { spotActivity.avatarURL }
    /// `fetchMapActivities` only ever returns `car_spotted` rows, so this is
    /// always `.carSpotted` — kept as a field (not hardcoded per call site)
    /// so `ActivityMapPin`'s badge stays driven by the same `ActivityType`
    /// switch every other activity type uses.
    var activityType: ActivityType { .carSpotted }
    var activityDescription: String { spotActivity.displayTitle }
    var locationLabel: String? { spotActivity.spot.locationLabel }
    var timeAgo: String { spotActivity.timeAgo }
    var imageURL: String? { spotActivity.spot.imageURL }
}

// MARK: - Map pin marker (lightweight, drives the map layer)

/// What actually gets rendered on the map — built from `ActivityService.
/// fetchMapPins`'s minimal `MapPinEntry` rows, not the full `MapActivityPin`
/// model. Deliberately carries no spot/media data: just enough to place and
/// badge a pin (`avatarURL`/`displayName` are the two pieces of "user" data
/// kept, by product decision — car-spotting is social, and a face or
/// initials on the map matters more than the egress of two extra string
/// columns). Full card content for a given pin is fetched on demand only
/// once the user taps it — see `MapActivityViewModel.loadClusterDetails(ids:)`.
struct MapPinMarker: Identifiable {
    let id: UUID
    let actorID: UUID
    let coordinate: CLLocationCoordinate2D
    let activityType: ActivityType
    let avatarURL: String?
    /// Used only for the initials fallback when `avatarURL` is nil or fails
    /// to load — see `initials`/`ActivityMapPin.initialsView`.
    let displayName: String?
    let isCurrentUser: Bool

    /// Up to two letters from `displayName` — "Suian Poudel" → "SP",
    /// "Arnav" → "A". Always returns something renderable ("?" if there's no
    /// usable name at all), so `ActivityMapPin` never needs a separate
    /// generic-icon fallback path.
    var initials: String {
        guard let name = displayName, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return "?"
        }
        let components = name.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }
        let first = components.first?.first.map(String.init) ?? ""
        let last = components.count > 1 ? components.last?.first.map(String.init) ?? "" : ""
        let result = (first + last).uppercased()
        return result.isEmpty ? "?" : result
    }
}

// MARK: - Map item (data-driven clustering)

/// Replaces MapKit's native `clusteringIdentifier`-based clustering, which
/// proved unreliable with our custom (non-marker) annotation views — pins
/// would fragment on zoom and never reliably recombine. `visibleItems` is
/// recomputed from scratch on every camera settle, so grouping always
/// reflects the current viewport instead of depending on MapKit's internal
/// cluster-tree state.
enum MapItem: Identifiable {
    case single(MapPinMarker)
    case cluster(id: String, count: Int, coordinate: CLLocationCoordinate2D, markers: [MapPinMarker])

    var id: String {
        switch self {
        case .single(let marker): return marker.id.uuidString
        case .cluster(let id, _, _, _): return id
        }
    }

    var coordinate: CLLocationCoordinate2D {
        switch self {
        case .single(let marker): return marker.coordinate
        case .cluster(_, _, let coordinate, _): return coordinate
        }
    }
}

// MARK: - ViewModel

@MainActor
final class MapActivityViewModel: ObservableObject {
    /// Full-metadata activities backing the drawer's default (unfiltered)
    /// list — paged `ActivityService.mapActivityPageSize` (5) at a time via
    /// `loadMoreMapActivities()`. Deliberately decoupled from the map's own
    /// pins (`mapMarkers`): the drawer feed no longer drives what's plotted
    /// on the map, so paging it further never needs to touch clustering.
    @Published var feedActivities: [MapActivityPin] = []
    /// Every pin the map itself renders, for the full 7-day window, fetched
    /// via the lightweight `ActivityService.fetchMapPins` — see
    /// `MapPinMarker`'s doc for why this can safely be un-paginated.
    @Published var mapMarkers: [MapPinMarker] = []
    /// Full card metadata fetched on demand for pins the user has actually
    /// opened (a cluster tap, or a single pin's card) — keyed by activity id
    /// so repeat taps on an already-opened cluster/pin don't refetch. See
    /// `loadClusterDetails(ids:)`.
    @Published var clusterDetailPins: [UUID: MapActivityPin] = [:]
    @Published var isLoadingClusterDetails = false
    /// Starts `true` (not `false`) — `load()` itself doesn't flip this on
    /// until `loadFeedActivities` runs, several awaits (current user,
    /// profile, actor ids) into `load()`. If this started `false`, the
    /// drawer would render with `isLoading == false` and `feedActivities`
    /// still empty for that whole stretch, which is exactly the window
    /// that let the "No friends yet" empty state flash before the fetch
    /// had a chance to register. See also `hasFetchedOnce`.
    @Published var isLoading = true
    /// True once `loadFeedActivities` has completed at least one full
    /// pass (success or failure), regardless of `isLoading`'s current
    /// value. Belt-and-suspenders alongside `isLoading` starting `true`:
    /// even if some future code path read `feedActivities` before
    /// `isLoading` got set, gating the empty state on this too means it
    /// can never show before a fetch has genuinely run once.
    @Published private(set) var hasFetchedOnce = false
    @Published var errorMessage: String?
    @Published var locationSharingEnabled = false
    @Published var locationPermissionDenied = false
    /// The region the map should frame on first appearance — the user's
    /// (vague) current location if available, else a bounding box around
    /// `mapMarkers`, else `fallbackRegion`. Computed once per `load()`; nil
    /// until then so the map bridge knows not to move the camera yet.
    @Published var initialRegion: MKCoordinateRegion?
    /// Grouped/single items for whatever the map's camera currently frames —
    /// see `updateVisibleItems(region:)`.
    @Published var visibleItems: [MapItem] = []
    @Published var isLoadingMore = false

    /// True as long as the most recently loaded page came back full — see
    /// `HomeViewModel.hasMorePages` for the same pattern. Reset implicitly on
    /// every fresh `load()`.
    @Published private(set) var hasMorePages = true

    /// Next page to fetch — `0`-indexed, matching
    /// `ActivityService.fetchMapActivities(actorIDs:page:)`.
    private var nextPage = 0

    /// Accepted-friend + self actor ids resolved once per `load()` — reused
    /// by `loadMoreMapActivities()` so paging through later pages doesn't
    /// re-run the friendship queries on every "load more".
    private var mapActivityActorIDs: [UUID] = []

    /// Egress + layout guard for the appear/tab-switch path — same rationale
    /// as `HomeViewModel.lastFetchTime`. `load()` re-fires every time the Map
    /// tab is re-selected (`.task` re-runs), but this `@StateObject` instance
    /// (and thus this timestamp) survives across switches. A quick tab
    /// round-trip within `appearRefreshCooldown` skips the reload entirely,
    /// leaving `mapMarkers`, `feedActivities`, `visibleItems`, the loaded
    /// pages, and the map camera untouched. First appearance
    /// (`lastFetchTime == nil`) always loads. There's no pull-to-refresh
    /// gesture on the map, so `load()` is the only path this gates.
    private var lastFetchTime: Date?
    private static let appearRefreshCooldown: TimeInterval = 5 * 60

    /// Warms Nuke's cache for pin/drawer avatars and spot photos — same
    /// purpose as `HomeViewModel.imagePrefetcher`.
    private let imagePrefetcher = ImagePrefetcher()

    init() {
        // Off the main thread and non-blocking — see `hydrateFromCache()`.
        Task { [weak self] in
            await self?.hydrateFromCache()
        }
    }

    /// Reads the last-saved `MapPinsSnapshot` (25 most recent pins) and
    /// `MapDrawerSnapshot` (page 0, 5 items) — same stale-while-revalidate
    /// pattern as `HomeViewModel.hydrateFromCache()`. `load()` (via
    /// `CrewView`'s `.task`) may race ahead of these disk reads and finish
    /// first; each snapshot only applies if its corresponding state is still
    /// empty, so a faster network load always wins.
    ///
    /// Also seeds `initialRegion` from the cached pins' bounding box (rather
    /// than leaving it nil for `load()`'s location-based computation) so
    /// `CrewMapView`'s full-screen warmup spinner — gated on
    /// `initialRegion == nil` — clears immediately instead of blanking the
    /// pins this just painted; `load()`'s own region computation only runs
    /// when `initialRegion` is still nil, so a real location/pin update
    /// still reframes the camera once that resolves.
    private func hydrateFromCache() async {
        guard let userID = try? await supabase.auth.session.user.id else { return }

        if let pinsSnapshot = await MapPinsSnapshot.load(userID: userID), mapMarkers.isEmpty {
            mapMarkers = pinsSnapshot.pins.map { $0.toMarker() }
            if initialRegion == nil, let bounding = Self.boundingRegion(for: mapMarkers) {
                initialRegion = bounding
                updateVisibleItems(region: bounding)
            }
            isLoading = false
            hasFetchedOnce = true
        }

        if let drawerSnapshot = await MapDrawerSnapshot.load(userID: userID), feedActivities.isEmpty {
            feedActivities = drawerSnapshot.pins.map { $0.toPin() }
        }

        preheatImages()
    }

    /// Warms the image pipeline for every pin avatar and drawer spot photo/
    /// avatar currently loaded — called after both a cache hydration and a
    /// fresh `loadMapPins()`/`loadFeedActivities()`.
    private func preheatImages() {
        let pinURLs = mapMarkers.compactMap(\.avatarURL)
        let drawerURLs = feedActivities.flatMap { [$0.spotActivity.spot.imageURL, $0.avatarURL] }.compactMap { $0 }
        let urls = (pinURLs + drawerURLs).compactMap(URL.init)
        imagePrefetcher.startPrefetching(with: urls)
    }

    private let activityService = ActivityService()
    private let userService = UserService()
    private let locationService = LocationService()
    private let spotLikeService = SpotLikeService()
    private let commentService = CommentService()
    private var currentUserID: UUID?
    /// The signed-in user's own display name, fetched once in `load()` so
    /// `loadFeedActivities()` can label the user's own pins with their real
    /// initials instead of the generic "You" placeholder.
    private var currentUserDisplayName: String?

    /// Generic last-resort center (Olney, MD) used only when there are no
    /// pins AND the user's location can't be determined.
    static let fallbackRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 39.15, longitude: -77.2),
        span: MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)
    )

    func load() async {
        // Skip the auto-refresh on a quick tab switch back — keeps pins, the
        // drawer list, and the map camera untouched. First appearance always
        // loads. See `lastFetchTime`.
        let withinCooldown = lastFetchTime.map { Date().timeIntervalSince($0) < Self.appearRefreshCooldown } ?? false
        if withinCooldown { return }
        lastFetchTime = Date()

        currentUserID = try? await supabase.auth.session.user.id
        if let profile = try? await userService.fetchProfile() {
            currentUserDisplayName = profile.displayName ?? profile.username
        }
        if let enabled = try? await userService.fetchLocationSharing() {
            locationSharingEnabled = enabled
        }

        // Resolved once, shared by both the lightweight map-pin fetch and the
        // full-metadata feed fetch — each used to re-run this friendship
        // query independently.
        let actorIDs = (try? await activityService.fetchMapActivityActorIDs()) ?? []
        mapActivityActorIDs = actorIDs

        async let markersLoad: Void = loadMapPins(actorIDs: actorIDs)
        async let feedLoad: Void = loadFeedActivities(actorIDs: actorIDs)
        _ = await (markersLoad, feedLoad)

        if initialRegion == nil {
            initialRegion = await computeInitialRegion()
        }
        if let initialRegion {
            updateVisibleItems(region: initialRegion)
        }
    }

    /// Data-driven clustering: buckets `mapMarkers` currently within `region`
    /// into a coordinate grid sized proportionally to the visible span (so
    /// grouping naturally gets coarser as the user zooms out), then collapses
    /// each bucket into a `.single` or `.cluster` item. Call this whenever
    /// the map's camera settles — see `CrewMapView`'s `.onMapCameraChange`.
    func updateVisibleItems(region: MKCoordinateRegion) {
        // Padded past the strict viewport so pins just outside it don't pop
        // in/out abruptly while panning.
        let latPad = region.span.latitudeDelta * 0.6
        let lngPad = region.span.longitudeDelta * 0.6
        let visible = mapMarkers.filter { marker in
            abs(marker.coordinate.latitude - region.center.latitude) <= latPad &&
            abs(marker.coordinate.longitude - region.center.longitude) <= lngPad
        }

        let cellSize = max(region.span.latitudeDelta / 12, 0.001)
        var buckets: [String: [MapPinMarker]] = [:]
        for marker in visible {
            let latBucket = (marker.coordinate.latitude / cellSize).rounded(.down)
            let lngBucket = (marker.coordinate.longitude / cellSize).rounded(.down)
            buckets["\(latBucket)_\(lngBucket)", default: []].append(marker)
        }

        visibleItems = buckets.map { _, groupMarkers in
            guard groupMarkers.count > 1 else { return .single(groupMarkers[0]) }
            let avgLat = groupMarkers.map(\.coordinate.latitude).reduce(0, +) / Double(groupMarkers.count)
            let avgLng = groupMarkers.map(\.coordinate.longitude).reduce(0, +) / Double(groupMarkers.count)
            // Derived from the cluster's *membership*, not the grid-bucket
            // key — the bucket key depends on `cellSize`, which is a
            // function of `region.span`, so it shifts on nearly every camera
            // settle even when the same pins are still grouped together.
            // That made SwiftUI treat the cluster as a brand-new view on
            // every settle (tearing down the old annotation, including any
            // in-flight tap gesture on it), which is what caused cluster
            // taps to intermittently register as no-ops. Keying off the
            // sorted member IDs keeps the identity stable across settles as
            // long as the same pins are grouped, and only changes when the
            // grouping itself actually changes.
            let memberKey = groupMarkers.map(\.id.uuidString).sorted().joined(separator: "-")
            return .cluster(
                id: "cluster-\(memberKey)",
                count: groupMarkers.count,
                coordinate: CLLocationCoordinate2D(latitude: avgLat, longitude: avgLng),
                markers: groupMarkers
            )
        }
    }

    /// A bounding region around every pin, padded so none sit flush against
    /// the map edge, with a minimum span so a single (or tightly clustered)
    /// pin doesn't zoom in absurdly close.
    private static func boundingRegion(for markers: [MapPinMarker]) -> MKCoordinateRegion? {
        guard !markers.isEmpty else { return nil }

        let lats = markers.map(\.coordinate.latitude)
        let lngs = markers.map(\.coordinate.longitude)
        guard let minLat = lats.min(), let maxLat = lats.max(),
              let minLng = lngs.min(), let maxLng = lngs.max() else { return nil }

        let paddingFactor = 1.4
        let minSpan = 0.05
        let latDelta = max((maxLat - minLat) * paddingFactor, minSpan)
        let lngDelta = max((maxLng - minLng) * paddingFactor, minSpan)

        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLng + maxLng) / 2),
            span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lngDelta)
        )
    }

    /// Re-tap-Map-tab entry point (see `CrewMapView`'s
    /// `router.mapTabResetTrigger` handler) — a fresh live-location fetch,
    /// not the possibly-stale `initialRegion` computed once at load. Falls
    /// back exactly like `computeInitialRegion()` (bounding box of pins,
    /// then `fallbackRegion`) if a live fix isn't available.
    func regionForCurrentLocation() async -> MKCoordinateRegion {
        await computeInitialRegion()
    }

    private func computeInitialRegion() async -> MKCoordinateRegion {
        let vague = await locationService.currentVagueLocation()
        if let lat = vague.latitude, let lng = vague.longitude {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                latitudinalMeters: 20_000,
                longitudinalMeters: 20_000
            )
        }

        if let bounding = Self.boundingRegion(for: mapMarkers) {
            return bounding
        }

        return Self.fallbackRegion
    }

    func toggleLocationSharing(_ enabled: Bool) async {
        if enabled {
            let status = await locationService.requestPermissionIfNeeded()
            guard status == .authorizedWhenInUse || status == .authorizedAlways else {
                locationPermissionDenied = true
                return
            }
            locationPermissionDenied = false
        }

        locationSharingEnabled = enabled
        do {
            try await userService.updateLocationSharing(enabled: enabled)
        } catch {
            locationSharingEnabled = !enabled
            errorMessage = error.localizedDescription
        }
    }

    /// Maps raw `MapActivityEntry` rows (already privacy/coordinate-filtered
    /// by `ActivityService.fetchMapActivities`) into the pin-building tuple
    /// `loadFeedActivities()`/`loadMoreMapActivities()`/`loadClusterDetails(ids:)`
    /// all turn into `MapActivityPin`s.
    private func buildPinComponents(from entries: [MapActivityEntry]) -> [(id: UUID, coordinate: CLLocationCoordinate2D, isOwn: Bool, spotActivity: SpotActivity)] {
        let meID = currentUserID
        return entries.compactMap { entry in
            guard
                let spotSummary = entry.spot,
                let lat  = spotSummary.latitude,
                let lng  = spotSummary.longitude
            else { return nil }

            let isOwn = meID != nil && entry.actorID == meID
            let name  = isOwn ? (currentUserDisplayName ?? "You") : (entry.actor?.name ?? "Friend")

            let spot = Spot(
                id: spotSummary.id,
                spotterID: entry.actorID,
                make: spotSummary.make,
                model: spotSummary.model,
                year: spotSummary.year,
                imageURL: spotSummary.imageURL,
                latitude: lat,
                longitude: lng,
                locationLabel: spotSummary.locationLabel,
                note: spotSummary.note,
                spottedAt: spotSummary.spottedAt,
                carDefinition: spotSummary.carDefinition
            )
            let spotActivity = SpotActivity(
                id: entry.id,
                spot: spot,
                actorID: entry.actorID,
                personName: name,
                avatarURL: entry.actor?.avatarURL,
                timeAgo: entry.createdAt.mapRelativeLabel()
            )
            return (entry.id, CLLocationCoordinate2D(latitude: lat, longitude: lng), isOwn, spotActivity)
        }
    }

    /// Fills `mapMarkers` with the full 7-day window in one un-paginated,
    /// lightweight call — this is what the map layer actually renders/
    /// clusters. Independent of `feedActivities`'s paging.
    private func loadMapPins(actorIDs: [UUID]) async {
        await runCatchingCancellation {
            let entries = try await activityService.fetchMapPins(actorIDs: actorIDs)
            let meID = currentUserID
            mapMarkers = entries.compactMap { entry -> MapPinMarker? in
                guard let lat = entry.spot?.latitude, let lng = entry.spot?.longitude else { return nil }
                return MapPinMarker(
                    id: entry.id,
                    actorID: entry.actorID,
                    coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                    activityType: entry.type,
                    avatarURL: entry.actor?.avatarURL,
                    displayName: entry.actor?.name,
                    isCurrentUser: meID != nil && entry.actorID == meID
                )
            }
            if let userID = currentUserID {
                // Newest-first (see `ActivityService.fetchMapPins`'s
                // `order("created_at", ascending: false)`), so `prefix`
                // keeps the most recent — see `MapPinsSnapshot.cachedPinCount`.
                let cached = mapMarkers.prefix(MapPinsSnapshot.cachedPinCount).map(MapPinsSnapshot.CachedPin.init)
                MapPinsSnapshot(pins: Array(cached)).save(userID: userID)
            }
            preheatImages()
        } onError: { message in
            self.errorMessage = message
        }
    }

    /// Fills `feedActivities` with page 0 of the full-metadata drawer feed —
    /// unrelated to what the map itself plots (see `loadMapPins`).
    private func loadFeedActivities(actorIDs: [UUID]) async {
        isLoading = true
        defer {
            isLoading = false
            hasFetchedOnce = true
        }
        await runCatchingCancellation {
            let page = try await activityService.fetchMapActivities(actorIDs: actorIDs, page: 0)
            let built = buildPinComponents(from: page.entries)

            // Best-effort — same reasoning as `HomeViewModel.performLoadHomeFeed`:
            // a like/comment-count hiccup shouldn't fail the whole feed load,
            // pins just start at an untouched 0/unliked state until the next
            // load (still fully tappable — see `toggleLike`).
            let spotIDs = built.map { $0.spotActivity.spotID }
            let activityIDs = built.map { $0.spotActivity.id }
            async let likesTask: [UUID: SpotLikeSummary] = (try? await spotLikeService.fetchLikeSummaries(spotIDs: spotIDs)) ?? [:]
            async let countsTask: [UUID: Int] = (try? await commentService.fetchCommentCounts(activityIDs: activityIDs)) ?? [:]
            let (likeSummaries, commentCounts) = await (likesTask, countsTask)

            feedActivities = built.map { item in
                MapActivityPin(
                    id: item.id,
                    coordinate: item.coordinate,
                    isCurrentUser: item.isOwn,
                    spotActivity: item.spotActivity,
                    likeSummary: likeSummaries[item.spotActivity.spotID] ?? SpotLikeSummary(count: 0, likedByMe: false),
                    commentCount: commentCounts[item.spotActivity.id] ?? 0
                )
            }
            nextPage = 1
            hasMorePages = page.hasMorePages
            errorMessage = nil

            if let userID = currentUserID {
                MapDrawerSnapshot(pins: feedActivities.map(MapDrawerSnapshot.CachedPin.init)).save(userID: userID)
            }
            preheatImages()
        } onError: { message in
            self.errorMessage = message
        }
    }

    /// Fetches the next page (`ActivityService.mapActivityPageSize` raw rows)
    /// and appends the resulting pins — called from the drawer's trailing
    /// loader row while browsing the full feed. Purely additive to
    /// `feedActivities`; the map's own pins/clustering (`mapMarkers`,
    /// `visibleItems`) are unaffected, since feed paging no longer drives
    /// what's plotted on the map.
    func loadMoreMapActivities() async {
        guard hasMorePages, !isLoadingMore, !isLoading, nextPage > 0 else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        do {
            let page = try await activityService.fetchMapActivities(actorIDs: mapActivityActorIDs, page: nextPage)
            let built = buildPinComponents(from: page.entries)
            nextPage += 1
            hasMorePages = page.hasMorePages
            guard !built.isEmpty else { return }

            let spotIDs = built.map { $0.spotActivity.spotID }
            let activityIDs = built.map { $0.spotActivity.id }
            let newLikes = (try? await spotLikeService.fetchLikeSummaries(spotIDs: spotIDs)) ?? [:]
            let newCounts = (try? await commentService.fetchCommentCounts(activityIDs: activityIDs)) ?? [:]

            let newPins = built.map { item in
                MapActivityPin(
                    id: item.id,
                    coordinate: item.coordinate,
                    isCurrentUser: item.isOwn,
                    spotActivity: item.spotActivity,
                    likeSummary: newLikes[item.spotActivity.spotID] ?? SpotLikeSummary(count: 0, likedByMe: false),
                    commentCount: newCounts[item.spotActivity.id] ?? 0
                )
            }
            feedActivities.append(contentsOf: newPins)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Cluster / pin on-demand detail

    /// Fetches full card metadata (name, avatar, spot photo, note, rarity,
    /// likes, comments) for a set of activity ids the user just tapped into —
    /// a cluster badge's members. Results are cached in `clusterDetailPins`
    /// keyed by id, so re-tapping an already-opened cluster (or a pin whose
    /// detail was already fetched via another cluster) costs nothing.
    func loadClusterDetails(ids: [UUID]) async {
        let missing = ids.filter { clusterDetailPins[$0] == nil }
        guard !missing.isEmpty else { return }
        isLoadingClusterDetails = true
        defer { isLoadingClusterDetails = false }
        do {
            let entries = try await activityService.fetchMapActivities(activityIDs: missing)
            let built = buildPinComponents(from: entries)
            guard !built.isEmpty else { return }

            let spotIDs = built.map { $0.spotActivity.spotID }
            let activityIDs = built.map { $0.spotActivity.id }
            let likes = (try? await spotLikeService.fetchLikeSummaries(spotIDs: spotIDs)) ?? [:]
            let counts = (try? await commentService.fetchCommentCounts(activityIDs: activityIDs)) ?? [:]

            for item in built {
                clusterDetailPins[item.id] = MapActivityPin(
                    id: item.id,
                    coordinate: item.coordinate,
                    isCurrentUser: item.isOwn,
                    spotActivity: item.spotActivity,
                    likeSummary: likes[item.spotActivity.spotID] ?? SpotLikeSummary(count: 0, likedByMe: false),
                    commentCount: counts[item.spotActivity.id] ?? 0
                )
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Unified lookup for a full-metadata pin regardless of where it was
    /// loaded from — the paged feed, or an on-demand cluster/pin detail
    /// fetch. Used by `CrewMapView` to resolve `.postDetail`'s target pin.
    func pin(for id: UUID) -> MapActivityPin? {
        feedActivities.first(where: { $0.id == id }) ?? clusterDetailPins[id]
    }

    // MARK: - Likes & comments (postDetail)

    /// Optimistic flip of one pin's like state, reverted if the write fails —
    /// same pattern as `HomeViewModel.toggleLike`. Updates wherever the pin
    /// is currently held (`feedActivities` and/or `clusterDetailPins`) so the
    /// change is visible immediately regardless of which loaded it.
    func toggleLike(spotID: UUID) async {
        guard let pin = pin(forSpotID: spotID) else { return }
        let previous = pin.likeSummary
        let wasLiked = previous.likedByMe
        let optimistic = SpotLikeSummary(count: previous.count + (wasLiked ? -1 : 1), likedByMe: !wasLiked)
        updatePin(id: pin.id) { $0.likeSummary = optimistic }
        do {
            if wasLiked {
                try await spotLikeService.unlike(spotID: spotID)
            } else {
                try await spotLikeService.like(spotID: spotID)
            }
        } catch {
            updatePin(id: pin.id) { $0.likeSummary = previous }
        }
    }

    private func pin(forSpotID spotID: UUID) -> MapActivityPin? {
        feedActivities.first(where: { $0.spotActivity.spotID == spotID })
            ?? clusterDetailPins.values.first(where: { $0.spotActivity.spotID == spotID })
    }

    /// Called by `InlineCommentsSection` (via `ActivityCarSpotCard`)
    /// whenever the `.postDetail` pin's comment thread changes — same
    /// purpose as `HomeViewModel.setCommentCount`.
    func setCommentCount(activityID: UUID, count: Int) {
        updatePin(id: activityID) { $0.commentCount = count }
    }

    private func updatePin(id: UUID, _ transform: (inout MapActivityPin) -> Void) {
        if let index = feedActivities.firstIndex(where: { $0.id == id }) {
            transform(&feedActivities[index])
        }
        if var cached = clusterDetailPins[id] {
            transform(&cached)
            clusterDetailPins[id] = cached
        }
    }
}

// MARK: - Date helper

private extension Date {
    func mapRelativeLabel() -> String {
        let s = -timeIntervalSinceNow
        if s < 60    { return "Just now" }
        if s < 3600  { return "\(Int(s / 60))m ago" }
        if s < 86400 { return "\(Int(s / 3600))h ago" }
        return "\(Int(s / 86400))d ago"
    }
}
