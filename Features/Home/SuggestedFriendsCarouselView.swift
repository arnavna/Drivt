//
//  SuggestedFriendsCarouselView.swift
//  Apex
//
//  Home page "Suggested Friends" carousel: a horizontal row of suggested
//  in-app users (avatar, name, context snippet, Add button), falling back to
//  an empty-state banner (styled like `HomeGameBannerView`'s EmptyGameBanner)
//  with a "Invite others" button that triggers the native Share Sheet.
//
//  Standalone for now — driven by mock data below so the UI and share sheet
//  can be reviewed before wiring to `HomeSocialViewModel` / `FriendService`.
//

import SwiftUI
import UIKit

// MARK: - Model

struct SuggestedFriendSuggestion: Identifiable {
    let id: UUID
    let name: String
    let avatarURL: URL?
    /// e.g. "3 mutual friends", "Joined last week"
    let contextSnippet: String
}

// MARK: - Carousel

struct SuggestedFriendsCarouselView: View {
    let suggestions: [SuggestedFriendSuggestion]
    let pendingIDs: Set<UUID>
    let onAdd: (SuggestedFriendSuggestion) -> Void
    let onInviteOthers: () -> Void
    var onTapAvatar: (UUID) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Suggested Friends")
                .font(.system(.headline, weight: .semibold))
                .foregroundColor(AppColor.textMain)

            if suggestions.isEmpty {
                NoSuggestionsBanner(onInviteOthers: onInviteOthers)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        InviteFriendsCard(onInviteOthers: onInviteOthers)

                        ForEach(suggestions) { suggestion in
                            SuggestedFriendCard(
                                suggestion: suggestion,
                                isPending: pendingIDs.contains(suggestion.id),
                                onAdd: { onAdd(suggestion) },
                                onTapAvatar: { onTapAvatar(suggestion.id) }
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}

// MARK: - Suggested friend card

private struct SuggestedFriendCard: View {
    let suggestion: SuggestedFriendSuggestion
    let isPending: Bool
    let onAdd: () -> Void
    let onTapAvatar: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Button(action: onTapAvatar) {
                SuggestedAvatarView(name: suggestion.name, url: suggestion.avatarURL)
            }
            .buttonStyle(.plain)
            .frame(height: 60)

            VStack(spacing: 2) {
                Text(suggestion.name)
                    .font(.system(.subheadline, weight: .medium))
                    .foregroundColor(AppColor.textMain)
                    .lineLimit(1)

                Text(suggestion.contextSnippet)
                    .font(.system(.caption2))
                    .foregroundColor(AppColor.textFaint)
                    .lineLimit(1)
            }
            .frame(height: 40, alignment: .top)

            Spacer(minLength: 0)

            Button(action: onAdd) {
                Text(isPending ? "Pending" : "Add")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundColor(isPending ? AppColor.textMuted : .white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(isPending ? AppColor.raised : AppColor.garageBlue)
                    .clipShape(Capsule())
            }
            .disabled(isPending)
        }
        .padding(.top, 14)
        .padding(.bottom, 14)
        .padding(.horizontal, 12)
        .frame(width: 120, height: 174)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
    }
}

// MARK: - Invite card

/// Prepended to the front of the carousel (when suggestions are present) as
/// a persistent "bring your own friends" affordance, matching the layout of
/// `SuggestedFriendCard` but swapping the avatar for an add-person icon, the
/// name for static "Invite Others" copy, and the Add button for a share
/// action that reuses the same `onInviteOthers` callback as the empty state.
private struct InviteFriendsCard: View {
    let onInviteOthers: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().fill(AppColor.raised).frame(width: 52, height: 52)
                Image(systemName: "person.badge.plus")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(AppColor.textMuted)
            }
            .frame(height: 60)

            VStack(spacing: 2) {
                Text("Invite\nOthers")
                    .font(.system(.subheadline, weight: .medium))
                    .foregroundColor(AppColor.textMain)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(height: 40, alignment: .top)

            Spacer(minLength: 0)

            Button(action: onInviteOthers) {
                Text("Share Link")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(AppColor.garageBlue)
                    .clipShape(Capsule())
            }
        }
        .padding(.top, 14)
        .padding(.bottom, 14)
        .padding(.horizontal, 8)
        .frame(width: 120, height: 174)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
    }
}

