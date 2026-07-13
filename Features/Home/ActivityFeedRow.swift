//
//  ActivityFeedRow.swift
//  Apex
//
//  Home feed cards — one of the two high-value post types the feed shows
//  (see HomeModels.ActivityItem): a media-forward car-spot card, or a
//  compact game-win card with tappable participant names.
//

import SwiftUI

struct ActivityFeedRow: View {
    let item: ActivityItem
    var likeCount: Int = 0
    var isLiked: Bool = false
    var commentCount: Int = 0
    /// `nil` hides the heart button entirely (e.g. while a like summary
    /// hasn't loaded yet) rather than showing a dead control.
    var onToggleLike: (() -> Void)? = nil
    /// Called with the new total whenever the comment sheet's list changes
    /// (post/delete), so `HomeViewModel.commentCounts` stays in sync
    /// without waiting for the next full feed reload.
    var onCommentCountChange: ((Int) -> Void)? = nil
    var onTapPerson: ((UUID) -> Void)? = nil

    var body: some View {
        switch item {
        case .spot(let spot):
            ActivityCarSpotCard(spot: spot, likeCount: likeCount, isLiked: isLiked, commentCount: commentCount,
                                 onToggleLike: onToggleLike, onCommentCountChange: onCommentCountChange, onTapPerson: onTapPerson)
        case .gameWin(let win):
            GameWinActivityCard(win: win, onTapPerson: onTapPerson)
        }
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
