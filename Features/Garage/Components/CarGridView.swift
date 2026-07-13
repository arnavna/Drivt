import SwiftUI
import NukeUI
import Nuke

/// Instagram-profile-style square photo grid, shared by the stats modal's
/// Spotted and Owned tabs. Generic over the item type so the same grid
/// serves `Spot` and `GarageCar` without duplicating layout code.
struct CarGridView<Item: Identifiable>: View {
    let items: [Item]
    let imageURL: (Item) -> String?
    let silhouetteType: (Item) -> CarSilhouetteType
    let onTap: (Item) -> Void
    let emptyIcon: String
    let emptyTitle: String
    let emptySubtitle: String

    private let columns = [
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
        GridItem(.flexible(), spacing: 2),
    ]

    var body: some View {
        if items.isEmpty {
            emptyState
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 2) {
                    ForEach(items) { item in
                        Button { onTap(item) } label: { cell(for: item) }
                            .buttonStyle(.plain)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func cell(for item: Item) -> some View {
        ZStack {
            GAC.surface
            if let urlString = imageURL(item),
               let url = URL(string: urlString)?.supabaseThumbnail(width: 120, height: 120) {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                    } else {
                        Car2DSilhouette(type: silhouetteType(item), tint: GAC.textFaint)
                            .padding(14)
                    }
                }
                // 3-column grid — ~120pt cells on typical device widths.
                .processors([ImageProcessors.Resize(size: CGSize(width: 120, height: 120))])
                .animation(.easeInOut(duration: 0.25))
            } else {
                Car2DSilhouette(type: silhouetteType(item), tint: GAC.textFaint)
                    .padding(14)
            }
        }
        .aspectRatio(1, contentMode: .fill)
        .clipped()
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: emptyIcon)
                .font(.system(size: 28))
                .foregroundColor(GAC.textFaint)
            Text(emptyTitle)
                .font(.subheadline.weight(.medium))
                .foregroundColor(GAC.textMain)
            Text(emptySubtitle)
                .font(.caption)
                .foregroundColor(GAC.textFaint)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 60)
    }
}

#Preview {
    CarGridView(
        items: [
            Spot(id: UUID(), spotterID: UUID(), make: "Subaru", model: "WRX", year: 2020,
                 imageURL: nil, latitude: nil, longitude: nil, locationLabel: nil, note: nil, spottedAt: .now),
        ],
        imageURL: { $0.imageURL },
        silhouetteType: { .infer(make: $0.make, model: $0.model) },
        onTap: { _ in },
        emptyIcon: "camera.viewfinder",
        emptyTitle: "No spots yet",
        emptySubtitle: "Spotted cars will show up here"
    )
    .background(GAC.bg)
}
