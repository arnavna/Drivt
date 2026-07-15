import SwiftUI

private extension Profile {
    var initials: String {
        let name = displayName ?? username ?? ""
        let letters = name.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }
    var label: String {
        displayName ?? username ?? "Unknown"
    }
}

struct NotificationCenterView: View {
    @StateObject private var viewModel = NotificationCenterViewModel()
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var auth: AuthService
    @State private var previewedUserID: UUID?
    @State private var showInviteShareSheet = false

    /// Fired whenever the local unread count changes (a row read, mark-all,
    /// a fresh load) so `HomeView` can mirror it onto the bell badge without
    /// re-querying the count itself when this sheet dismisses.
    var onUnreadCountChange: ((Int) -> Void)? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    SearchSection(
                        query:        $viewModel.searchQuery,
                        results:      viewModel.searchResults,
                        sentIDs:      viewModel.sentRequestIDs,
                        isSearching:  viewModel.isSearching,
                        onSearch:     { Task { await viewModel.search() } },
                        onSend:       { p in Task { await viewModel.sendRequest(to: p) } },
                        onSelectProfile: { previewedUserID = $0 }
                    )

                    IncomingSection(
                        requests:  viewModel.incomingRequests,
                        isLoading: viewModel.isLoading,
                        onAccept:  { r in Task { await viewModel.acceptRequest(r) } },
                        onDecline: { r in Task { await viewModel.declineRequest(r) } },
                        onSelectProfile: { previewedUserID = $0 },
                        onInviteOthers: { showInviteShareSheet = true }
                    )

                    NotificationsSection(
                        newNotifications: viewModel.newNotifications,
                        readSections:     viewModel.readNotificationSections,
                        unreadCount:      viewModel.unreadCount,
                        isLoading:        viewModel.isLoading,
                        onSelectActor:    { previewedUserID = $0 },
                        onTapNotification: { handleTap($0) },
                        onMarkAllRead:    { Task { await viewModel.markAllAsRead() } }
                    )
                }
                .padding(.top, 12)
                .padding(.bottom, 40)
            }
            .padding(.horizontal, 16)
            .refreshable { await viewModel.refresh() }
            .background(AppColor.background)
            .navigationTitle("Notifications")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await viewModel.load() }
            .onChange(of: viewModel.unreadCount) { _, newValue in
                onUnreadCountChange?(newValue)
            }
            .alert("Error", isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { viewModel.errorMessage = nil }
            } message: {
                Text(viewModel.errorMessage ?? "")
            }
            .sheet(item: $previewedUserID) { userID in
                ProfilePreviewView(userID: userID)
            }
            .sheet(isPresented: $showInviteShareSheet) {
                if let referrerID = auth.currentUserID {
                    ShareSheet(activityItems: [inviteMessage(referrerID: referrerID)])
                        .presentationDetents([.medium, .large])
                }
            }
        }
    }

    /// Matches `HomeSocialViewModel.inviteMessage(referrerID:)` — same link,
    /// same copy, so the two invite entry points never diverge.
    private func inviteMessage(referrerID: UUID) -> String {
        "Hey! Join me on Apex -- the car social app for local drives and car meets.\n\n\(ReferralService.inviteLinkHTTPS(referrerID: referrerID).absoluteString)"
    }

    /// Optimistic mark-as-read fires immediately alongside routing — the two
    /// are independent (routing doesn't wait on the network write), matching
    /// the "zero perceptible lag" requirement for the tap.
    private func handleTap(_ notification: NotificationFeedEntry) {
        Task { await viewModel.markRead(notification) }
        route(notification)
    }

    /// Destination per notification `type`. `gameWon`/`gameInvite`/
    /// `gameInviteAccepted`/`friendPositionChange` all carry a `game_id` and
    /// go through the existing cross-tab `AppRouter.showGame` hook (see
    /// `HomeGameBannerView` for the same pattern) — this sheet dismisses
    /// itself first so the tab switch is actually visible underneath.
    /// `friendRequest`/`friendRequestAccepted` open the actor's profile.
    /// The remaining types (`carSpotted`, `spotLiked`, `spotCommented`,
    /// `groupInvite`, `groupRequestAccepted`) have no destination view
    /// confirmed reachable from Home yet, so they fall back to the actor's
    /// profile too rather than being a dead tap.
    private func route(_ notification: NotificationFeedEntry) {
        switch notification.type {
        case .gameWon, .gameInvite, .gameInviteAccepted, .friendPositionChange:
            guard let gameID = notification.gameID else { return }
            dismiss()
            router.showGame(gameID)

        case .friendRequest, .friendRequestAccepted,
             .carSpotted, .spotLiked, .spotCommented,
             .groupInvite, .groupRequestAccepted:
            guard let actorID = notification.actorID else { return }
            previewedUserID = actorID
        }
    }
}

