import Foundation
import CoreLocation
import Combine

/// Vague-only location for spots: a coarsened lat/long plus a "City, ST"
/// label. Never resolves or stores exact street-level location — see
/// `coarsen(_:)` and the reverse-geocode step below.
@MainActor
final class LocationService: NSObject, CLLocationManagerDelegate {

    struct VagueLocation {
        /// "Philadelphia, PA", or "Unknown area" on any failure.
        let label: String
        /// Rounded to ~2 decimal places (~1.1km / neighborhood precision).
        let latitude: Double?
        let longitude: Double?

        static let unknown = VagueLocation(label: "Unknown area", latitude: nil, longitude: nil)
    }

    @Published var authorizationStatus: CLAuthorizationStatus = .notDetermined

    private let manager = CLLocationManager()
    private var permissionContinuation: CheckedContinuation<CLAuthorizationStatus, Never>?
    private var locationContinuation: CheckedContinuation<CLLocation, Error>?

    override init() {
        super.init()
        manager.delegate = self
        authorizationStatus = manager.authorizationStatus
    }

    /// Requests "when in use" permission if not yet determined, and waits
    /// for the resulting status. Safe to call repeatedly.
    func requestPermissionIfNeeded() async -> CLAuthorizationStatus {
        let status = manager.authorizationStatus
        guard status == .notDetermined else { return status }

        return await withCheckedContinuation { continuation in
            permissionContinuation = continuation
            manager.requestWhenInUseAuthorization()
        }
    }

    /// Best-effort vague location for the spotting composer. Never throws —
    /// on denied permission, no fix, or a geocoding failure, it falls back
    /// to `.unknown` so the flow can always proceed with "Unknown area" or
    /// a manually typed city/state instead.
    func currentVagueLocation() async -> VagueLocation {
        let status = await requestPermissionIfNeeded()
        guard status == .authorizedWhenInUse || status == .authorizedAlways else {
            return .unknown
        }

        do {
            let location = try await fetchLocation()
            let label = await reverseGeocode(location) ?? "Unknown area"
            return VagueLocation(
                label: label,
                latitude: Self.coarsen(location.coordinate.latitude),
                longitude: Self.coarsen(location.coordinate.longitude)
            )
        } catch {
            return .unknown
        }
    }

    private func fetchLocation() async throws -> CLLocation {
        try await withCheckedThrowingContinuation { continuation in
            locationContinuation = continuation
            manager.requestLocation()
        }
    }

    private func reverseGeocode(_ location: CLLocation) async -> String? {
        let geocoder = CLGeocoder()
        guard let placemark = try? await geocoder.reverseGeocodeLocation(location).first else {
            return nil
        }
        let city = placemark.locality ?? placemark.subAdministrativeArea
        let state = placemark.administrativeArea
        switch (city, state) {
        case let (city?, state?): return "\(city), \(state)"
        case let (city?, nil):    return city
        case let (nil, state?):   return state
        default:                  return nil
        }
    }

    /// Rounds to ~2 decimal places — nowhere near street-level — as a
    /// belt-and-suspenders privacy measure even before the label exists.
    private static func coarsen(_ value: Double) -> Double {
        (value * 100).rounded() / 100
    }

    // MARK: - CLLocationManagerDelegate

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            authorizationStatus = status
            permissionContinuation?.resume(returning: status)
            permissionContinuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else { return }
        Task { @MainActor in
            locationContinuation?.resume(returning: location)
            locationContinuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor in
            locationContinuation?.resume(throwing: error)
            locationContinuation = nil
        }
    }
}
