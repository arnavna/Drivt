import Foundation
import MapKit
import Combine
import Auth
import Supabase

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

// MARK: - Map item (data-driven clustering)

/// Replaces MapKit's native `clusteringIdentifier`-based clustering, which
/// proved unreliable with our custom (non-marker) annotation views — pins
/// would fragment on zoom and never reliably recombine. `visibleItems` is
/// recomputed from scratch on every camera settle, so grouping always
/// reflects the current viewport instead of depending on MapKit's internal
/// cluster-tree state.
enum MapItem: Identifiable {
    case single(MapActivityPin)
    case cluster(id: String, count: Int, coordinate: CLLocationCoordinate2D, pins: [MapActivityPin])

    var id: String {
        switch self {
        case .single(let pin): return pin.id.uuidString
        case .cluster(let id, _, _, _): return id
        }
    }

    var coordinate: CLLocationCoordinate2D {
        switch self {
        case .single(let pin): return pin.coordinate
        case .cluster(_, _, let coordinate, _): return coordinate
        }
    }
}

// MARK: - ViewModel

@MainActor
final class MapActivityViewModel: ObservableObject {
    @Published var pins: [MapActivityPin] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var locationSharingEnabled = false
    @Published var locationPermissionDenied = false
    /// The region the map should frame on first appearance — the user's
    /// (vague) current location if available, else a bounding box around
    /// `pins`, else `fallbackRegion`. Computed once per `load()`; nil until
    /// then so the map bridge knows not to move the camera yet.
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

    /// The region `updateVisibleItems(region:)` was last called with —
    /// re-applied after `loadMoreMapActivities()` appends new pins so the
    /// currently-framed viewport's clustering reflects the newly loaded rows
    /// without waiting for the next camera settle.
    private var lastVisibleRegion: MKCoordinateRegion?

    /// Egress + layout guard for the appear/tab-switch path — same rationale
    /// as `HomeViewModel.lastFetchTime`. `load()` re-fires every time the Map
    /// tab is re-selected (`.task` re-runs), but this `@StateObject` instance
    /// (and thus this timestamp) survives across switches. A quick tab
    /// round-trip within `appearRefreshCooldown` skips the reload entirely,
    /// leaving `pins`, `visibleItems`, the loaded pages, and the map camera
    /// untouched. First appearance (`lastFetchTime == nil`) always loads.
    /// There's no pull-to-refresh gesture on the map, so `load()` is the only
    /// path this gates.
    private var lastFetchTime: Date?
    private static let appearRefreshCooldown: TimeInterval = 5 * 60

