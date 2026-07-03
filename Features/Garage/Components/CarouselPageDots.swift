import SwiftUI

// Custom page indicator so dots match the app theme instead of the
// default system white dots used by TabView(.page).
struct CarouselPageDots: View {
    let count: Int
    let selection: Int
    var activeColor: Color = GAC.orange

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == selection ? activeColor : GAC.border)
                    .frame(width: index == selection ? 16 : 6, height: 6)
                    .animation(.easeInOut(duration: 0.2), value: selection)
            }
        }
    }
}

#Preview {
    CarouselPageDots(count: 3, selection: 1)
        .padding(24)
        .background(GAC.bg)
}
