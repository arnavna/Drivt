//
//  ActivityCarSpotCard.swift
//  Apex
//
//  Home's own media-forward car-spot card, matching the redesign spec
//  (header row, timestamp/location caption, photo slot, note, footer with
//  like pill + "tap photo for full view" hint) plus the full-screen photo
//  viewer it opens on tap. Deliberately independent of Garage's
//  `CarDetailView`/`SpottedCarCell` — this is Home's own presentation of a
//  spot, not a reuse of the Garage "Spotted" catalog UI, so the two can
//  evolve separately without fighting each other.
//

import SwiftUI
import NukeUI
import Nuke
import UIKit

struct ActivityCarSpotCard: View {
    let spot: SpotActivity
    var likeCount: Int = 0
    var isLiked: Bool = false
    var commentCount: Int = 0
    /// `nil` hides the heart button entirely (e.g. while a like summary
    /// hasn't loaded yet) rather than showing a dead control.
    var onToggleLike: (() -> Void)? = nil
    var onCommentCountChange: ((Int) -> Void)? = nil
    var onTapPerson: ((UUID) -> Void)? = nil
    /// `false` (default) is the Home feed's small-thumbnail row card. `true`
    /// is the Map drawer's `.postDetail` state / Garage's spot detail
    /// screen — same small-thumbnail-left layout as Feed Mode, just with the
    /// comment thread inlined below instead of behind a tap.
    var isDetailView: Bool = false
    /// Overrides `spot.imageURL`'s remote Nuke load with a bundled asset for
    /// both the thumbnail and the full-screen viewer — used by onboarding's
    /// static preview card, which has no real photo to fetch. `nil` (default)
    /// preserves the normal remote-image path for every real call site.
    var localImage: Image? = nil
    /// Onboarding's static preview card has nothing real to fetch/show in a
    /// comments sheet — set true to no-op the comment button's tap instead
    /// of presenting `CommentsSheetView`. `false` everywhere else.
    var commentsDisabled: Bool = false

    @State private var showFullPhoto = false
    @State private var showComments = false

