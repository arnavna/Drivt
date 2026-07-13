import SwiftUI
import NukeUI
import Nuke

/// Square photo tile for the Spotted grid — real uploaded photo if present,
/// otherwise a silhouette placeholder, with a bottom gradient caption
/// (make/model + time ago) and a like badge in the top-right corner.
struct SpottedCarCell: View {
    let spot: Spot
    var likeCount: Int = 0
    var isLiked: Bool = false
    /// `nil` hides the like badge entirely — used where liking isn't
    /// allowed (e.g. RLS would reject it) rather than showing a dead button.
    var onToggleLike: (() -> Void)? = nil
    let onTap: () -> Void

    var body: some View {
        // GeometryReader gives an explicit pixel size (`geo.size.width`) to
        // hand every layer directly — a resizable LazyImage has no
        // intrinsic size of its own, and letting it size implicitly off a
        // ZStack + aspectRatio (as the previous version did) risked it
        // resolving to zero before/without ever getting a concrete frame
        // proposed to it. Explicit `.frame(width:height:)` on each layer
        // removes that ambiguity entirely.
        GeometryReader { geo in
            let side = geo.size.width
            ZStack(alignment: .topTrailing) {
                photo(side: side)
                    .frame(width: side, height: side)
                    .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.85)],
                    startPoint: .center,
                    endPoint: .bottom
                )
                .frame(width: side, height: side)

                VStack {
                    Spacer()
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(spot.displayTitle)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Text(spot.spottedAt, style: .relative)
                                .font(.system(size: 9))
                                .foregroundColor(GAC.textMuted)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(6)
                }
                .frame(width: side, height: side)

                if let onToggleLike {
                    likeBadge(action: onToggleLike)
                        .padding(5)
                }
            }
            .frame(width: side, height: side)
        }
        .aspectRatio(1, contentMode: .fit)
        .background(GAC.surface)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(GAC.border, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onTapGesture(perform: onTap)
    }

    @ViewBuilder
    private func photo(side: CGFloat) -> some View {
        if let urlString = spot.imageURL,
           let url = URL(string: urlString)?.supabaseThumbnail(width: Int(side), height: Int(side)) {
            LazyImage(url: url) { state in
                if let image = state.image {
                    image.resizable().scaledToFill()
                } else {
                    Car2DSilhouette(type: .infer(make: spot.make, model: spot.model), tint: GAC.textFaint)
                        .padding(16)
                }
            }
            // Grid cell's actual on-screen side — decode at that size
            // rather than whatever the uploaded photo's resolution is.
            .processors([ImageProcessors.Resize(size: CGSize(width: side, height: side))])
            .animation(.easeInOut(duration: 0.25))
        } else {
            Car2DSilhouette(type: .infer(make: spot.make, model: spot.model), tint: GAC.textFaint)
                .padding(16)
        }
    }

    private func likeBadge(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                Image(systemName: isLiked ? "heart.fill" : "heart")
                    .font(.system(size: 9))
                    .foregroundColor(isLiked ? GAC.orange : .white)
                Text("\(likeCount)")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(Color.black.opacity(0.55))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

#Preview {
    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
        SpottedCarCell(
            spot: Spot(
                id: UUID(), spotterID: UUID(), make: "Subaru", model: "Crosstrek", year: 2021,
                imageURL: nil, latitude: nil, longitude: nil,
                locationLabel: "Philadelphia, PA", note: nil, spottedAt: .now
            ),
            likeCount: 4,
            isLiked: true,
            onToggleLike: {},
            onTap: {}
        )
    }
    .padding(16)
    .background(GAC.bg)
}
