import SwiftUI

/// The three top-level Garage sections. Distinct from `GarageStatsTab`
/// (which drives the separate stats modal) — this one drives the main
/// swipeable content area on `GarageView` itself.
enum GarageMainTab: String, CaseIterable, Identifiable {
    case cars, dream, spotted

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cars: return "Cars"
        case .dream: return "Dream"
        case .spotted: return "Spotted"
        }
    }
}

/// Segmented pill control for switching between Cars / Dream / Spotted.
/// Tapping a pill jumps `selection` directly; swiping the paged content
/// below (see `GarageView`) moves the same binding — both stay in sync
/// since they share one source of truth.
struct GarageTabSelector: View {
    @Binding var selection: GarageMainTab

    var body: some View {
        HStack(spacing: 4) {
            ForEach(GarageMainTab.allCases) { tab in
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { selection = tab }
                } label: {
                    Text(tab.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(selection == tab ? .white : GAC.textFaint)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(selection == tab ? GAC.orange : Color.clear)
                        .cornerRadius(9)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(GAC.surface)
        .cornerRadius(12)
    }
}

#Preview {
    GarageTabSelector(selection: .constant(.cars))
        .padding(16)
        .background(GAC.bg)
}
