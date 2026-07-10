//
//  ActivityFeedRow.swift
//  Apex
//
//  Home feed cards — one of the two high-value post types the feed shows
//  (see HomeModels.ActivityItem): a media-forward car-spot card, or a
//  compact game-win card with tappable participant names.
//

import SwiftUI
import NukeUI
import Nuke

struct ActivityFeedRow: View {
    let item: ActivityItem
    var likeCount: Int = 0
    var isLiked: Bool = false
    /// `nil` hides the heart button entirely (e.g. while a like summary
    /// hasn't loaded yet) rather than showing a dead control.
    var onToggleLike: (() -> Void)? = nil
    var onTapPerson: ((UUID) -> Void)? = nil

    var body: some View {
        switch item {
        case .spot(let spot):
            SpotActivityCard(spot: spot, likeCount: likeCount, isLiked: isLiked,
                              onToggleLike: onToggleLike, onTapPerson: onTapPerson)
        case .gameWin(let win):
            GameWinActivityCard(win: win, onTapPerson: onTapPerson)
        }
    }
}

// MARK: - Car spot card

/// Large, media-forward card — the feed's star post type. Big photo,
/// avatar/name + timestamp overlay up top, make/model + note overlay at
/// the bottom, heart button bottom-trailing.
private struct SpotActivityCard: View {
    let spot: SpotActivity
    let likeCount: Int
    let isLiked: Bool
    let onToggleLike: (() -> Void)?
    let onTapPerson: ((UUID) -> Void)?

    private let cardHeight: CGFloat = 320

    var body: some View {
        // No detail screen exists for a spot yet (unlike the old
        // garage/dream-car activity rows) — the card itself is the star of
        // the feed, so it's not wrapped in a NavigationLink. Tapping the
        // avatar/name still opens that friend's profile via `onTapPerson`.
        ZStack(alignment: .bottom) {
            photo

            LinearGradient(
                colors: [.clear, .clear, .black.opacity(0.75)],
                startPoint: .top,
                endPoint: .bottom
            )

            topOverlay
                .frame(maxHeight: .infinity, alignment: .top)

            bottomOverlay
        }
        .frame(height: cardHeight)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppColor.border, lineWidth: 1))
    }

    @ViewBuilder
    private var photo: some View {
        ZStack {
            AppColor.raised
            if let urlString = spot.imageURL, let url = URL(string: urlString) {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                    } else {
                        Car2DSilhouette(type: .infer(make: spot.make, model: spot.model), tint: AppColor.textFaint)
                            .padding(48)
                    }
                }
                // Sized to the card's actual on-screen footprint at 3x —
                // one resize spec means every appearance of this same URL
                // (feed re-renders, pull-to-refresh, realtime updates)
                // resolves to the same Nuke cache key instead of re-decoding
                // or re-downloading, and Nuke's default pipeline honors the
                // response's Cache-Control headers from Supabase Storage's
                // CDN, so a re-appear within the object's max-age is a
                // disk-cache hit rather than a network egress.
                .processors([ImageProcessors.Resize(size: CGSize(width: 600, height: 900))])
                .animation(.easeInOut(duration: 0.25))
            } else {
                Car2DSilhouette(type: .infer(make: spot.make, model: spot.model), tint: AppColor.textFaint)
                    .padding(48)
            }
        }
    }

    private var topOverlay: some View {
        HStack(spacing: 8) {
            AvatarView(
                displayName: spot.personName,
                username: nil,
                avatarURL: spot.avatarURL,
                size: 30,
                onTap: { onTapPerson?(spot.actorID) }
            )
            Button {
                onTapPerson?(spot.actorID)
            } label: {
                Text(spot.personName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
            }
            .buttonStyle(.plain)

            Spacer(minLength: 0)

            Text(spot.timeAgo)
                .font(.caption.weight(.medium))
                .foregroundColor(.white.opacity(0.85))
        }
        .padding(12)
    }

    private var bottomOverlay: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(spot.displayTitle)
                    .font(.title3.weight(.bold))
                    .foregroundColor(.white)
                if !spot.place.isEmpty {
                    Text("· \(spot.place)")
                        .font(.caption.weight(.medium))
                        .foregroundColor(.white.opacity(0.75))
                }
                Spacer(minLength: 8)
                if let onToggleLike {
                    likeButton(action: onToggleLike)
                }
            }
            if let note = spot.note, !note.isEmpty {
                Text(note)
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.9))
                    .lineLimit(2)
            }
        }
        .padding(14)
    }

    private func likeButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: isLiked ? "heart.fill" : "heart")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(isLiked ? AppColor.brakeOrange : .white)
                if likeCount > 0 {
                    Text("\(likeCount)")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.black.opacity(0.4))
            .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Game win card