private struct SuggestedAvatarView: View {
    let name: String
    let url: URL?

    private var initials: String {
        let parts = name.split(separator: " ")
        let letters = parts.prefix(2).compactMap { $0.first }
        return String(letters).uppercased()
    }

    var body: some View {
        ZStack {
            Circle().fill(AppColor.raised).frame(width: 52, height: 52)
            if let url {
                AsyncImage(url: url) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Text(initials)
                        .font(.system(.title3, weight: .semibold))
                        .foregroundColor(AppColor.textMuted)
                }
                .frame(width: 52, height: 52)
                .clipShape(Circle())
            } else {
                Text(initials)
                    .font(.system(.title3, weight: .semibold))
                    .foregroundColor(AppColor.textMuted)
            }
        }
    }
}

// MARK: - Empty state banner

private struct NoSuggestionsBanner: View {
    let onInviteOthers: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    LinearGradient(
                        colors: [AppColor.garageBlue, Color(hex: 0x1F3E8C)],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    )
                    Image(systemName: "person.2.fill")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(.white)
                }
                .frame(width: 44, height: 44)
                .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    Text("Find your crew")
                        .font(.system(size: 17, weight: .heavy))
                        .foregroundStyle(AppColor.textMain)
                    Text("Share your invite link to get your friends on the app.")
                        .font(.caption)
                        .foregroundStyle(AppColor.textMuted)
                }
                Spacer()
            }

            Button(action: onInviteOthers) {
                HStack(spacing: 8) {
                    Text("Share Link")
                        .font(.system(size: 15, weight: .heavy))
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 13)
                .background(AppColor.garageBlue)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .background {
            ZStack {
                Color(hex: 0x0C1420)
                LinearGradient(
                    colors: [AppColor.garageBlue.opacity(0.22), Color.white.opacity(0.02)],
                    startPoint: .topLeading, endPoint: .bottom
                )
                Circle()
                    .fill(AppColor.garageBlue)
                    .frame(width: 160, height: 160)
                    .blur(radius: 46)
                    .opacity(0.3)
                    .offset(x: 90, y: -60)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AppColor.border, lineWidth: 1)
        )
    }
}

// MARK: - Share Sheet (UIActivityViewController wrapper)

struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

// MARK: - Mock data (for preview / pre-wiring testing)

enum SuggestedFriendsMockData {
    static let suggestions: [SuggestedFriendSuggestion] = [
        SuggestedFriendSuggestion(
            id: UUID(), name: "Maya Chen", avatarURL: nil,
            contextSnippet: "4 mutual friends"
        ),
        SuggestedFriendSuggestion(
            id: UUID(), name: "Derek Osei", avatarURL: nil,
            contextSnippet: "In Olney Drivers"
        ),
        SuggestedFriendSuggestion(
            id: UUID(), name: "Priya Nair", avatarURL: nil,
            contextSnippet: "2 mutual friends"
        ),
        SuggestedFriendSuggestion(
            id: UUID(), name: "Jonah Kim", avatarURL: nil,
            contextSnippet: "Joined last week"
        )
    ]

    static let inviteShareText = "Hey! Join me on Apex...[link]"
}

// MARK: - Previews

private struct SuggestedFriendsCarouselPreviewHost: View {
    let startEmpty: Bool
    @State private var suggestions: [SuggestedFriendSuggestion]
    @State private var pendingIDs: Set<UUID> = []
    @State private var showShareSheet = false

    init(startEmpty: Bool) {
        self.startEmpty = startEmpty
        _suggestions = State(initialValue: startEmpty ? [] : SuggestedFriendsMockData.suggestions)
    }

    var body: some View {
        SuggestedFriendsCarouselView(
            suggestions: suggestions,
            pendingIDs: pendingIDs,
            onAdd: { suggestion in pendingIDs.insert(suggestion.id) },
            onInviteOthers: { showShareSheet = true }
        )
        .padding()
        .background(AppColor.background)
        .sheet(isPresented: $showShareSheet) {
            ShareSheet(activityItems: [SuggestedFriendsMockData.inviteShareText])
        }
    }
}

#Preview("With suggestions") {
    SuggestedFriendsCarouselPreviewHost(startEmpty: false)
}

#Preview("Empty state") {
    SuggestedFriendsCarouselPreviewHost(startEmpty: true)
}
