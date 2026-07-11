import SwiftUI

/// "Start a Spot Race" hero, shown when the signed-in user has no active
/// game — matches the corresponding block in `Games Screen.dc.html`
/// exactly (gradient card, blurred orange glow, gradient icon square).
/// `onStart` opens the real game-creation flow; nothing here is mock
/// data, it's a static promo card for a real action.
struct StartSpotRaceCard: View {
    var onStart: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack {
                LinearGradient(
                    colors: [GC.orange, Color(hex: "B5372B")],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                )
                Image(systemName: "flag.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
            }
            .frame(width: 46, height: 46)
            .cornerRadius(14)
            .padding(.bottom, 16)

            Text("Start a Spot Race")
                .font(.system(size: 24, weight: .heavy))
                .foregroundColor(GC.textMain)

            Text("Race friends to points or a specific car. First one there wins!")
                .font(.system(size: 14))
                .foregroundColor(GC.textOnDark(0.6))
                .padding(.top, 6)
                .fixedSize(horizontal: false, vertical: true)

            Button(action: onStart) {
                HStack(spacing: 8) {
                    Text("Start a Game")
                        .font(.system(size: 16, weight: .heavy))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(GC.orange)
                .cornerRadius(16)
            }
            .buttonStyle(.plain)
            .padding(.top, 20)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 26)
        .background(
            ZStack {
                Color(hex: "17110C")
                LinearGradient(
                    colors: [GC.orange.opacity(0.22), Color.white.opacity(0.02)],
                    startPoint: .topLeading, endPoint: .bottom
                )
                Circle()
                    .fill(GC.orange)
                    .frame(width: 200, height: 200)
                    .blur(radius: 55)
                    .opacity(0.3)
                    .offset(x: 60, y: -80)
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 28))
        .overlay(RoundedRectangle(cornerRadius: 28).stroke(GC.overlay(0.08), lineWidth: 1))
    }
}

#Preview {
    StartSpotRaceCard(onStart: {})
        .padding(16)
        .background(GC.bg)
}
