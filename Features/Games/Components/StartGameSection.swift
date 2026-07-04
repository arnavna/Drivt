import SwiftUI

struct StartGameSection: View {
    let options: [GameOption]
    /// Fired when a non-"coming soon" option is tapped — v1 only ever has
    /// one such option ("Spot Race"), but this stays generic by name so a
    /// second real game type later doesn't need this component changed.
    var onSelect: (GameOption) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Start a new game")
                .font(.subheadline.bold())
                .foregroundColor(GC.textMain)

            ForEach(options, id: \.name) { option in
                GameOptionCard(option: option, onTap: option.isComingSoon ? nil : { onSelect(option) })
            }
        }
    }
}

#Preview {
    StartGameSection(options: GamesMockData.gameOptions)
        .padding(16)
        .background(GC.bg)
}