/// Compact card for a game win — trophy accent, winner + tappable
/// participant names.
private struct GameWinActivityCard: View {
    let win: GameWinActivity
    let onTapPerson: ((UUID) -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().fill(AppColor.amber.opacity(0.15))
                Image(systemName: "trophy.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(AppColor.amber)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 3) {
                FlowLayout(spacing: 4) {
                    ForEach(Array(messageSegments.enumerated()), id: \.offset) { _, segment in
                        segment.view(onTapPerson: onTapPerson)
                    }
                }

                Text(win.timeAgo)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(AppColor.textFaint)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 10)
    }

    /// "Winner won a game with A, B, and others" (or "with A" / "with A and
    /// B" for smaller games), broken into segments so each name renders as
    /// its own tappable hook rather than one flattened, non-interactive
    /// string — `Text` concatenation can't carry a tap target per name.
    private var messageSegments: [MessageSegment] {
        var segments: [MessageSegment] = [.person(win.winner), .plain(" won a game")]

        let others = win.otherPlayers
        guard !others.isEmpty else { return segments }

        segments.append(.plain(" with "))
        switch others.count {
        case 1:
            segments.append(.person(others[0]))
        case 2:
            segments += [.person(others[0]), .plain(" and "), .person(others[1])]
        default:
            segments += [.person(others[0]), .plain(", "), .person(others[1]), .plain(", and others")]
        }
        return segments
    }

    private enum MessageSegment {
        case person(PersonRef)
        case plain(String)

        @ViewBuilder
        func view(onTapPerson: ((UUID) -> Void)?) -> some View {
            switch self {
            case .person(let person):
                Button {
                    onTapPerson?(person.id)
                } label: {
                    Text(person.name)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(AppColor.textMain)
                }
                .buttonStyle(.plain)
            case .plain(let string):
                Text(string)
                    .font(.subheadline)
                    .foregroundColor(AppColor.textMuted)
            }
        }
    }
}

/// Minimal left-to-right, top-to-bottom wrapping layout — lets the mixed
/// Text/Button segments of the game-win message flow across lines instead
/// of being clipped in a non-wrapping HStack.
private struct FlowLayout: Layout {
    var spacing: CGFloat = 4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var origin = CGPoint.zero
        var rowHeight: CGFloat = 0
        var totalHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if origin.x + size.width > maxWidth, origin.x > 0 {
                origin.x = 0
                origin.y += rowHeight + spacing
                totalHeight += rowHeight + spacing
                rowHeight = 0
            }
            origin.x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        totalHeight += rowHeight
        return CGSize(width: maxWidth.isFinite ? maxWidth : origin.x, height: totalHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = bounds.width
        var origin = CGPoint(x: bounds.minX, y: bounds.minY)
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if origin.x + size.width > bounds.minX + maxWidth, origin.x > bounds.minX {
                origin.x = bounds.minX
                origin.y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: origin, proposal: .unspecified)
            origin.x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}

#Preview {
    VStack(spacing: 12) {
        ForEach(HomeSampleData.activity) { ActivityFeedRow(item: $0) }
    }
    .padding()
    .background(AppColor.background)
}
