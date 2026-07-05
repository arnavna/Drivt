import Foundation
import MapKit
import Combine

// MARK: - Pin model

struct MapActivityPin: Identifiable {
    let id: UUID
    let coordinate: CLLocationCoordinate2D
    let friendName: String
    let carLabel: String
    let locationLabel: String?
    let timeAgo: String
}

// MARK: - ViewModel

@MainActor
final class MapActivityViewModel: ObservableObject {
    @Published var pins: [MapActivityPin] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var locationSharingEnabled = false
    @Published var locationPermissionDenied = false

    private let activityService = ActivityService()
    private let userService = UserService()
    private let locationService = LocationService()

    func load() async {
        if let enabled = try? await userService.fetchLocationSharing() {
            locationSharingEnabled = enabled
        }
        await loadPins()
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
            pins = entries.compactMap { entry in
                guard
                    let spot = entry.spot,
                    let lat  = spot.latitude,
                    let lng  = spot.longitude
                else { return nil }

                return MapActivityPin(
                    id: entry.id,
                    coordinate: CLLocationCoordinate2D(latitude: lat, longitude: lng),
                    friendName: entry.actor?.name ?? "Friend",
                    carLabel: "\(spot.make) \(spot.model)",
                    locationLabel: spot.locationLabel,
                    timeAgo: entry.createdAt.mapRelativeLabel()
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
