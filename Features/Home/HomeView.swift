import Combine

//
//  HomeView.swift
//  Apex
//
//  Personal / social landing page: a compact current-car strip, a small
//  challenge/status card, a friend-requests banner, then a live feed of
//  friend activity (led by an "Invite Friends" entry).
//

import SwiftUI
import Contacts

struct HomeView: View {
    @StateObject private var viewModel = HomeViewModel()
    @StateObject private var social = HomeSocialViewModel()
    @EnvironmentObject private var auth: AuthService
    @State private var previewedUserID: UUID?
    @State private var showingRequests = false
    @State private var showSettings = false

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    header

                    if !social.incomingRequests.isEmpty {
                        FriendRequestsBanner(
                            count: social.incomingRequests.count,
                            action: { showingRequests = true }
                        )
                    }

                    if let dailyDriverCar = viewModel.dailyDriverCar {
                        CurrentCarStrip(car: dailyDriverCar)
                    }
                    HomeGameBannerView(
                        game: viewModel.activeGame,
                        leaderboard: viewModel.activeGameLeaderboard
                    )

                    InviteFriendsSection(
                        viewModel:      social,
                        friends:        social.suggestedFriends,
                        pendingIDs:     social.pendingIDs,
                        isLoading:      social.isLoading,
                        contacts:       social.contactSuggestions,
                        contactsStatus: social.contactsStatus,
                        referrerID:     auth.currentUserID,
                        onInvite:       { p in Task { await social.sendFriendRequest(to: p) } },
                        onRequestContacts: { Task { await social.requestContactsAccess() } },
                        onSelectProfile: { previewedUserID = $0 }
                    )

                    Text("Friend activity")
                        .font(.headline)
                        .foregroundStyle(AppColor.textMain)
                        .padding(.top, 4)

                    feed
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .refreshable {
                await viewModel.refresh()
                await social.load()
            }
        }
        .navigationDestination(for: ActivityCarRef.self) { carRef in
            ActivityCarDetailView(carRef: carRef)
        }
        .task {
            async let homeTask: () = viewModel.start()
            async let socialTask: () = social.start()
            _ = await (homeTask, socialTask)
        }
        .onDisappear {
            Task { await viewModel.stop() }
            Task { await social.stop() }
        }
        .alert("Error", isPresented: Binding(
            get:  { viewModel.errorMessage != nil },
            set:  { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .sheet(item: $previewedUserID) { userID in
            ProfilePreviewView(userID: userID)
        }
        .sheet(isPresented: $showingRequests) {
            RequestsView()
                .onDisappear { Task { await social.load() } }
        }
        .sheet(isPresented: $showSettings, onDismiss: {
            Task { await viewModel.refresh() }
        }) {
            SettingsView()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 16) {
            Text("Apex")
                .font(.title2.weight(.bold))
                .foregroundStyle(AppColor.textMain)

            Spacer()

            Button {
                showingRequests = true
            } label: {
                Image(systemName: "bell")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(AppColor.textMuted)
                    .overlay(alignment: .topTrailing) {
                        if !social.incomingRequests.isEmpty {
                            Circle()
                                .fill(AppColor.brakeOrange)
                                .frame(width: 8, height: 8)
                                .offset(x: 4, y: -2)
                        }
                    }
            }

            Button {
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(AppColor.textMuted)
            }
        }
        .padding(.top, 8)
    }

    // MARK: - Feed

    @ViewBuilder
    private var feed: some View {
        if viewModel.isLoading && viewModel.friendActivities.isEmpty {
            HStack(spacing: 8) {
                ProgressView().tint(AppColor.textFaint)
                Text("Loading activity…")
                    .font(.subheadline)
                    .foregroundStyle(AppColor.textFaint)
            }
            .padding(.vertical, 16)
        } else if viewModel.friendActivities.isEmpty {
            Text("No activity yet. Add friends to see their spots and drives here.")
                .font(.subheadline)
                .foregroundStyle(AppColor.textFaint)
                .padding(.vertical, 16)
        } else {
            VStack(spacing: 0) {
                let items = viewModel.friendActivities
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    ActivityFeedRow(item: item, onTapAvatar: { previewedUserID = $0 })
                    if index < items.count - 1 {
                        Divider().overlay(AppColor.border)
                    }
                }
            }
        }
    }
}

// MARK: - Friend Requests banner

