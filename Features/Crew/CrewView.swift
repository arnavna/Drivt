import SwiftUI
import Contacts

// MARK: - Local helpers for Profile display

private extension Profile {
    var initials: String {
        let name = displayName ?? username ?? ""
        return String(name.prefix(1)).uppercased()
    }
    var label: String {
        displayName ?? username ?? "Unknown"
    }
}

// MARK: - Tab

private enum CrewTab: String, CaseIterable {
    case friends = "Friends"
    case map     = "Map"
}

// MARK: - Root View

struct CrewView: View {
    @StateObject private var viewModel    = CrewViewModel()
    @StateObject private var mapViewModel = MapActivityViewModel()
    @EnvironmentObject private var auth: AuthService

    @State private var selectedGroup:   GroupDisplayItem?
    @State private var showCreateGroup  = false
    @State private var showingRequests  = false
    @State private var selectedTab: CrewTab = .friends
    @State private var previewedUserID: UUID?

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $selectedTab) {
                ForEach(CrewTab.allCases, id: \.self) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 8)

            switch selectedTab {
            case .friends:
                CrewFriendsTab(
                    viewModel:      viewModel,
                    referrerID:     auth.currentUserID,
                    onShowRequests: { showingRequests = true },
                    onSelectGroup:  { selectedGroup = $0 },
                    onCreateGroup:  { showCreateGroup = true },
                    onSelectProfile: { previewedUserID = $0 }
                )
            case .map:
                CrewMapView(viewModel: mapViewModel)
            }
        }
        .background(AppColor.background)
        .navigationTitle("Crew")
        .navigationBarTitleDisplayMode(.large)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task {
            async let crewTask: () = viewModel.start()
            async let mapTask:  () = mapViewModel.load()
            _ = await (crewTask, mapTask)
        }
        .onDisappear { Task { await viewModel.stop() } }
        .sheet(isPresented: $showCreateGroup) {
            CreateGroupView(
                friends:  viewModel.acceptedFriends,
                onCreate: { name, ids in Task { await viewModel.createGroup(name: name, inviteFriendIDs: ids) } }
            )
        }
        .sheet(item: $selectedGroup) { item in
            NavigationStack {
                GroupDetailView(group: item.group, userRole: item.role)
            }
        }
        .sheet(isPresented: $showingRequests) {
            RequestsView()
                .onDisappear { Task { await viewModel.load() } }
        }
        .sheet(item: $previewedUserID) { userID in
            ProfilePreviewView(userID: userID)
        }
        .alert("Error", isPresented: Binding(
            get:  { viewModel.errorMessage != nil },
            set:  { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }
}

// MARK: - Section Header

private struct SectionHeader: View {
    let title: String
    var body: some View {
        Text(title)
            .font(.system(.headline, weight: .semibold))
            .foregroundColor(AppColor.textMain)
    }
}

// MARK: - Friends Tab

private struct CrewFriendsTab: View {
    @ObservedObject var viewModel: CrewViewModel
    let referrerID:     UUID?
    let onShowRequests: () -> Void
    let onSelectGroup:  (GroupDisplayItem) -> Void
    let onCreateGroup:  () -> Void
    let onSelectProfile: (UUID) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {

                if !viewModel.incomingRequests.isEmpty {
                    RequestsBadgeButton(
                        count:  viewModel.incomingRequests.count,
                        action: onShowRequests
                    )
                }

                if !viewModel.groupInvites.isEmpty {
                    GroupInviteSection(
                        invites:   viewModel.groupInvites,
                        onAccept:  { i in Task { await viewModel.acceptGroupInvite(i) } },
                        onDecline: { i in Task { await viewModel.declineGroupInvite(i) } }
                    )
                }

                InviteFriendsSection(
                    viewModel:      viewModel,
                    friends:        viewModel.suggestedFriends,
                    pendingIDs:     viewModel.pendingIDs,
                    isLoading:      viewModel.isLoading,
                    contacts:       viewModel.contactSuggestions,
                    contactsStatus: viewModel.contactsStatus,
                    referrerID:     referrerID,
                    onInvite:       { p in Task { await viewModel.sendFriendRequest(to: p) } },
                    onRequestContacts: { Task { await viewModel.requestContactsAccess() } },
                    onSelectProfile: onSelectProfile
                )

                GroupsSection(
                    items:       viewModel.groups,
                    friendCount: viewModel.acceptedFriends.count,
                    onTap:       onSelectGroup,
                    onCreate:    onCreateGroup
                )
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 40)
        }
    }
}

// MARK: - Requests badge (opens the full Requests screen)