// MARK: - Search by username

private struct SearchSection: View {
    @Binding var query: String
    let results:     [Profile]
    let sentIDs:     Set<UUID>
    let isSearching: Bool
    let onSearch:    () -> Void
    let onSend:      (Profile) -> Void
    let onSelectProfile: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a Friend")
                .font(.system(.headline, weight: .semibold))
                .foregroundColor(AppColor.textMain)

            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundColor(AppColor.textFaint)
                TextField("Search by username", text: $query)
                    .foregroundColor(AppColor.textMain)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .onSubmit(onSearch)
                    .onChange(of: query) { _, _ in onSearch() }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(AppColor.raised)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))

            if isSearching {
                HStack(spacing: 8) {
                    ProgressView().tint(AppColor.textFaint)
                    Text("Searching…")
                        .font(.system(.caption))
                        .foregroundColor(AppColor.textFaint)
                }
                .padding(.vertical, 4)
            } else if !results.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, profile in
                        SearchResultRow(
                            profile:   profile,
                            isPending: sentIDs.contains(profile.id),
                            onTapAvatar: { onSelectProfile(profile.id) },
                            onSend:    { onSend(profile) }
                        )
                        if index < results.count - 1 {
                            Divider().background(AppColor.border).padding(.leading, 54)
                        }
                    }
                }
                .background(AppColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
            } else if !query.trimmingCharacters(in: .whitespaces).isEmpty {
                Text("No users found.")
                    .font(.system(.subheadline))
                    .foregroundColor(AppColor.textFaint)
                    .padding(.vertical, 8)
            }
        }
    }
}

private struct SearchResultRow: View {
    let profile:   Profile
    let isPending: Bool
    let onTapAvatar: () -> Void
    let onSend:    () -> Void

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(profile: profile, size: 38, onTap: onTapAvatar)

            Text(profile.label)
                .font(.system(.subheadline, weight: .semibold))
                .foregroundColor(AppColor.textMain)

            Spacer()

            Button(action: onSend) {
                Text(isPending ? "Sent" : "Add")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundColor(isPending ? AppColor.textMuted : .white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(isPending ? AppColor.raised : AppColor.brakeOrange)
                    .clipShape(Capsule())
            }
            .disabled(isPending)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }
}

// MARK: - Incoming requests

private struct IncomingSection: View {
    let requests:  [IncomingRequest]
    let isLoading: Bool
    let onAccept:  (IncomingRequest) -> Void
    let onDecline: (IncomingRequest) -> Void
    let onSelectProfile: (UUID) -> Void
    let onInviteOthers: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Incoming")
                .font(.system(.headline, weight: .semibold))
                .foregroundColor(AppColor.textMain)

            if isLoading {
                HStack(spacing: 8) {
                    ProgressView().tint(AppColor.textFaint)
                    Text("Loading…")
                        .font(.system(.caption))
                        .foregroundColor(AppColor.textFaint)
                }
                .padding(.vertical, 8)
            } else if requests.isEmpty {
                EmptyStateCard(icon: "person.badge.plus", message: "No incoming requests. Invite other friends with your share link.") {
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
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(requests.enumerated()), id: \.element.id) { index, req in
                        IncomingRow(
                            request:   req,
                            onTapAvatar: { onSelectProfile(req.requester.id) },
                            onAccept:  { onAccept(req) },
                            onDecline: { onDecline(req) }
                        )
                        if index < requests.count - 1 {
                            Divider().background(AppColor.border).padding(.leading, 54)
                        }
                    }
                }
                .background(AppColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
            }
        }
    }
}

private struct IncomingRow: View {
    let request:   IncomingRequest
    let onTapAvatar: () -> Void
    let onAccept:  () -> Void
    let onDecline: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(profile: request.requester, size: 38, onTap: onTapAvatar)

            Text(request.requester.label)
                .font(.system(.subheadline, weight: .semibold))
                .foregroundColor(AppColor.textMain)

            Spacer()