private struct FriendRequestsBanner: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "person.crop.circle.badge.exclamationmark")
                    .font(.system(.headline))
                    .foregroundColor(AppColor.brakeOrange)

                Text("Friend Requests")
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundColor(AppColor.textMain)

                Spacer()

                Text("\(count)")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundColor(AppColor.brakeOrange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(AppColor.brakeOrange.opacity(0.15))
                    .clipShape(Capsule())

                Image(systemName: "chevron.right")
                    .font(.system(.caption, weight: .medium))
                    .foregroundColor(AppColor.textFaint)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(AppColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Invite Friends

private extension Profile {
    var label: String {
        displayName ?? username ?? "Unknown"
    }
}

private struct InviteFriendsSection: View {
    @ObservedObject var viewModel: HomeSocialViewModel
    let friends:           [Profile]
    let pendingIDs:        Set<UUID>
    let isLoading:         Bool
    let contacts:          [ContactSuggestion]
    let contactsStatus:    CNAuthorizationStatus
    let referrerID:        UUID?
    let onInvite:          (Profile) -> Void
    let onRequestContacts: () -> Void
    let onSelectProfile:   (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Invite Friends")
                    .font(.system(.headline, weight: .semibold))
                    .foregroundColor(AppColor.textMain)
                Spacer()
                if let referrerID {
                    // Share the https link — it's the only form Messages/Mail
                    // etc. render as tappable; apex:// alone wouldn't be.
                    // Once Associated Domains + AASA are set up for real, this
                    // same link opens the app directly as a universal link.
                    // Routed through the ViewModel so this is byte-for-byte
                    // the same link each ContactCard's iMessage invite uses.
                    ShareLink(item: viewModel.inviteLink(referrerID: referrerID)) {
                        Label("Invite", systemImage: "square.and.arrow.up")
                            .font(.system(.subheadline, weight: .medium))
                            .foregroundColor(AppColor.brakeOrange)
                    }
                }
            }

            if isLoading && friends.isEmpty && contacts.isEmpty {
                HStack(spacing: 8) {
                    ProgressView().tint(AppColor.textFaint)
                    Text("Loading…")
                        .font(.system(.caption))
                        .foregroundColor(AppColor.textFaint)
                }
                .padding(.vertical, 8)

            } else if !friends.isEmpty {
                // App users who can receive an in-app friend request.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(friends) { profile in
                            FriendCard(
                                profile:   profile,
                                isPending: pendingIDs.contains(profile.id),
                                onTapAvatar: { onSelectProfile(profile.id) },
                                onInvite:  { onInvite(profile) }
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }

            } else if !contacts.isEmpty {
                // Fall back to device contacts when no app suggestions exist.
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(contacts) { contact in
                            ContactCard(contact: contact, viewModel: viewModel, referrerID: referrerID)
                        }
                    }
                    .padding(.vertical, 2)
                }

            } else if contactsStatus == .notDetermined {
                // Haven't asked for contacts permission yet.
                Button(action: onRequestContacts) {
                    HStack(spacing: 8) {
                        Image(systemName: "person.crop.circle.badge.plus")
                            .font(.system(.subheadline))
                        Text("Find friends from contacts")
                            .font(.system(.subheadline, weight: .medium))
                    }
                    .foregroundColor(AppColor.brakeOrange)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(AppColor.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.brakeOrange.opacity(0.3), lineWidth: 1))
                }

            } else {
                Text("No suggestions right now.")
                    .font(.system(.subheadline))
                    .foregroundColor(AppColor.textFaint)
                    .padding(.vertical, 8)
            }
        }
    }
}

// MARK: - Friend Card (in-app user)

private struct FriendCard: View {
    let profile:     Profile
    let isPending:   Bool
    let onTapAvatar: () -> Void
    let onInvite:    () -> Void

    var body: some View {
        VStack(spacing: 10) {
            AvatarView(profile: profile, size: 52, onTap: onTapAvatar)

            Text(profile.label)
                .font(.system(.subheadline, weight: .medium))
                .foregroundColor(AppColor.textMain)
                .lineLimit(1)

            Button(action: onInvite) {
                Text(isPending ? "Pending" : "Invite")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundColor(isPending ? AppColor.textMuted : .white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(isPending ? AppColor.raised : AppColor.brakeOrange)
                    .clipShape(Capsule())
            }
            .disabled(isPending)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 12)
        .frame(width: 110)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
    }
}

// MARK: - Contact Card (device contact — share-sheet invite)

private struct ContactCard: View {
    let contact:    ContactSuggestion
    let viewModel:  HomeSocialViewModel
    let referrerID: UUID?

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().fill(AppColor.raised).frame(width: 52, height: 52)
                Text(contact.initials)
                    .font(.system(.title3, weight: .semibold))
                    .foregroundColor(AppColor.textMuted)
            }

            Text(contact.name)
                .font(.system(.subheadline, weight: .medium))
                .foregroundColor(AppColor.textMain)
                .lineLimit(1)

            if let referrerID {
                ShareLink(item: viewModel.inviteMessage(referrerID: referrerID)) {
                    Text("Invite")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .background(AppColor.brakeOrange)
                        .clipShape(Capsule())
                }
            }
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 12)
        .frame(width: 110)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
    }
}

#Preview {
    HomeView()
        .environmentObject(AppRouter())
        .preferredColorScheme(.dark)
}
