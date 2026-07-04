import SwiftUI

/// The full "Start a Game" flow, presented as a sheet from `GamesView`:
/// configure → invite → create. `onCreated` fires once the game row (and
/// its participants) actually exist in the database.
struct StartGameFlowView: View {
    var onCreated: (Game) -> Void

    @StateObject private var viewModel = StartGameViewModel()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            SwiftUI.Group {
                switch viewModel.step {
                case .configure:
                    GameConfigStepView(viewModel: viewModel)
                case .invite:
                    InvitePlayersStepView(viewModel: viewModel) { game in
                        onCreated(game)
                        dismiss()
                    }
                }
            }
            .background(GC.bg.ignoresSafeArea())
            .navigationTitle(viewModel.step == .configure ? "New game" : "Invite players")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(viewModel.step == .configure ? "Cancel" : "Back") {
                        if viewModel.step == .invite {
                            viewModel.step = .configure
                        } else {
                            dismiss()
                        }
                    }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { await viewModel.loadOptions() }
    }
}

#Preview {
    StartGameFlowView(onCreated: { _ in })
}
