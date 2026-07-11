import SwiftUI

/// Dashed "add" tile — the trailing cell in the Cars/Dream grids, shown
/// only while under `CarCarouselSection`/`DreamCarSection`'s 3-car cap.
struct GarageAddTile: View {
    var icon: String = "plus"
    var label: String
    let onAdd: () -> Void

    var body: some View {
        Button(action: onAdd) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                Text(label)
                    .font(.caption2.weight(.semibold))
                    .multilineTextAlignment(.center)
            }
            .foregroundColor(GAC.textFaint)
            // Matches GarageCarGridCell's outer minHeight so the dashed add
            // tile lines up with real car cells in the same grid row.
            .frame(maxWidth: .infinity, minHeight: 136)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(GAC.border, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            )
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    GarageAddTile(label: "Add a car", onAdd: {})
        .frame(width: 160)
        .padding(16)
        .background(GAC.bg)
}