            HStack(spacing: 8) {
                Button(action: onDecline) {
                    Text("Decline")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundColor(AppColor.textMuted)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(AppColor.raised)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(AppColor.border, lineWidth: 1))
                }
                Button(action: onAccept) {
                    Text("Accept")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(AppColor.successGreen)
                        .clipShape(Capsule())
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }
}

// MARK: - Notifications feed

private struct NotificationsSection: View {
    let newNotifications: [NotificationFeedEntry]
    let readSections:     [NotificationCenterViewModel.Section]
    let unreadCount:      Int
    let isLoading:        Bool
    let onSelectActor: (UUID) -> Void
    let onTapNotification: (NotificationFeedEntry) -> Void
    let onMarkAllRead: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Text("Notifications")
                    .font(.system(.headline, weight: .semibold))
                    .foregroundColor(AppColor.textMain)

                Spacer()

                Button("Mark all read", action: onMarkAllRead)
                    .font(.system(.subheadline, weight: .medium))
                    .foregroundColor(unreadCount > 0 ? .accentColor : AppColor.textFaint)
                    .disabled(unreadCount == 0)
            }

            if isLoading && newNotifications.isEmpty && readSections.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().tint(AppColor.textFaint)
                    Text("Loading…")
                        .font(.system(.caption))
                        .foregroundColor(AppColor.textFaint)
                }
                .padding(.vertical, 8)
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Text("NEW")
                        .font(.system(.caption, weight: .bold))
                        .foregroundColor(AppColor.textFaint)
                        .tracking(0.5)

                    if newNotifications.isEmpty {
                        EmptyStateCard(icon: "bell.badge.slash", message: "You're all caught up! No new notifications.") {
                            EmptyView()
                        }
                    } else {
                        NotificationCardList(
                            notifications: newNotifications,
                            onSelectActor: onSelectActor,
                            onTapNotification: onTapNotification
                        )
                    }
                }

                ForEach(readSections) { section in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(section.title)
                            .font(.system(.caption, weight: .bold))
                            .foregroundColor(AppColor.textFaint)
                            .tracking(0.5)

                        NotificationCardList(
                            notifications: section.notifications,
                            onSelectActor: onSelectActor,
                            onTapNotification: onTapNotification
                        )
                    }
                }
            }
        }
    }
}

private struct NotificationCardList: View {
    let notifications: [NotificationFeedEntry]
    let onSelectActor: (UUID) -> Void
    let onTapNotification: (NotificationFeedEntry) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(notifications.enumerated()), id: \.element.id) { index, notification in
                NotificationCardView(
                    notification: notification,
                    onTapActor: onSelectActor,
                    onTapRow: { onTapNotification(notification) }
                )
                if index < notifications.count - 1 {
                    Divider().background(AppColor.border).padding(.leading, 66)
                }
            }
        }
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
    }
}

// MARK: - Empty state card (shared chrome for Incoming / NEW empty states)

private struct EmptyStateCard<Action: View>: View {
    let icon: String
    let message: String
    @ViewBuilder let action: () -> Action

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundColor(AppColor.textMuted)
                    .frame(width: 28, height: 28)

                Text(message)
                    .font(.system(.subheadline))
                    .foregroundColor(AppColor.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }

            action()
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(AppColor.textFaint.opacity(0.3), lineWidth: 1)
        )
    }
}

private struct NotificationCardView: View {
    let notification: NotificationFeedEntry
    let onTapActor: (UUID) -> Void
    let onTapRow: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            leadingAvatar

            VStack(alignment: .leading, spacing: 4) {
                messageText

                Text(notification.createdAt.relativeLabel())
                    .font(.system(.caption))
                    .foregroundColor(AppColor.textFaint)
            }

            Spacer(minLength: 0)

            if !notification.isRead {
                Circle()
                    .fill(AppColor.brakeOrange)
                    .frame(width: 8, height: 8)
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
        .background(notification.isRead ? Color.clear : AppColor.brakeOrange.opacity(0.06))
        .contentShape(Rectangle())
        .onTapGesture(perform: onTapRow)
    }

    @ViewBuilder
    private var leadingAvatar: some View {
        ZStack(alignment: .bottomTrailing) {
            if let actor = notification.actor {
                AvatarView(
                    displayName: actor.displayName,
                    username:    actor.username,
                    avatarURL:   actor.avatarURL,
                    size: 44,
                    onTap: notification.actorID.map { id in { onTapActor(id) } }
                )
                Circle()
                    .fill(iconTint)
                    .frame(width: 18, height: 18)
                    .overlay(
                        Image(systemName: iconName)
                            .font(.system(size: 9, weight: .bold))
                            .foregroundColor(.white)
                    )
                    .overlay(Circle().stroke(AppColor.surface, lineWidth: 2))
            } else {
                Circle()
                    .fill(iconTint.opacity(0.15))
                    .frame(width: 44, height: 44)
                    .overlay(
                        Image(systemName: iconName)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(iconTint)
                    )
            }
        }
    }

