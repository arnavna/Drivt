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

struct ActivityCarSpotCard: View {
    let spot: SpotActivity
    var likeCount: Int = 0
    var isLiked: Bool = false
    /// `nil` hides the heart button entirely (e.g. while a like summary
    /// hasn't loaded yet) rather than showing a dead control.
    var onToggleLike: (() -> Void)? = nil
    var onTapPerson: ((UUID) -> Void)? = nil

    @State private var showFullPhoto = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            captionRow
            photo
                .onTapGesture { showFullPhoto = true }
            noteText
            footer
        }
        .padding(14)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(AppColor.border, lineWidth: 1))
        .fullScreenCover(isPresented: $showFullPhoto) {
            ActivitySpotPhotoViewer(spot: spot)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 10) {
            avatar

            HStack(spacing: 4) {
                Button {
                    onTapPerson?(spot.actorID)
                } label: {
                    Text(spot.personName)
                        .font(.subheadline.weight(.bold))
                        .foregroundColor(AppColor.textMain)
                }
                .buttonStyle(.plain)

                Text("spotted a")
                    .font(.subheadline)
                    .foregroundColor(AppColor.textMuted)

                Text(spot.displayTitle)
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(AppColor.brakeOrange)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Image(systemName: "ellipsis")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(AppColor.textFaint)
        }
    }

    private var avatar: some View {
        ZStack {
            if let avatarURL = spot.avatarURL, let url = URL(string: avatarURL) {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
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
        .clipShape(Circle())
        .contentShape(Circle())
        .onTapGesture { onTapPerson?(spot.actorID) }
    }

    private var initialsBadge: some View {
        ZStack {
            AppColor.brakeOrange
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
                Image(systemName: "mappin")
                    .font(.system(size: 10, weight: .semibold))
                Text(place)
            }
        }
        .font(.caption.weight(.medium))
        .foregroundColor(AppColor.textFaint)
    }

    // MARK: - Photo

    @ViewBuilder
    private var photo: some View {
        ZStack {
            if let urlString = spot.spot.imageURL, let url = URL(string: urlString) {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                    } else {
                        SpotPhotoPlaceholder(caption: "SPOTTED PHOTO")
                    }
                }
                // Sized to the card's actual on-screen footprint at ~2x —
                // one resize spec means every appearance of this same URL
                // (feed re-renders, pull-to-refresh, realtime updates)
                // resolves to the same Nuke cache key instead of re-decoding
                // or re-downloading, and Nuke's default pipeline honors the
                // response's Cache-Control headers from Supabase Storage's
                // CDN, so a re-appear within the object's max-age is a
                // disk-cache hit rather than a network egress.
                .processors([ImageProcessors.Resize(size: CGSize(width: 700, height: 700))])
                .animation(.easeInOut(duration: 0.25))
            } else {
                SpotPhotoPlaceholder(caption: "SPOTTED PHOTO")
            }
        }
        .frame(height: 320)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(AppColor.border, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 16))
    }

    // MARK: - Note

    /// `car_spots` has no dedicated caption column yet — `note` is the
    /// closest existing field (optional, spotter-authored), so it fills
    /// this slot; falls back to a placeholder so the caption line's
    /// typography stays visually anchored even when the spotter didn't
    /// write one.
    private var noteText: some View {
        Text(spot.spot.note?.isEmpty == false ? spot.spot.note! : "No notes added for this spot.")
            .font(.subheadline)
            .italic(spot.spot.note?.isEmpty != false)
            .foregroundColor(spot.spot.note?.isEmpty == false ? AppColor.textMuted : AppColor.textFaint)
            .lineLimit(2)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack {
            if let onToggleLike {
                Button(action: onToggleLike) {
                    HStack(spacing: 5) {
                        Image(systemName: isLiked ? "heart.fill" : "heart")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(isLiked ? AppColor.brakeOrange : AppColor.textMain)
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

            Spacer(minLength: 8)

            Text("Tap photo for full view")
                .font(.caption)
                .foregroundColor(AppColor.textFaint)
        }
    }
}

// MARK: - Full-screen photo viewer

/// The "detailed spot view" opened by tapping the card's photo — a plain
/// full-bleed photo with a bottom identity bar and a close button, not
/// Garage's `CarDetailView` info page (that one has make/model/location
/// sections; this is a quick-look, matching the redesign's second screen).
struct ActivitySpotPhotoViewer: View {
    let spot: SpotActivity
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.ignoresSafeArea()
            photo.ignoresSafeArea()
            bottomBar
        }
        .statusBarHidden()
    }

    @ViewBuilder
    private var photo: some View {
        if let urlString = spot.spot.imageURL, let url = URL(string: urlString) {
            LazyImage(url: url) { state in
                if let image = state.image {
                    image.resizable().scaledToFit()
                } else {
                    SpotPhotoPlaceholder(caption: "full spotted photo", uppercased: false)
                }
            }
            .animation(.easeInOut(duration: 0.25))
        } else {
            SpotPhotoPlaceholder(caption: "full spotted photo", uppercased: false)
        }
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            captionText
                .lineLimit(2)

            Spacer(minLength: 8)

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
        .padding(16)
        .background(Color.black.opacity(0.85))
    }

    private var captionText: Text {
        var text = Text(spot.personName).font(.subheadline.weight(.bold)).foregroundColor(.white)
            + Text(" spotted a ").font(.subheadline).foregroundColor(.white.opacity(0.7))
            + Text(spot.displayTitle).font(.subheadline.weight(.bold)).foregroundColor(AppColor.brakeOrange)
        if let place = spot.spot.locationLabel, !place.isEmpty {
            text = text + Text(" in \(place)").font(.subheadline).foregroundColor(.white.opacity(0.7))
        }
        return text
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
private struct SpotPhotoPlaceholder: View {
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
                .foregroundColor(AppColor.brakeOrange)
        }
    }
}

#Preview {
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