private struct RequestsBadgeButton: View {
    let count:  Int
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

private struct InviteFriendsSection: View {
    @ObservedObject var viewModel: CrewViewModel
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
                SectionHeader(title: "Invite Friends")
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
    let viewModel:  CrewViewModel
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

// MARK: - Group invite section

private struct GroupInviteSection: View {
    let invites:   [GroupInvite]
    let onAccept:  (GroupInvite) -> Void
    let onDecline: (GroupInvite) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                SectionHeader(title: "Group Invites")
                Text("\(invites.count)")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundColor(AppColor.teal)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(AppColor.teal.opacity(0.15))
                    .clipShape(Capsule())
            }

            VStack(spacing: 0) {
                ForEach(Array(invites.enumerated()), id: \.element.id) { index, invite in
                    GroupInviteRow(
                        invite:    invite,
                        onAccept:  { onAccept(invite) },
                        onDecline: { onDecline(invite) }
                    )
                    if index < invites.count - 1 {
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

private struct GroupInviteRow: View {
    let invite:    GroupInvite
    let onAccept:  () -> Void
    let onDecline: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(AppColor.raised).frame(width: 36, height: 36)
                Image(systemName: "person.3.fill")
                    .font(.system(.caption))
                    .foregroundColor(AppColor.teal)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(invite.group?.name ?? "Group")
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundColor(AppColor.textMain)
                Text("Invited by \(invite.inviter?.label ?? "someone")")
                    .font(.system(.caption))
                    .foregroundColor(AppColor.textFaint)
                    .lineLimit(1)
            }
            Spacer()
            HStack(spacing: 8) {
                Button(action: onDecline) {
                    Text("Decline")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundColor(AppColor.textFaint)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(AppColor.raised)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                Button(action: onAccept) {
                    Text("Join")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundColor(AppColor.background)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(AppColor.teal)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 12)
    }
}

// MARK: - Groups section (real data)

private struct GroupsSection: View {
    let items:       [GroupDisplayItem]
    let friendCount: Int
    let onTap:       (GroupDisplayItem) -> Void
    let onCreate:    () -> Void

    private var hasFriends: Bool { friendCount > 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Your Groups")

            if items.isEmpty {
                groupsEmptyState
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        GroupRow(item: item)
                            .contentShape(Rectangle())
                            .onTapGesture { onTap(item) }
                        if index < items.count - 1 {
                            Divider().background(AppColor.border).padding(.leading, 54)
                        }
                    }
                }
                .background(AppColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
            }

            Button(action: onCreate) {
                HStack(spacing: 8) {
                    Image(systemName: "plus").font(.system(.subheadline, weight: .semibold))
                    Text("Create New Group").font(.system(.subheadline, weight: .semibold))
                }
                .foregroundColor(AppColor.brakeOrange)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(AppColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.brakeOrange.opacity(0.3), lineWidth: 1))
            }
        }
    }

    private var groupsEmptyState: some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(hasFriends ? AppColor.teal.opacity(0.12) : AppColor.raised)
                    .frame(width: 52, height: 52)
                Image(systemName: "person.3.fill")
                    .font(.system(.headline))
                    .foregroundColor(hasFriends ? AppColor.teal : AppColor.textFaint)
            }
            VStack(spacing: 4) {
                Text(hasFriends ? "Start a Group" : "Groups")
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundColor(AppColor.textMain)
                Text(hasFriends
                    ? "You have \(friendCount) friend\(friendCount == 1 ? "" : "s") on Apex. Create a group to run challenges and share activity together."
                    : "Add some friends first, then create a group to run challenges and track activity together.")
                    .font(.caption)
                    .foregroundColor(AppColor.textFaint)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .padding(.horizontal, 16)
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(hasFriends ? AppColor.teal.opacity(0.25) : AppColor.border, lineWidth: 1)
        )
    }
}

private struct GroupRow: View {
    let item: GroupDisplayItem

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(AppColor.raised).frame(width: 36, height: 36)
                Image(systemName: "person.3.fill").font(.system(.caption)).foregroundColor(AppColor.textMuted)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(item.group.name)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundColor(AppColor.textMain)
                Text("\(item.memberCount) member\(item.memberCount == 1 ? "" : "s")")
                    .font(.system(.caption))
                    .foregroundColor(AppColor.textFaint)
                    .lineLimit(1)
            }
            Spacer()
            if item.role == .owner {
                Text("Owner")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(AppColor.brakeOrange)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(AppColor.brakeOrange.opacity(0.12))
                    .cornerRadius(4)
            }
            Image(systemName: "chevron.right").font(.system(.caption, weight: .medium)).foregroundColor(AppColor.textFaint)
        }
        .padding(.horizontal, 12).padding(.vertical, 12)
    }
}

// MARK: - Preview

#Preview {
    NavigationStack { CrewView() }
}
