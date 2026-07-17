import SwiftUI

/// Interpolates a `Double` across an animation transition — the classic
/// `Animatable`-conforming-view trick for smoothly tweening a displayed
/// number, since a plain `Text`/`String` change doesn't animate on its own.
/// Not used directly — see `CountUpNumberText`.
private struct AnimatableCountView: View, Animatable {
    var value: Double
    var font: Font
    var color: Color

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text("\(Int(value.rounded()))")
            .font(font)
            .foregroundColor(color)
    }
}

/// A number that counts up to `value` rather than snapping to it — the
/// progress card's points number (re-animates on every change, per spec)
/// and the Game Spots tile's "cars claimed" stat (`once: true`, first
/// appearance only) both use this.
struct CountUpNumberText: View {
    let value: Int
    let font: Font
    let color: Color
    var duration: Double = 0.6
    /// `true`: animates only the first time this view appears, then stays
    /// fixed regardless of later `value` changes. `false` (default):
    /// re-animates every time `value` changes.
    var once: Bool = false

    @State private var revealed: Int = 0
    @State private var hasRevealedOnce = false

    var body: some View {
        AnimatableCountView(value: Double(revealed), font: font, color: color)
            .onAppear { reveal(value) }
            .onChange(of: value) { _, newValue in reveal(newValue) }
    }

    private func reveal(_ newValue: Int) {
        if once && hasRevealedOnce { return }
        hasRevealedOnce = true
        withAnimation(.easeOut(duration: duration)) { revealed = newValue }
    }
}

#Preview {
    VStack(spacing: 24) {
        CountUpNumberText(
            value: 663,
            font: .system(size: 40, weight: .bold).monospacedDigit(),
            color: GC.orange
        )
        CountUpNumberText(value: 14, font: .system(size: 32, weight: .bold), color: GC.textMain, once: true)
    }
    .padding(24)
    .background(GC.bg)
}