    private var messageText: Text {
        guard notification.type != .friendPositionChange else {
            return Text(positionMessage)
                .font(.system(.subheadline))
                .foregroundColor(AppColor.textMuted)
        }
        let name = notification.actor?.label ?? "Someone"
        return Text(name)
            .font(.system(.subheadline, weight: .semibold))
            .foregroundColor(AppColor.textMain)
        + Text(verbPhrase)
            .font(.system(.subheadline))
            .foregroundColor(AppColor.textMuted)
    }

    private var positionMessage: String {
        if let position = notification.newPosition {
            return "Your leaderboard position changed to #\(position)"
        }
        return "Your leaderboard position changed"
    }

    private var verbPhrase: String {
        switch notification.type {
        case .carSpotted:
            return " spotted a \(notification.carName ?? "car"). Go check it out!"
        case .gameWon:
            return " won \(Self.otherParticipantsPhrase(notification.otherParticipantNames ?? [])). Congratulate them today!"
        case .friendRequest:
            return " sent you a friend request."
        case .friendRequestAccepted:
            return " accepted your friend request. Go check out their garage today!"
        case .groupInvite:
            return " invited you to a group. Start a game with them today!"
        case .groupRequestAccepted:
            return " accepted your group invite. Start a game with them today!"
        case .gameInvite:
            return " invited you to a game. Accept their invite to play with them today!"
        case .gameInviteAccepted:
            return " accepted your game invite. Go play with them today!"
        case .spotLiked:
            guard let carName = notification.carName else { return " liked your spot!" }
            return " liked your \(carName) spot!"
        case .spotCommented:
            return " commented on your spot!"
        case .friendPositionChange:
            return ""
        }
    }

    /// "a game with X", "a game with X and Y", or "a game with X, Y, and N
    /// others" — mirrors `otherParticipantsPhrase` in the send-push Edge
    /// Function so push and in-app copy for game_won can't drift apart.
    private static func otherParticipantsPhrase(_ names: [String]) -> String {
        switch names.count {
        case 0: return "a game"
        case 1: return "a game with \(names[0])"
        case 2: return "a game with \(names[0]) and \(names[1])"
        default:
            let remaining = names.count - 2
            return "a game with \(names[0]), \(names[1]), and \(remaining) other\(remaining == 1 ? "" : "s")"
        }
    }

    private var iconName: String {
        switch notification.type {
        case .carSpotted:              return "camera.fill"
        case .gameWon:                 return "trophy.fill"
        case .friendPositionChange:    return "chart.bar.fill"
        case .friendRequest:           return "person.badge.plus"
        case .friendRequestAccepted:   return "person.fill.checkmark"
        case .groupInvite:             return "person.3.fill"
        case .groupRequestAccepted:    return "checkmark.circle.fill"
        case .gameInvite, .gameInviteAccepted: return "gamecontroller.fill"
        case .spotLiked:               return "heart.fill"
        case .spotCommented:           return "bubble.left.fill"
        }
    }

    private var iconTint: Color {
        switch notification.type {
        case .carSpotted, .friendPositionChange: return AppColor.garageBlue
        case .gameWon:                           return AppColor.amber
        case .friendRequest, .groupInvite:       return AppColor.teal
        case .friendRequestAccepted, .groupRequestAccepted, .gameInviteAccepted:
            return AppColor.successGreen
        case .gameInvite:                        return AppColor.garageBlue
        case .spotLiked:                         return AppColor.brakeOrange
        case .spotCommented:                     return AppColor.garageBlue
        }
    }
}

// MARK: - Date helper (local)

private extension Date {
    func relativeLabel() -> String {
        let s = -timeIntervalSinceNow
        if s < 60     { return "Just now" }
        if s < 3600   { return "\(Int(s / 60))m" }
        if s < 86400  { return "\(Int(s / 3600))h" }
        if s < 172800 { return "Yesterday" }
        return "\(Int(s / 86400))d"
    }
}

#Preview {
    NotificationCenterView()
        .environmentObject(AppRouter())
        .environmentObject(AuthService())
}
