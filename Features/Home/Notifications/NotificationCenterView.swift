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
    // Both external singletons, not owned here — see `SpotUploadQueue.swift`
    // and `NetworkMonitor.swift`.
    @ObservedObject private var spotUploadQueue = SpotUploadQueue.shared
    @ObservedObject private var networkMonitor = NetworkMonitor.shared
    @State private var previewedUserID: UUID?
    @State private var showInviteShareSheet = false
    @State private var showIncomingRequests = false

    /// Row insets shared by every list row below — keeps the same 16pt
    /// screen-edge inset the old `ScrollView`'s `.padding(.horizontal, 16)`
    /// gave every child, now that each row sets its own via `List`.
    private static let rowInsets = EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16)

    var body: some View {
        NavigationStack {
            // Native `List` (not ScrollView/LazyVStack) — required for
            // `.swipeActions` (the "Gmail" swipe-to-delete effect) and native
            // `Section` headers (the "Clear" batch-delete affordance on older
            // groups). Transparent row/section backgrounds + hidden
            // separators keep the borderless card look the ScrollView
            // version had.
            List {
                Section {
                    IncomingSection(
                        requests: viewModel.incomingRequests,
                        onTapRow: { showIncomingRequests = true }
                    )
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(Self.rowInsets)

                    // Directly under Friend Requests, matching that row's
                    // styling — "pending actions" belong together at the top
                    // of this screen, ahead of the ordinary activity feed
                    // below. Only shown once there's actually something to
                    // sync; offline (network dropped again since this sheet
                    // opened) hides it rather than offering a tap that would
                    // just re-queue the same draft.
                    if networkMonitor.isConnected, !spotUploadQueue.pendingDrafts.isEmpty {
                        OfflineSyncSection(
                            count: spotUploadQueue.pendingDrafts.count,
                            onTapRow: {
                                guard let firstDraft = spotUploadQueue.pendingDrafts.first else { return }
                                dismiss()
                                router.showOfflineDraftReview(firstDraft.id)
                            }
                        )
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(Self.rowInsets)
                    }
                }

                NotificationsSection(
                    newNotifications: viewModel.newNotifications,
                    readSections:     viewModel.readNotificationSections,
                    unreadCount:      viewModel.unreadCount,
                    isLoading:        viewModel.isLoading,
                    hasMorePages:     viewModel.hasMorePages,
                    rowInsets:        Self.rowInsets,
                    onSelectActor:    { previewedUserID = $0 },
                    onTapNotification: { handleTap($0) },
                    onMarkAllRead:    { Task { await viewModel.markAllAsRead() } },
                    onLoadMore:       { Task { await viewModel.loadMoreNotifications() } },
                    onDelete:         { notification in Task { await viewModel.deleteNotification(notification) } },
                    onClearDay:       { range in Task { await viewModel.clearNotifications(inRange: range) } }
                )
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable { await viewModel.refresh() }
            .background(AppColor.background)
            .navigationTitle("Notifications")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(action: { showInviteShareSheet = true }) {
                        Image(systemName: "person.badge.plus")
                    }
                }
            }
            // Floating, not part of the List's flow — an `overlay` (rather
            // than `.safeAreaInset`) so the toast sits on top of the last
            // row instead of pushing content up/resizing the list on every
            // swipe.
            .overlay(alignment: .bottom) {
                if let text = viewModel.undoBannerText {
                    UndoToastView(
                        text: text,
                        onUndo: { viewModel.undoLastDeletions() },
                        onDismiss: { viewModel.dismissUndoToast() }
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.35, dampingFraction: 0.85), value: viewModel.undoBannerText)
            .task { await viewModel.load() }
            .onDisappear {
                Task { await viewModel.markAllAsRead() }
                // Don't leave swiped-away rows hanging on the undo timer
                // with no toast left to undo them from once this sheet is
                // gone — settle them immediately instead.
                viewModel.onDisappearCleanup()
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
            .sheet(isPresented: $showIncomingRequests) {
                FriendRequestsListView(
                    viewModel: viewModel,
                    onSelectProfile: { previewedUserID = $0 }
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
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
        "Hey! Join me on Drivt, the car social media app for spotting cars and showing off your garage.\n\n\(ReferralService.inviteLinkHTTPS(referrerID: referrerID).absoluteString)"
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

// MARK: - Incoming requests

private struct IncomingSection: View {
    let requests:  [IncomingRequest]
    let onTapRow: () -> Void

    var body: some View {
        Button(action: onTapRow) {
            HStack(spacing: 12) {
                Image(systemName: "person.badge.plus")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundColor(AppColor.accentRed)
                    .frame(width: 38, height: 38)

                VStack(alignment: .leading, spacing: 2) {
                    Text(requests.isEmpty ? "Friend Requests" : "Friend Requests (\(requests.count))")
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundColor(AppColor.textMain)

                    Text("See who added you")
                        .font(.system(.caption))
                        .foregroundColor(AppColor.textFaint)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppColor.textFaint)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Offline sync

private struct OfflineSyncSection: View {
    let count: Int
    let onTapRow: () -> Void

    var body: some View {
        Button(action: onTapRow) {
            HStack(spacing: 12) {
                Image(systemName: "tray.and.arrow.up.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(AppColor.accentRed)
                    .frame(width: 38, height: 38)

                VStack(alignment: .leading, spacing: 2) {
                    Text("You have \(count) offline spot\(count == 1 ? "" : "s") ready to process.")
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundColor(AppColor.textMain)

                    Text("Tap to review.")
                        .font(.system(.caption))
                        .foregroundColor(AppColor.textFaint)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(AppColor.textFaint)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Sheet opened from the "Friend Requests" row — hosts the full accept/
/// decline list. Observes `viewModel` directly (rather than a snapshot array
/// + callbacks) so the list updates live as requests are accepted/declined,
/// and so it can dismiss itself once the last one is resolved.
private struct FriendRequestsListView: View {
    @ObservedObject var viewModel: NotificationCenterViewModel
    let onSelectProfile: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            // Branches at the top level — not a conditional nested inside
            // the ScrollView/VStack below — so the empty state is a plain
            // standalone view with no leftover List/Section/Divider
            // machinery around it to draw a stray separator line against
            // the solid `AppColor.background`.
            SwiftUI.Group {
                if viewModel.incomingRequests.isEmpty {
                    EmptyStateView(
                        symbolName: "person.badge.plus",
                        title: "No friend requests for now",
                        subtitle: "Check back later"
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(spacing: 0) {
                            ForEach(Array(viewModel.incomingRequests.enumerated()), id: \.element.id) { index, req in
                                IncomingRow(
                                    request:   req,
                                    onTapAvatar: { onSelectProfile(req.requester.id) },
                                    onAccept:  { Task { await viewModel.acceptRequest(req) } },
                                    onDecline: { Task { await viewModel.declineRequest(req) } }
                                )
                                if index < viewModel.incomingRequests.count - 1 {
                                    Divider().background(AppColor.border).padding(.leading, 54)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                }
            }
            .background(AppColor.background)
            .navigationTitle("Friend Requests")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onChange(of: viewModel.incomingRequests.count) { _, count in
                if count == 0 { dismiss() }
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
        HStack(spacing: 10) {
            AvatarView(profile: request.requester, size: 38, onTap: onTapAvatar)

            Text(request.requester.label)
                .font(.system(.subheadline, weight: .semibold))
                .foregroundColor(AppColor.textMain)
                .lineLimit(1)

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Button(action: onDecline) {
                    Text("Decline")
                        .font(.system(.caption, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundColor(.white)
                        .frame(width: 68)
                        .padding(.vertical, 5)
                        .background(Color.clear)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Color.white, lineWidth: 1))
                }
                Button(action: onAccept) {
                    Text("Accept")
                        .font(.system(.caption, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundColor(.white)
                        .frame(width: 68)
                        .padding(.vertical, 5)
                        .background(AppColor.successGreen)
                        .clipShape(Capsule())
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

// MARK: - Empty state

/// Shared "nothing here yet" layout — proportions mirror `HomeView.feed`'s
/// "No friends yet" empty state (spacing 10, `.title3.weight(.bold)` title,
/// `.subheadline`/`AppColor.textFaint` subtitle, `.vertical, 24` padding) so
/// every empty state in the app reads as the same visual language, just
/// with a different symbol/copy per call site.
private struct EmptyStateView: View {
    let symbolName: String
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbolName)
                .font(.system(size: 48, weight: .light))
                .foregroundColor(.secondary)
            Text(title)
                .font(.title3.weight(.bold))
                .foregroundColor(.white)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(AppColor.textFaint)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

// MARK: - Notifications feed

private struct NotificationsSection: View {
    let newNotifications: [NotificationFeedEntry]
    let readSections:     [NotificationCenterViewModel.Section]
    let unreadCount:      Int
    let isLoading:        Bool
    let hasMorePages:     Bool
    let rowInsets:        EdgeInsets
    let onSelectActor: (UUID) -> Void
    let onTapNotification: (NotificationFeedEntry) -> Void
    let onMarkAllRead: () -> Void
    let onLoadMore: () -> Void
    let onDelete: (NotificationFeedEntry) -> Void
    /// Range is `[start, end)` for one calendar day — the tapped section's
    /// "Clear" button is scoped strictly to that day, not that day and
    /// everything older.
    let onClearDay: (Range<Date>) -> Void

    /// Non-nil while a section's "Clear" confirmation is up — holds the day
    /// range that section computed, along with its title for the dialog
    /// copy. Applied only if the user confirms.
    @State private var pendingClear: (range: Range<Date>, title: String)?

    var body: some View {
        notificationSections
            .confirmationDialog(
                pendingClear.map { "Clear all notifications from \($0.title)?" } ?? "",
                isPresented: Binding(
                    get: { pendingClear != nil },
                    set: { if !$0 { pendingClear = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Clear", role: .destructive) {
                    if let pendingClear { onClearDay(pendingClear.range) }
                    pendingClear = nil
                }
                Button("Cancel", role: .cancel) { pendingClear = nil }
            }
    }

    @ViewBuilder
    private var notificationSections: some View {
        newSection
        olderSections
        loaderSection
    }

    @ViewBuilder
    private var newSection: some View {
        Section {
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
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(rowInsets)

            if isLoading && newNotifications.isEmpty && readSections.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().tint(AppColor.textFaint)
                    Text("Loading…")
                        .font(.system(.caption))
                        .foregroundColor(AppColor.textFaint)
                }
                .padding(.vertical, 8)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(rowInsets)
            } else if !newNotifications.isEmpty {
                Text("NEW")
                    .font(.system(.caption, weight: .bold))
                    .foregroundColor(AppColor.textFaint)
                    .tracking(0.5)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(rowInsets)

                notificationRows(newNotifications)
            } else if readSections.isEmpty {
                // Truly nothing at all — no new notifications and no read
                // history either. `minHeight` gives it real presence in the
                // drawer instead of collapsing to the empty state's own
                // intrinsic (small) content size.
                EmptyStateView(
                    symbolName: "bell.fill",
                    title: "No notifications for now",
                    subtitle: "Check back later"
                )
                .frame(minHeight: 280)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(rowInsets)
            }
        }
    }

    @ViewBuilder
    private var olderSections: some View {
        ForEach(readSections) { section in
            Section {
                notificationRows(section.notifications)
            } header: {
                olderSectionHeader(section)
            }
        }
    }

    @ViewBuilder
    private func olderSectionHeader(_ section: NotificationCenterViewModel.Section) -> some View {
        HStack {
            Text(section.title)
                .font(.system(.caption, weight: .bold))
                .foregroundColor(AppColor.textFaint)
                .tracking(0.5)

            Spacer()

            // "Today" has nothing older within itself to clear — the button
            // only makes sense on groups that are actually "older"
            // (Yesterday, MMM d, …).
            if section.title != "Today" {
                Button("Clear") {
                    pendingClear = (dayRange(for: section.day), section.title)
                }
                .font(.system(.caption, weight: .semibold))
                .foregroundColor(AppColor.textFaint)
            }
        }
    }

    // Bottom loader row — the ONLY paging trigger. Rendered only when
    // there's already content and more pages remain, and its `.onAppear`
    // fires solely because it's the last lazy row in the List (so it
    // materializes on scroll, not on load).
    @ViewBuilder
    private var loaderSection: some View {
        if hasMorePages && !isLoading && !(newNotifications.isEmpty && readSections.isEmpty) {
            Section {
                HStack {
                    Spacer()
                    ProgressView().tint(AppColor.textFaint)
                    Spacer()
                }
                .padding(.vertical, 12)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .onAppear(perform: onLoadMore)
            }
        }
    }

    @ViewBuilder
    private func notificationRows(_ notifications: [NotificationFeedEntry]) -> some View {
        ForEach(notifications) { notification in
            NotificationCardView(
                notification: notification,
                onTapActor: onSelectActor,
                onTapRow: { onTapNotification(notification) }
            )
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(rowInsets)
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button(role: .destructive) {
                    onDelete(notification)
                } label: {
                    Label("Delete", systemImage: "trash.fill")
                }
                .tint(.red)
            }
        }
    }

    /// `[day, day + 1)` — `day` is already `startOfDay` (see
    /// `NotificationCenterViewModel.Section`), so this is exactly that one
    /// calendar day's bounds, strictly scoping "Clear" to that section.
    private func dayRange(for day: Date) -> Range<Date> {
        let end = Calendar.current.date(byAdding: .day, value: 1, to: day) ?? day
        return day..<end
    }
}

private struct NotificationCardView: View {
    let notification: NotificationFeedEntry
    let onTapActor: (UUID) -> Void
    let onTapRow: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            leadingAvatar

            VStack(alignment: .leading, spacing: 2) {
                messageText

                Text(notification.createdAt.relativeLabel())
                    .font(.system(.caption))
                    .foregroundColor(AppColor.textFaint)
            }

            Spacer(minLength: 0)

            if !notification.isRead {
                Circle()
                    .fill(AppColor.accentRed)
                    .frame(width: 8, height: 8)
                    .padding(.top, 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(notification.isRead ? Color.clear : AppColor.accentRed.opacity(0.06))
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
                    size: 38,
                    onTap: notification.actorID.map { id in { onTapActor(id) } }
                )
                Circle()
                    .fill(iconTint)
                    .frame(width: 15, height: 15)
                    .overlay(
                        Image(systemName: iconName)
                            .font(.system(size: 8, weight: .bold))
                            .foregroundColor(.white)
                    )
                    .overlay(Circle().stroke(AppColor.surface, lineWidth: 2))
            } else {
                Circle()
                    .fill(iconTint.opacity(0.15))
                    .frame(width: 38, height: 38)
                    .overlay(
                        Image(systemName: iconName)
                            .font(.system(size: 14, weight: .semibold))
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

        func bold(_ string: String) -> Text {
            Text(string)
                .font(.system(.subheadline, weight: .semibold))
                .foregroundColor(AppColor.textMain)
        }
        func plain(_ string: String) -> Text {
            Text(string)
                .font(.system(.subheadline))
                .foregroundColor(AppColor.textMuted)
        }
        func boldRed(_ string: String) -> Text {
            Text(string)
                .font(.system(.subheadline, weight: .semibold))
                .foregroundColor(AppColor.accentRed)
        }

        let name = notification.actor?.label ?? "Someone"

        // Car spots additionally bold the car name (e.g. "**arnav** spotted a
        // **Honda Accord**. Go check it out!") — only when it's actually
        // present; otherwise falls back to `verbPhrase`'s "a car" default.
        // The spotted car name is accented red, distinct from the actor's
        // name, so it reads as the notification's subject at a glance.
        if notification.type == .carSpotted, let carName = notification.carName {
            return bold(name) + plain(" spotted a ") + boldRed(carName) + plain(". Go check it out!")
        }

        return bold(name) + plain(verbPhrase)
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
        case .spotLiked:                         return AppColor.accentRed
        case .spotCommented:                     return AppColor.garageBlue
        }
    }
}

// MARK: - Undo toast

/// Floating "N deleted — Undo" pill shown while at least one swipe-deleted
/// notification is still inside its undo window (see
/// `NotificationCenterViewModel.pendingDeletions`). Deliberately styled with
/// fixed `AppColor` tokens rather than anything system/adaptive — this app's
/// palette (`AppColor.swift`) is a single unconditional dark theme, so
/// there's no light-mode variant to account for here.
private struct UndoToastView: View {
    let text: String
    let onUndo: () -> Void
    let onDismiss: () -> Void

    /// Vertical drag distance while the toast is being swiped down — only
    /// tracks downward motion (see `onChanged` below), so an accidental
    /// upward drag doesn't move it at all.
    @State private var dragOffset: CGFloat = 0

    private static let dismissThreshold: CGFloat = 30

    var body: some View {
        HStack(spacing: 12) {
            Text(text)
                .font(.system(.subheadline, weight: .medium))
                .foregroundColor(AppColor.textMain)
                .lineLimit(1)

            Spacer(minLength: 8)

            Button("Undo", action: onUndo)
                .font(.system(.subheadline, weight: .bold))
                .foregroundColor(AppColor.amber)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(AppColor.background)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(AppColor.border, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.45), radius: 16, y: 8)
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .offset(y: dragOffset)
        .gesture(
            DragGesture()
                .onChanged { value in
                    guard value.translation.height > 0 else { return }
                    dragOffset = value.translation.height
                }
                .onEnded { value in
                    if value.translation.height > Self.dismissThreshold {
                        withAnimation(.spring()) { onDismiss() }
                    } else {
                        withAnimation(.spring()) { dragOffset = 0 }
                    }
                }
        )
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