    private let activityService = ActivityService()
    private let userService = UserService()
    private let locationService = LocationService()
    private let spotLikeService = SpotLikeService()
    private let commentService = CommentService()
    private var currentUserID: UUID?
    /// The signed-in user's own display name, fetched once in `load()` so
    /// `loadPins()` can label the user's own pins with their real initials
    /// instead of the generic "You" placeholder (which reads as a literal
    /// "Y" in `ActivityMapPin`'s initials fallback).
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
        await loadPins()
        if initialRegion == nil {
            initialRegion = await computeInitialRegion()
        }
        if let initialRegion {
            updateVisibleItems(region: initialRegion)
        }
    }

    /// Data-driven clustering: buckets `pins` currently within `region` into
    /// a coordinate grid sized proportionally to the visible span (so
    /// grouping naturally gets coarser as the user zooms out), then collapses
    /// each bucket into a `.single` or `.cluster` item. Call this whenever
    /// the map's camera settles — see `CrewMapView`'s `.onMapCameraChange`.
    func updateVisibleItems(region: MKCoordinateRegion) {
        lastVisibleRegion = region
        // Padded past the strict viewport so pins just outside it don't pop
        // in/out abruptly while panning.
        let latPad = region.span.latitudeDelta * 0.6
        let lngPad = region.span.longitudeDelta * 0.6
        let visible = pins.filter { pin in
            abs(pin.coordinate.latitude - region.center.latitude) <= latPad &&
            abs(pin.coordinate.longitude - region.center.longitude) <= lngPad
        }

        let cellSize = max(region.span.latitudeDelta / 12, 0.001)
        var buckets: [String: [MapActivityPin]] = [:]
        for pin in visible {
            let latBucket = (pin.coordinate.latitude / cellSize).rounded(.down)
            let lngBucket = (pin.coordinate.longitude / cellSize).rounded(.down)
            buckets["\(latBucket)_\(lngBucket)", default: []].append(pin)
        }

        visibleItems = buckets.map { _, groupPins in
            guard groupPins.count > 1 else { return .single(groupPins[0]) }
            let avgLat = groupPins.map(\.coordinate.latitude).reduce(0, +) / Double(groupPins.count)
            let avgLng = groupPins.map(\.coordinate.longitude).reduce(0, +) / Double(groupPins.count)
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
            let memberKey = groupPins.map(\.id.uuidString).sorted().joined(separator: "-")
            return .cluster(
                id: "cluster-\(memberKey)",
                count: groupPins.count,
                coordinate: CLLocationCoordinate2D(latitude: avgLat, longitude: avgLng),
                pins: groupPins
            )
        }
    }

    /// A bounding region around every pin, padded so none sit flush against
    /// the map edge, with a minimum span so a single (or tightly clustered)
    /// pin doesn't zoom in absurdly close.
    private static func boundingRegion(for pins: [MapActivityPin]) -> MKCoordinateRegion? {
        guard !pins.isEmpty else { return nil }

        let lats = pins.map(\.coordinate.latitude)
        let lngs = pins.map(\.coordinate.longitude)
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

    private func computeInitialRegion() async -> MKCoordinateRegion {
        let vague = await locationService.currentVagueLocation()
        if let lat = vague.latitude, let lng = vague.longitude {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                latitudinalMeters: 20_000,
                longitudinalMeters: 20_000
            )
        }

        if let bounding = Self.boundingRegion(for: pins) {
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
    /// `loadPins()`/`loadMoreMapActivities()` both turn into `MapActivityPin`s.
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

    private func loadPins() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            let actorIDs = try await activityService.fetchMapActivityActorIDs()
            try Task.checkCancellation()
            mapActivityActorIDs = actorIDs

            let page = try await activityService.fetchMapActivities(actorIDs: actorIDs, page: 0)
            let built = buildPinComponents(from: page.entries)

            // Best-effort — same reasoning as `HomeViewModel.performLoadHomeFeed`:
            // a like/comment-count hiccup shouldn't fail the whole map load,
            // pins just start at an untouched 0/unliked state until the next
            // load (still fully tappable — see `toggleLike`).
            let spotIDs = built.map { $0.spotActivity.spotID }
            let activityIDs = built.map { $0.spotActivity.id }
            async let likesTask: [UUID: SpotLikeSummary] = (try? await spotLikeService.fetchLikeSummaries(spotIDs: spotIDs)) ?? [:]
            async let countsTask: [UUID: Int] = (try? await commentService.fetchCommentCounts(activityIDs: activityIDs)) ?? [:]
            let (likeSummaries, commentCounts) = await (likesTask, countsTask)

            pins = built.map { item in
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
        } onError: { message in
            self.errorMessage = message
        }
    }

    /// Fetches the next page (`ActivityService.mapActivityPageSize` raw rows)
    /// and appends the resulting pins — called from the drawer's trailing
    /// loader row while browsing the full feed. The drawer only wires this up
    /// when no cluster filter (or post-detail) is active — a cluster's pins
    /// are a fixed snapshot of whatever was already loaded when it was
    /// tapped (see `CrewMapView.focusMap(onCluster:)`), so there's no
    /// separate per-cluster fetch to conflict with base-feed paging.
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
            pins.append(contentsOf: newPins)
            if let lastVisibleRegion {
                updateVisibleItems(region: lastVisibleRegion)
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Likes & comments (postDetail)

    /// Optimistic flip of one pin's like state, reverted if the write fails —
    /// same pattern as `HomeViewModel.toggleLike`. Updates both `pins` and
    /// `visibleItems` in place so the change is visible immediately whether
    /// the pin is currently rendered standalone or inside a cluster.
    func toggleLike(spotID: UUID) async {
        guard let pin = pins.first(where: { $0.spotActivity.spotID == spotID }) else { return }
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

    /// Called by `InlineCommentsSection` (via `ActivityCarSpotCard`)
    /// whenever the `.postDetail` pin's comment thread changes — same
    /// purpose as `HomeViewModel.setCommentCount`.
    func setCommentCount(activityID: UUID, count: Int) {
        updatePin(id: activityID) { $0.commentCount = count }
    }

    private func updatePin(id: UUID, _ transform: (inout MapActivityPin) -> Void) {
        if let index = pins.firstIndex(where: { $0.id == id }) {
            transform(&pins[index])
        }
        visibleItems = visibleItems.map { item in
            switch item {
            case .single(var pin):
                guard pin.id == id else { return item }
                transform(&pin)
                return .single(pin)
            case .cluster(let clusterID, let count, let coordinate, var groupPins):
                guard let index = groupPins.firstIndex(where: { $0.id == id }) else { return item }
                transform(&groupPins[index])
                return .cluster(id: clusterID, count: count, coordinate: coordinate, pins: groupPins)
            }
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
