import SwiftUI

struct StartGameSection: View {
    let options: [GameOption]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Start a new game")
                .font(.subheadline.bold())
                .foregroundColor(GC.textMain)

            ForEach(options, id: \.name) { option in
                GameOptionCard(option: option)
            }
        }
    }
}

#Preview {
    StartGameSection(options: GamesMockData.gameOptions)
        .padding(16)
        .background(GC.bg)
}