    var body: some View {
        SwiftUI.Group {
            if isDetailView {
                detailLayout
            } else {
                feedLayout
                    .padding(14)
                    .background(AppColor.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 20))
                    .overlay(RoundedRectangle(cornerRadius: 20).stroke(AppColor.border, lineWidth: 1))
            }
        }
        .fullScreenCover(isPresented: $showFullPhoto) {
            ActivitySpotPhotoViewer(spot: spot, localImage: localImage)
        }
        .fullScreenCover(isPresented: $showComments) {
            CommentsSheetView(activityID: spot.id, onTapPerson: onTapPerson, onCommentCountChange: onCommentCountChange)
        }
    }

    // MARK: - Feed Mode (unchanged row layout)

    private var feedLayout: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            captionRow
            photoAndStatsRow
            footer
        }
    }

    /// Thumbnail + either the caption, or (when there's no caption to show
    /// instead) the rarity/year/top-speed stats — shared by Feed Mode and
    /// Detail Mode so the "no caption" placement fix only has to live in
    /// one place.
    ///
    /// - Caption present: thumbnail + caption side by side, stats as their
    ///   own inline line below (`statsView`).
    /// - No caption, but a catalog match: stats take the caption's spot
    ///   beside the thumbnail instead of the "No notes added" filler, sized
    ///   up and vertically centered against it (`sideBySideStatsView`) —
    ///   rather than left as a separate full-width block below the row.
    /// - Neither: falls back to the plain placeholder so there's never an
    ///   empty gap next to the thumbnail.
    @ViewBuilder
    private var photoAndStatsRow: some View {
        if hasCaption {
            HStack(alignment: .top, spacing: 12) {
                thumbnail
                    .onTapGesture { showFullPhoto = true }
                noteText
            }
            statsView
        } else if hasStats {
            HStack(alignment: .center, spacing: 12) {
                thumbnail
                    .onTapGesture { showFullPhoto = true }
                sideBySideStatsView
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                thumbnail
                    .onTapGesture { showFullPhoto = true }
                noteText
            }
        }
    }

    // MARK: - Detail Mode (same compact thumbnail-left row as Feed Mode,
    // plus the inline comment thread below)

    /// This used to be a full-width hero photo ("Instagram-style" post).
    /// Rolled back to the same small-thumbnail-left row `feedLayout` uses —
    /// egress and decode cost for a spot's photo should be identical
    /// whether it's shown in the Home feed, the Map drawer's post detail, or
    /// Garage's spot detail, rather than paying for a second, larger
    /// treatment just for these three "detail" call sites. Tapping the
    /// thumbnail still opens the same full-screen `ActivitySpotPhotoViewer`
    /// either way, so nothing about image *expansion* was lost — only the
    /// always-large inline footprint.
    private var detailLayout: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                header
                captionRow
                photoAndStatsRow
                detailFooter
            }
            .padding(.horizontal, 14)
            .padding(.top, 14)
            .padding(.bottom, 12)

            Divider()
                .background(AppColor.border)
                .padding(.horizontal, 14)

            InlineCommentsSection(activityID: spot.id, onTapPerson: onTapPerson, onCommentCountChange: onCommentCountChange)
                .padding(.horizontal, 14)
                .padding(.top, 16)
        }
        .background(AppColor.background)
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: 10) {
            avatar

            // One wrapping Text rather than separate name/action/model
            // pieces in an HStack — an HStack never wraps regardless of
            // lineLimit, so a long name ("Stealth Startup") or model would
            // just get clipped at the trailing edge. This lets the whole
            // phrase flow across up to two lines instead. The name isn't
            // its own tap target here (the avatar already opens the
            // profile) so concatenation doesn't need a per-segment tap
            // like the game-win card's FlowLayout does.
            (
                Text(spot.personName).font(.subheadline.weight(.bold)).foregroundColor(AppColor.textMain)
                + Text(" spotted a ").font(.subheadline).foregroundColor(AppColor.textMuted)
                + Text(spot.displayTitle).font(.subheadline.weight(.bold)).foregroundColor(AppColor.accentRed)
            )
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 8)
        }
    }

    private var avatar: some View {
        ZStack {
            if let avatarURL = spot.avatarURL,
               let url = URL(string: avatarURL)?.supabaseThumbnail(width: 40, height: 40) {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill().clipShape(Circle())
                    } else {
                        initialsBadge
                    }
                }
                .processors([ImageProcessors.Resize(size: CGSize(width: 40, height: 40))])
                .animation(.easeInOut(duration: 0.25))
            } else {
                initialsBadge
            }
        }
        .frame(width: 40, height: 40)
        // `.compositingGroup()` flattens the ZStack/LazyImage content into a
        // single layer *before* the outer `.clipShape(Circle())` masks it —
        // without it, Nuke's content-transition `.animation()` on LazyImage
        // could re-layout the image subview mid-frame in a way that broke
        // out of the circular mask for a flash (square avatar during the
        // fade-in), since the clip was being applied per-sublayer instead of
        // to the composited result.
        .compositingGroup()
        .clipShape(Circle())
        .contentShape(Circle())
        .onTapGesture { onTapPerson?(spot.actorID) }
    }

    private var initialsBadge: some View {
        ZStack {
            AppColor.accentRed
            Text(initials)
                .font(.system(size: 15, weight: .bold))
                .foregroundColor(.black)
        }
    }

    /// Up to two letters ("Priya Nair" → "PN") — matches the design's
    /// two-initial badge rather than `AvatarView`'s single-letter fallback.
    private var initials: String {
        let letters = spot.personName.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    // MARK: - Caption row

    private var captionRow: some View {
        HStack(spacing: 5) {
            Text(spot.timeAgo)
            if let place = spot.spot.locationLabel, !place.isEmpty {
                Text("·")
                Image(systemName: "pin.fill")
                    .font(.system(size: 10, weight: .semibold))
                Text(place)
            }
        }
        .font(.caption.weight(.medium))
        .foregroundColor(AppColor.textFaint)
    }

    // MARK: - Thumbnail

    private let thumbnailSide: CGFloat = 76

    /// Small square thumbnail (Beli-style row layout) rather than a
    /// full-width hero photo — the feed is a list of spots, not a single
    /// photo per screen, so a big image per row was overkill both visually
    /// and for egress.
    @ViewBuilder
    private var thumbnail: some View {
        ZStack {
            if let localImage {
                localImage.resizable().scaledToFill()
            } else if let urlString = spot.spot.imageURL,
               let url = URL(string: urlString)?.supabaseThumbnail(width: 160, height: 160) {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                    } else {
                        SpotPhotoPlaceholder(caption: "SPOT", uppercased: true)
                    }
                }
                // The URL itself now points at Supabase Storage's
                // `render/image` endpoint with width/height/quality params
                // (see `URL.supabaseThumbnail`), so the CDN sends an
                // already-downsized file — this cuts egress at the network
                // layer, unlike an `ImageProcessors.Resize` alone, which
                // only shrinks the image *after* the full-resolution bytes
                // have already been downloaded. The resize processor here
                // just matches the decode target to the thumbnail's actual
                // on-screen size (2x of 76pt) so nothing is decoded larger
                // than it's ever displayed.
                .processors([ImageProcessors.Resize(size: CGSize(width: thumbnailSide * 2, height: thumbnailSide * 2))])
                .animation(.easeInOut(duration: 0.25))
            } else {
                SpotPhotoPlaceholder(caption: "SPOT", uppercased: true)
            }
        }
        .frame(width: thumbnailSide, height: thumbnailSide)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Note

    /// `car_spots` has no dedicated caption column yet — `note` is the
    /// closest existing field (optional, spotter-authored), so it fills
    /// this slot; falls back to a placeholder so the caption line's
    /// typography stays visually anchored even when the spotter didn't
    /// write one. Feed Mode wraps up to two lines (matching the header's
    /// wrapping behavior rather than clipping with an ellipsis); Detail
    /// Mode is the note's dedicated screen, so it's shown in full.
    private var noteText: some View {
        Text(spot.spot.note?.isEmpty == false ? spot.spot.note! : "No notes added for this spot.")
            .font(.subheadline)
            .italic(spot.spot.note?.isEmpty != false)
            .foregroundColor(spot.spot.note?.isEmpty == false ? AppColor.textMuted : AppColor.textFaint)
            .lineLimit(isDetailView ? nil : 2)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Stats

    private var hasCaption: Bool { spot.spot.note?.isEmpty == false }

    /// Mirrors `SpotStatsView`'s own "all three or nothing" gate — used so
    /// Feed Mode's no-caption branch can tell in advance whether it'll
    /// actually have something to show beside the thumbnail, rather than
    /// rendering `sideBySideStatsView` and finding out it drew nothing.
    private var hasStats: Bool {
        spot.spot.carDefinition?.rarityTier != nil
            && spot.spot.carDefinition?.productionStartYear != nil
            && spot.spot.carDefinition?.topSpeedMph != nil
    }

    /// Inline (one line, shares the row with the caption above) when the
    /// spotter wrote a note; stacked (own larger lines) when they didn't
    /// — see `SpotStatsView`. Renders nothing at all for an unmatched spot.
    /// Used by Detail Mode (Map `.postDetail` / Garage), and by Feed Mode
    /// whenever there *is* a caption — see `sideBySideStatsView` for Feed
    /// Mode's no-caption case.
    private var statsView: some View {
        SpotStatsView(
            rarityTier: spot.spot.carDefinition?.rarityTier,
            productionStartYear: spot.spot.carDefinition?.productionStartYear,
            topSpeedMph: spot.spot.carDefinition?.topSpeedMph,
            countryOfOrigin: spot.spot.carDefinition?.countryOfOrigin,
            layout: hasCaption ? .inline : .stacked
        )
    }

    /// Feed Mode's no-caption case only: stats sit beside the thumbnail
    /// (where the "No notes added" placeholder used to go) rather than
    /// below the row, sized up so the block reads closer to the
    /// thumbnail's own height instead of looking small next to it.
    private var sideBySideStatsView: some View {
        SpotStatsView(
            rarityTier: spot.spot.carDefinition?.rarityTier,
            productionStartYear: spot.spot.carDefinition?.productionStartYear,
            topSpeedMph: spot.spot.carDefinition?.topSpeedMph,
            countryOfOrigin: spot.spot.carDefinition?.countryOfOrigin,
            layout: .stacked,
            stackedFont: .callout
        )
    }

    // MARK: - Footer

    private var likeButton: some View {
        SwiftUI.Group {
            if let onToggleLike {
                Button(action: onToggleLike) {
                    HStack(spacing: 5) {
                        Image(systemName: isLiked ? "heart.fill" : "heart")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(isLiked ? AppColor.accentRed : AppColor.textMain)
                        Text("\(likeCount)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(AppColor.textMain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(AppColor.raised)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            likeButton

            Button { if !commentsDisabled { showComments = true } } label: {
                HStack(spacing: 5) {
                    Image(systemName: "bubble.left")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(AppColor.textMain)
                    Text("\(commentCount)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(AppColor.textMain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(AppColor.raised)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)

            Spacer(minLength: 8)

            Text("Tap photo for full view")
                .font(.caption)
                .foregroundColor(AppColor.textFaint)
        }
    }

    /// Detail Mode's footer drops the modal-comments button (the thread is
    /// already inline below, via `InlineCommentsSection`) and the "tap photo
    /// for full view" hint (the photo is already shown at full width) —
    /// just the like control plus a static comment-count readout.
    private var detailFooter: some View {
        HStack(spacing: 8) {
            likeButton

            HStack(spacing: 5) {
                Image(systemName: "bubble.left")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(AppColor.textMain)
                Text("\(commentCount)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppColor.textMain)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(AppColor.raised)
            .clipShape(Capsule())

            Spacer(minLength: 8)
        }
    }
}

// MARK: - Full-screen photo viewer

/// The "detailed spot view" opened by tapping the card's thumbnail — the
/// full-resolution photo centered on screen with its caption directly
/// underneath, a top-right close button, and a tap-anywhere-outside-the-
/// photo-to-dismiss background. Not Garage's `CarDetailView` info page
/// (that one has make/model/location sections; this is a quick-look).
struct ActivitySpotPhotoViewer: View {
    let spot: SpotActivity
    /// See `ActivityCarSpotCard.localImage` — same bundled-asset override,
    /// threaded through so onboarding's zoom view doesn't try a remote fetch.
    var localImage: Image? = nil
    @Environment(\.dismiss) private var dismiss

    /// Resolved once (locally rendered from `localImage`, or fetched via
    /// Nuke's imperative `ImagePipeline`) so `ZoomableImageView` — the UIKit
    /// zoom surface below — always has a concrete `UIImage` to size its
    /// pinch/pan math against, rather than an async SwiftUI image view.
    /// `nil` covers both "still loading" and "failed/no photo", same as the
    /// old `LazyImage` placeholder branch did.
    @State private var resolvedImage: UIImage?

    private let photoBoxHeight: CGFloat = 420
    private let maxZoomScale: CGFloat = 3.0

    var body: some View {
        ZStack {
            // Tapping anywhere on the black background dismisses; `photo`
            // below is a real UIKit subview (`ZoomableImageView`), which —
            // simply by existing as an opaque view in the hierarchy —
            // already blocks a tap on the photo from falling through to
            // this scrim, without needing an explicit no-op gesture the way
            // the old pure-SwiftUI version did.
            Color.black.ignoresSafeArea()
                .onTapGesture { dismiss() }

            VStack(spacing: 14) {
                Spacer(minLength: 0)

                photo

                captionText
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 32)

                Spacer(minLength: 0)
            }

            closeButton
        }
        .statusBarHidden()
        .task { await loadImageIfNeeded() }
    }

    @ViewBuilder
    private var photo: some View {
        SwiftUI.Group {
            if let resolvedImage {
                ZoomableImageView(image: resolvedImage, maxScale: maxZoomScale)
            } else {
                SpotPhotoPlaceholder(caption: "full spotted photo", uppercased: false)
            }
        }
        .frame(height: photoBoxHeight)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    @MainActor
    private func loadImageIfNeeded() async {
        if let localImage {
            // `ImageRenderer` rasterizes the bundled SwiftUI `Image` at its
            // own intrinsic (native asset) size — the only public way to
            // get a `UIImage` back out of an opaque `Image` value.
            resolvedImage = ImageRenderer(content: localImage).uiImage
            return
        }
        guard let urlString = spot.spot.imageURL,
              let url = URL(string: urlString)?.supabaseThumbnail(width: 700, height: 700, quality: 80, resize: .contain)
        else { return }
        // Same capped/resized URL the old `LazyImage` call used — still
        // routed through Nuke's shared pipeline, so this shares its cache
        // with every other Nuke-backed image in the app.
        resolvedImage = try? await ImagePipeline.shared.image(for: url)
    }

    private var closeButton: some View {
        VStack {
            HStack {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 30, height: 30)
                        .background(Color.white.opacity(0.15))
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.top, 12)
        .padding(.trailing, 16)
    }

    private var captionText: Text {
        var text = Text(spot.personName).font(.subheadline.weight(.bold)).foregroundColor(.white)
            + Text(" spotted a ").font(.subheadline).foregroundColor(.white.opacity(0.7))
            + Text(spot.displayTitle).font(.subheadline.weight(.bold)).foregroundColor(AppColor.accentRed)
        if let place = spot.spot.locationLabel, !place.isEmpty {
            text = text + Text(" in \(place)").font(.subheadline).foregroundColor(.white.opacity(0.7))
        }
        return text
    }
}

// MARK: - Zoomable photo (UIKit bridge)

/// `UIViewRepresentable` wrapper around `ZoomableImageContainerView` — real
/// `UIPinchGestureRecognizer`/`UIPanGestureRecognizer`/`UITapGestureRecognizer`
/// instances so pinch/double-tap can anchor to true touch coordinates
/// (`location(in:)`), which SwiftUI's `MagnificationGesture` never exposes.
struct ZoomableImageView: UIViewRepresentable {
    let image: UIImage
    var maxScale: CGFloat = 3.0

    func makeUIView(context: Context) -> ZoomableImageContainerView {
        let view = ZoomableImageContainerView(maxScale: maxScale)
        view.setImage(image)
        return view
    }

    func updateUIView(_ uiView: ZoomableImageContainerView, context: Context) {
        uiView.maxScale = maxScale
        uiView.setImage(image)
    }
}

/// Hosts a single `UIImageView` and owns its own `scale`/`offset` — the
/// same conceptual model `ActivitySpotPhotoViewer` used with SwiftUI's
/// `scaleEffect`/`.offset` before this was ported to UIKit, just now driven
/// by gesture recognizers that report real touch locations. Deliberately
/// frame-based rather than Auto Layout: `imageView`'s frame is set once
/// (`layoutSubviews`), then only its `.transform`/`.center` are touched
/// from gestures afterward — Auto Layout constraints would fight a
/// transform-driven `.center` on every layout pass.
final class ZoomableImageContainerView: UIView, UIGestureRecognizerDelegate {
    var maxScale: CGFloat

    private let imageView = UIImageView()
    private var scale: CGFloat = 1
    private var offset: CGPoint = .zero
    private var didLayoutImageView = false

    /// Baseline recorded once at the start of a pinch so the whole gesture
    /// resolves relative to it (mirrors `MagnificationGesture`'s `lastScale`
    /// bookkeeping from the earlier pure-SwiftUI version).
    private var pinchStartScale: CGFloat = 1

    private let doubleTapScale: CGFloat = 2.5

    init(maxScale: CGFloat) {
        self.maxScale = maxScale
        super.init(frame: .zero)
        clipsToBounds = true

        imageView.contentMode = .scaleAspectFit
        imageView.isUserInteractionEnabled = true
        addSubview(imageView)

        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        pinch.delegate = self
        addGestureRecognizer(pinch)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.minimumNumberOfTouches = 1
        pan.delegate = self
        addGestureRecognizer(pan)

        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // Sized once against the container's own bounds; every zoom/pan
        // update after that only touches `.transform`/`.center`, never the
        // frame, so an in-progress gesture never gets stomped by a later
        // layout pass.
        guard !didLayoutImageView, bounds.width > 0, bounds.height > 0 else { return }
        imageView.frame = bounds
        didLayoutImageView = true
    }

    func setImage(_ image: UIImage) {
        guard imageView.image !== image else { return }
        imageView.image = image
        scale = 1
        offset = .zero
        applyTransform()
    }

    // MARK: - Simultaneous recognition

    /// Lets pinch and pan drive the same transform at once — a two-finger
    /// zoom-and-drag should read as one continuous gesture, not a sequence
    /// of separate ones.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    // MARK: - Pinch (centroid-anchored)

    @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        switch recognizer.state {
        case .began:
            pinchStartScale = scale

        case .changed:
            let anchor = recognizer.location(in: self)
            let newScale = min(max(pinchStartScale * recognizer.scale, 1), maxScale)
            offset = anchoredOffset(forNewScale: newScale, anchor: anchor)
            scale = newScale
            applyTransform()

        case .ended, .cancelled, .failed:
            snapToBoundsIfNeeded()

        default:
            break
        }
    }

    // MARK: - Pan (zoomed-in only)

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        guard scale > 1 else { return }
        switch recognizer.state {
        case .changed:
            let delta = recognizer.translation(in: self)
            recognizer.setTranslation(.zero, in: self)
            offset = clampedOffset(CGPoint(x: offset.x + delta.x, y: offset.y + delta.y), scale: scale)
            applyTransform()

        case .ended, .cancelled, .failed:
            snapToBoundsIfNeeded()

        default:
            break
        }
    }

    // MARK: - Double tap (touch-anchored)

    @objc private func handleDoubleTap(_ recognizer: UITapGestureRecognizer) {
        let anchor = recognizer.location(in: self)
        let targetScale: CGFloat = scale > 1 ? 1 : doubleTapScale
        let targetOffset = targetScale > 1 ? anchoredOffset(forNewScale: targetScale, anchor: anchor) : .zero

        UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
            self.scale = targetScale
            self.offset = targetOffset
            self.applyTransform()
        }
    }

    // MARK: - Shared math

    /// Solves for the offset that keeps the content point currently under
    /// `anchor` fixed on screen as scale changes from the current `scale`
    /// to `newScale` — the same "zoom toward touch, not toward center"
    /// formula for both live pinch and double-tap, just fed a live
    /// recognizer-reported centroid in the pinch case and a tap location in
    /// the double-tap case.
    private func anchoredOffset(forNewScale newScale: CGFloat, anchor: CGPoint) -> CGPoint {
        let boundsCenter = CGPoint(x: bounds.midX, y: bounds.midY)
        // Content-space vector (at scale 1) currently sitting under the anchor.
        let contentVector = CGPoint(
            x: (anchor.x - boundsCenter.x - offset.x) / scale,
            y: (anchor.y - boundsCenter.y - offset.y) / scale
        )
        let proposed = CGPoint(
            x: anchor.x - boundsCenter.x - contentVector.x * newScale,
            y: anchor.y - boundsCenter.y - contentVector.y * newScale
        )
        return clampedOffset(proposed, scale: newScale)
    }

    /// Springs back to a clean 1.0x/centered state once a gesture ends at
    /// (or below) the zoomed-out floor, rather than leaving a fractional
    /// scale or a stray offset with nothing zoomed in to justify it.
    private func snapToBoundsIfNeeded() {
        guard scale <= 1 else { return }
        UIView.animate(withDuration: 0.2) {
            self.scale = 1
            self.offset = .zero
            self.applyTransform()
        }
    }

    private func applyTransform() {
        let boundsCenter = CGPoint(x: bounds.midX, y: bounds.midY)
        imageView.transform = CGAffineTransform(scaleX: scale, y: scale)
        imageView.center = CGPoint(x: boundsCenter.x + offset.x, y: boundsCenter.y + offset.y)
    }

    /// Bounds panning to the actual `.scaleAspectFit`-rendered image rect
    /// (not just the container box) — since the real pixel size is known
    /// synchronously here (unlike the async SwiftUI/Nuke loading path),
    /// this clamps against the image's true on-screen bounds rather than
    /// approximating with the container's own frame.
    private func clampedOffset(_ proposed: CGPoint, scale: CGFloat) -> CGPoint {
        guard let image = imageView.image, image.size.width > 0, image.size.height > 0 else { return .zero }
        let containerSize = bounds.size
        guard containerSize.width > 0, containerSize.height > 0 else { return .zero }

        let imageAspect = image.size.width / image.size.height
        let containerAspect = containerSize.width / containerSize.height
        let fittedSize: CGSize
        if imageAspect > containerAspect {
            fittedSize = CGSize(width: containerSize.width, height: containerSize.width / imageAspect)
        } else {
            fittedSize = CGSize(width: containerSize.height * imageAspect, height: containerSize.height)
        }

        let maxX = max(0, (fittedSize.width * scale - containerSize.width) / 2)
        let maxY = max(0, (fittedSize.height * scale - containerSize.height) / 2)
        return CGPoint(
            x: min(max(proposed.x, -maxX), maxX),
            y: min(max(proposed.y, -maxY), maxY)
        )
    }
}

// MARK: - Placeholder

/// Diagonal-stripe "image slot" placeholder, standing in for a spot photo
/// that hasn't loaded (or doesn't exist) — matches the redesign's
/// placeholder treatment at both card and full-screen size.
///
/// Uses the system monospaced font as a stand-in for the design's
/// 'JetBrains Mono' — that font isn't bundled in the app (no font files or
/// `UIAppFonts` entries anywhere in the project), and adding a new bundled
/// font is a bigger, separate change than this view warrants.
struct SpotPhotoPlaceholder: View {
    let caption: String
    var uppercased: Bool = true

    var body: some View {
        ZStack {
            AppColor.raised
            Canvas { context, size in
                let spacing: CGFloat = 18
                var x: CGFloat = -size.height
                while x < size.width {
                    var path = Path()
                    path.move(to: CGPoint(x: x, y: size.height))
                    path.addLine(to: CGPoint(x: x + size.height, y: 0))
                    context.stroke(path, with: .color(AppColor.border.opacity(0.6)), lineWidth: 6)
                    x += spacing
                }
            }
            Text(uppercased ? caption.uppercased() : caption)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .tracking(2)
                .foregroundColor(AppColor.accentRed)
        }
    }
}

#Preview("Feed Mode") {
    ScrollView {
        VStack(spacing: 16) {
            ForEach(HomeSampleData.activity) { item in
                if case .spot(let spot) = item {
                    ActivityCarSpotCard(spot: spot, likeCount: 87, isLiked: true)
                }
            }
        }
        .padding()
    }
    .background(AppColor.background)
}

#Preview("Detail Mode") {
    ScrollView {
        if case .spot(let spot) = HomeSampleData.activity.first(where: {
            if case .spot = $0 { return true } else { return false }
        }) {
            ActivityCarSpotCard(spot: spot, likeCount: 87, isLiked: true, commentCount: 3, isDetailView: true)
        }
    }
    .background(AppColor.background)
}
