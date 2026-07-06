import SwiftUI
import MapKit

// MARK: - Full-screen friend activity map

struct CrewMapView: View {
    @ObservedObject var viewModel: MapActivityViewModel
    @State private var cameraPosition: MapCameraPosition = .region(Self.fallbackRegion)

    private static let fallbackRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 39.15, longitude: -77.2),
        span: MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)
    )

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Activity Location")
                    .font(.caption)
                    .foregroundColor(AppColor.textMuted)
                Toggle(
                    "",
                    isOn: Binding(
                        get: { viewModel.locationSharingEnabled },
                        set: { on in Task { await viewModel.toggleLocationSharing(on) } }
                    )
                )
                .labelsHidden()
                .tint(AppColor.teal)
                .frame(width: 44)
                Spacer()
            }

            if viewModel.locationPermissionDenied {
                Text("Location access denied. Enable it in Settings → Privacy → Location Services so your spots can appear on friends' maps.")
                    .font(.caption)
                    .foregroundColor(AppColor.textFaint)
            }

            Map(position: $cameraPosition) {
                ForEach(viewModel.pins) { pin in
                    Annotation(pin.friendName, coordinate: pin.coordinate) {
                        FriendPin(pin: pin)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.teal.opacity(0.2), lineWidth: 1))
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
        .onChange(of: viewModel.pins.first?.id) { _, _ in
            guard let first = viewModel.pins.first else { return }
            cameraPosition = .region(
                MKCoordinateRegion(center: first.coordinate, latitudinalMeters: 30_000, longitudinalMeters: 30_000)
            )
        }
    }
}

private struct FriendPin: View {
    let pin: MapActivityPin

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().fill(AppColor.teal.opacity(0.18)).frame(width: 22, height: 22)
                Circle().fill(AppColor.teal).frame(width: 8, height: 8)
            }
            Text(pin.friendName)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(AppColor.teal)
                .lineLimit(1)
        }
    }
}
