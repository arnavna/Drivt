import Foundation
import MapKit
import Combine
import Auth
import Supabase

// MARK: - Pin model

struct MapActivityPin: Identifiable {
    let id: UUID
    let actorID: UUID
    let coordinate: CLLocationCoordinate2D
    let actorName: String
    let avatarURL: String?
    let activityType: ActivityType
    let activityDescription: String
    let locationLabel: String?
    let timeAgo: String
    let imageURL: String?
    let isCurrentUser: Bool
    /// The spot's own caption, if the spotter wrote one — drives
    /// `SpotStatsView`'s inline-vs-stacked layout in the callout card.
    let note: String?
    let rarityTier: RarityTier?
    let productionStartYear: Int?
    let topSpeedMph: Int?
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
    /// The region the map should frame on first appearance — a bounding box
    /// around `pins` if any exist, else the user's (vague) current location,
    /// else `fallbackRegion`. Computed once per `load()`; nil until then so
    /// the map bridge knows not to move the camera yet.
    @Published var initialRegion: MKCoordinateRegion?
    /// Grouped/single items for whatever the map's camera currently frames —
    /// see `updateVisibleItems(region:)`.
    @Published var visibleItems: [MapItem] = []

    private let activityService = ActivityService()
    private let userService = UserService()
    private let locationService = LocationService()
    private var currentUserID: UUID?

    /// Generic last-resort center (Olney, MD) used only when there are no
    /// pins AND the user's location can't be determined.
    static let fallbackRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 39.15, longitude: -77.2),
        span: MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)
    )

    func load() async {
        currentUserID = try? await supabase.auth.session.user.id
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

        visibleItems = buckets.map { key, groupPins in
            guard groupPins.count > 1 else { return .single(groupPins[0]) }
            let avgLat = groupPins.map(\.coordinate.latitude).reduce(0, +) / Double(groupPins.count)
            let avgLng = groupPins.map(\.coordinate.longitude).reduce(0, +) / Double(groupPins.count)
            return .cluster(
                id: "cluster-\(key)",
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
        if let bounding = Self.boundingRegion(for: pins) {
            return bounding
        }

        let vague = await locationService.currentVagueLocation()
        if let lat = vague.latitude, let lng = vague.longitude {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                latitudinalMeters: 20_000,
                longitudinalMeters: 20_000
            )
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

    private func loadPins() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            let entries = try await activityService.fetchMapActivities()
            let meID = self.currentUserID
            pins = entries.compactMap { entry in
                guard
                    let spot = entry.spot,
                    let lat  = spot.latitude,
                    let lng  = spot.longitude
                else { return nil }

                let isOwn = meID != nil && entry.actorID == meID
                let name  = isOwn ? "You" : (entry.actor?.name ?? "Friend")

                return MapActivityPin(
                    id: entry.id,
                    actorID: entry.actorID,
                    coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                    actorName: name,
                    avatarURL: entry.actor?.avatarURL,
                    activityType: entry.type,
                    activityDescription: "\(spot.make) \(spot.model)",
                    locationLabel: spot.locationLabel,
                    timeAgo: entry.createdAt.mapRelativeLabel(),
                    imageURL: spot.imageURL,
                    isCurrentUser: isOwn,
                    note: spot.note,
                    rarityTier: spot.carDefinition?.rarityTier,
                    productionStartYear: spot.carDefinition?.productionStartYear,
                    topSpeedMph: spot.carDefinition?.topSpeedMph
                )
            }
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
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
