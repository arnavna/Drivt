import SwiftUI

struct GameOptionCard: View {
    let option: GameOption
    var onTap: (() -> Void)? = nil

    var body: some View {
        Button(action: { onTap?() }) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(option.name)
                            .font(.subheadline.bold())
                            .foregroundColor(GC.textMain)
                        if option.isComingSoon {
                            Text("COMING SOON")
                                .font(.caption2.weight(.bold))
                                .foregroundColor(GC.textFaint)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(GC.raised)
                                .cornerRadius(4)
                        }
                    }
                    Text(option.description)
                        .font(.caption)
                        .foregroundColor(GC.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(option.metadata)
                        .font(.caption2.weight(.medium))
                        .foregroundColor(GC.textFaint)
                        .padding(.top, 2)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(GC.textFaint)
            }
            .padding(14)
            .background(GC.surface)
            .cornerRadius(10)
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(GC.border, lineWidth: 1)
            )
            .opacity(option.isComingSoon ? 0.5 : 1)
        }
        .buttonStyle(.plain)
        .disabled(option.isComingSoon || onTap == nil)
    }
}

#Preview {
    VStack(spacing: 10) {
        ForEach(GamesMockData.gameOptions, id: \.name) { option in
            GameOptionCard(option: option, onTap: {})
        }
    }
    .padding(16)
    .background(GC.bg)
}
