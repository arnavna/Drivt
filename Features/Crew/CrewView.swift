import SwiftUI

// MARK: - Root View

struct CrewView: View {
    @StateObject private var mapViewModel = MapActivityViewModel()

    /// Flipped to `true` the first time the user reaches this tab and
    /// dismisses or continues through `MapFeatureIntroView`. Never resets
    /// automatically — clear via `UserDefaults` to re-show (e.g. after a
    /// significant feature change to the map).
    @AppStorage("hasSeenMapIntro") private var hasSeenMapIntro = false
    @State private var showMapIntro = false

    var body: some View {
        CrewMapView(viewModel: mapViewModel)
            .navigationBarHidden(true)
            .task { await mapViewModel.load() }
            .onAppear {
                if !hasSeenMapIntro {
                    showMapIntro = true
                }
            }
            .sheet(isPresented: $showMapIntro) {
                MapFeatureIntroView(
                    initialShareLocation: mapViewModel.locationSharingEnabled
                ) { shareLocation in
                    showMapIntro = false
                    hasSeenMapIntro = true
                    Task { await mapViewModel.toggleLocationSharing(shareLocation) }
                }
            }
    }
}

// MARK: - Preview

#Preview {
    NavigationStack { CrewView() }
}
