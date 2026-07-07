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

    private let activityService = ActivityService()
    private let userService = UserService()
    private let locationService = LocationService()
    private var currentUserID: UUID?

    func load() async {
        currentUserID = try? await supabase.auth.session.user.id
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
