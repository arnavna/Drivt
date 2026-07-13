import SwiftUI
import NukeUI
import Nuke

/// Shared circular avatar — profile image when available, initials
/// fallback otherwise (never a generic person glyph, so every avatar
/// reads as "this specific person" even before their photo loads).
/// Optionally tappable via `onTap`, so call sites that shouldn't open a
/// profile preview (e.g. a row whose own tap already means something
/// else, like toggling selection) can simply omit it.
struct AvatarView: View {
    let displayName: String?
    let username: String?
    let avatarURL: String?
    var size: CGFloat = 36
    var onTap: (() -> Void)? = nil

    /// Up to two letters ("Priya Nair" → "PN") — the standard initials
    /// convention used throughout the app (see `ActivityCarSpotCard.initials`).
    private var initials: String {
        let source = displayName ?? username ?? ""
        let letters = source.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    var body: some View {
        SwiftUI.Group {
            if let onTap {
                shape.contentShape(Circle()).onTapGesture(perform: onTap)
            } else {
                shape
            }
        }
    }

    private var shape: some View {
        content
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay(Circle().stroke(AppColor.border, lineWidth: 1))
    }

    @ViewBuilder
    private var content: some View {
        ZStack {
            AppColor.raised
            if let avatarURL, let url = URL(string: avatarURL)?.supabaseThumbnail(width: Int(size), height: Int(size)) {
                LazyImage(url: url) { state in
                    if let image = state.image {
                        image.resizable().scaledToFill()
                    } else {
                        initialsLabel
                    }
                }
                // Decode at the size this avatar actually renders at, not
                // whatever resolution the source photo happens to be — a
                // 36pt avatar has no business decoding a 1600px image into
                // RAM. `size` is dynamic per call site, so the target scales
                // with it instead of a single hardcoded constant.
                .processors([ImageProcessors.Resize(size: CGSize(width: size, height: size))])
                .animation(.easeInOut(duration: 0.25))
            } else {
                initialsLabel
            }
        }
    }

    private var initialsLabel: some View {
        Text(initials)
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundColor(AppColor.textMain)
    }
}

extension AvatarView {
    /// Convenience initializer from an existing `Profile`.
    init(profile: Profile, size: CGFloat = 36, onTap: (() -> Void)? = nil) {
        self.init(
            displayName: profile.displayName,
            username: profile.username,
            avatarURL: profile.avatarURL,
            size: size,
            onTap: onTap
        )
    }
}

#Preview {
    VStack(spacing: 16) {
        AvatarView(displayName: "Jane Doe", username: "jdoe", avatarURL: nil, size: 52)
        AvatarView(displayName: nil, username: "arn", avatarURL: nil, size: 36)
        AvatarView(displayName: "Rohan", username: nil, avatarURL: nil, size: 36, onTap: {})
    }
    .padding(24)
    .background(AppColor.background)
}
