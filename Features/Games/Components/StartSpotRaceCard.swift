import SwiftUI

/// Big hero card shown when the signed-in user has no active Spot Race
/// game — the primary "start one" entry point, matching the reference
/// design. `onStart` opens the real game-creation flow
/// (`StartGameFlowView`); nothing here is mock data, it's just a static
/// promo card for a real action.
struct StartSpotRaceCard: View {
    var onStart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(GC.orange)
                    .frame(width: 44, height: 44)
                Image(systemName: "flag.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(GC.bg)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Start a Spot Race")
                    .font(.title3.bold())
                    .foregroundColor(GC.textMain)
                Text("Race friends to points or a specific car. First one there wins!")
                    .font(.subheadline)
                    .foregroundColor(GC.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button(action: onStart) {
                HStack {
                    Text("Start a Game")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                }
                .foregroundColor(GC.bg)
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(GC.orange)
                .cornerRadius(12)
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .background(GC.raised)
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(GC.border, lineWidth: 1)
        )
    }
}

#Preview {
    StartSpotRaceCard(onStart: {})
        .padding(16)
        .background(GC.bg)
}
