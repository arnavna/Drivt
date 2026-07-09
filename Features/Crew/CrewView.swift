import SwiftUI

// MARK: - Root View

struct CrewView: View {
    @StateObject private var mapViewModel = MapActivityViewModel()

    var body: some View {
        CrewMapView(viewModel: mapViewModel)
            .navigationBarHidden(true)
            .task { await mapViewModel.load() }
    }
}

// MARK: - Preview

#Preview {
    NavigationStack { CrewView() }
}
