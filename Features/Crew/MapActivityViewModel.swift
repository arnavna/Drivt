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
                    isCurrentUser: isOwn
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
