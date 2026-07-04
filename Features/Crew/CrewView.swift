import SwiftUI
import Contacts
import MapKit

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

// MARK: - Root View

struct CrewView: View {
    @StateObject private var viewModel    = CrewViewModel()
    @StateObject private var mapViewModel = MapActivityViewModel()

    @State private var selectedGroup:   GroupDisplayItem?
    @State private var showCreateGroup  = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {

                if !viewModel.incomingRequests.isEmpty {
                    IncomingRequestsSection(
                        requests:  viewModel.incomingRequests,
                        onAccept:  { r in Task { await viewModel.acceptRequest(r) } },
                        onDecline: { r in Task { await viewModel.declineRequest(r) } }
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
                    friends:        viewModel.suggestedFriends,
                    pendingIDs:     viewModel.pendingIDs,
                    isLoading:      viewModel.isLoading,
                    contacts:       viewModel.contactSuggestions,
                    contactsStatus: viewModel.contactsStatus,
                    onInvite:       { p in Task { await viewModel.sendFriendRequest(to: p) } },
                    onRequestContacts: { Task { await viewModel.requestContactsAccess() } }
                )

                NearbyActivitySection(viewModel: mapViewModel)

                GroupsSection(
                    items:    viewModel.groups,
                    onTap:    { selectedGroup = $0 },
                    onCreate: { showCreateGroup = true }
                )
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 40)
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

// MARK: - Incoming Requests

private struct IncomingRequestsSection: View {
    let requests:  [IncomingRequest]
    let onAccept:  (IncomingRequest) -> Void
    let onDecline: (IncomingRequest) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                SectionHeader(title: "Friend Requests")
                Text("\(requests.count)")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundColor(AppColor.brakeOrange)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(AppColor.brakeOrange.opacity(0.15))
                    .clipShape(Capsule())
            }

            VStack(spacing: 0) {
                ForEach(Array(requests.enumerated()), id: \.element.id) { index, req in
                    IncomingRequestRow(
                        request:   req,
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

private struct IncomingRequestRow: View {
    let request:   IncomingRequest
    let onAccept:  () -> Void
    let onDecline: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle().fill(AppColor.raised).frame(width: 38, height: 38)
                Text(request.requester.initials)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundColor(AppColor.textMuted)
            }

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

// MARK: - Invite Friends

private struct InviteFriendsSection: View {
    let friends:           [Profile]
    let pendingIDs:        Set<UUID>
    let isLoading:         Bool
    let contacts:          [ContactSuggestion]
    let contactsStatus:    CNAuthorizationStatus
    let onInvite:          (Profile) -> Void
    let onRequestContacts: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Invite Friends")
                Spacer()
                Button("See All") {}
                    .font(.system(.subheadline))
                    .foregroundColor(AppColor.textMuted)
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
                            ContactCard(contact: contact)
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
    let profile:   Profile
    let isPending: Bool
    let onInvite:  () -> Void

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().fill(AppColor.raised).frame(width: 52, height: 52)
                Text(profile.initials)
                    .font(.system(.title3, weight: .semibold))
                    .foregroundColor(AppColor.textMuted)
            }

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
    let contact: ContactSuggestion

    private var initials: String {
        String(contact.name.prefix(1)).uppercased()
    }

    // Requires iOS 16+
    private var inviteText: String {
        "Hey! Join me on Apex — the car social app for local drives and car meets."
    }

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().fill(AppColor.raised).frame(width: 52, height: 52)
                Text(initials)
                    .font(.system(.title3, weight: .semibold))
                    .foregroundColor(AppColor.textMuted)
            }

            Text(contact.name)
                .font(.system(.subheadline, weight: .medium))
                .foregroundColor(AppColor.textMain)
                .lineLimit(1)

            ShareLink(item: inviteText) {
                Text("Invite")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(AppColor.brakeOrange)
                    .clipShape(Capsule())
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

// MARK: - Nearby Activity

private struct NearbyActivitySection: View {
    @ObservedObject var viewModel: MapActivityViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Nearby Activity")
                Spacer()
                Text("Share mine")
                    .font(.caption)
                    .foregroundColor(AppColor.textMuted)
                Toggle(
                    "",
                    isOn: Binding(
                        get: { viewModel.locationSharingEnabled },
                        set: { on in Task { await viewModel.toggleLocationSharing(on) } }
                    )
                )
                .labelsHidden()
                .tint(AppColor.teal)
                .frame(width: 44)
            }

            if viewModel.locationPermissionDenied {
                Text("Location access denied. Enable it in Settings → Privacy → Location Services so your spots can appear on friends' maps.")
                    .font(.caption)
                    .foregroundColor(AppColor.textFaint)
            }

            FriendMapView(viewModel: viewModel)
            FriendActivityFeed(viewModel: viewModel)
        }
    }
}

private struct FriendMapView: View {
    @ObservedObject var viewModel: MapActivityViewModel

    private var region: MKCoordinateRegion {
        if let first = viewModel.pins.first {
            return MKCoordinateRegion(
                center: first.coordinate,
                latitudinalMeters: 30_000,
                longitudinalMeters: 30_000
            )
        }
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: 39.15, longitude: -77.2),
            span: MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)
        )
    }

    var body: some View {
        Map(coordinateRegion: .constant(region), annotationItems: viewModel.pins) { pin in
            MapAnnotation(coordinate: pin.coordinate) {
                FriendPin(pin: pin)
            }
        }
        .frame(height: 164)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.teal.opacity(0.2), lineWidth: 1))
    }
}

private struct FriendPin: View {
    let pin: MapActivityPin

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().fill(AppColor.teal.opacity(0.18)).frame(width: 22, height: 22)
                Circle().fill(AppColor.teal).frame(width: 8, height: 8)
            }
            Text(pin.friendName)
                .font(.system(size: 9, weight: .semibold))
                .foregroundColor(AppColor.teal)
                .lineLimit(1)
        }
    }
}

private struct FriendActivityFeed: View {
    @ObservedObject var viewModel: MapActivityViewModel

    var body: some View {
        if viewModel.isLoading && viewModel.pins.isEmpty {
            HStack(spacing: 8) {
                ProgressView().tint(AppColor.textFaint)
                Text("Loading nearby activity…")
                    .font(.subheadline)
                    .foregroundColor(AppColor.textFaint)
            }
            .padding(.vertical, 12)
        } else if viewModel.pins.isEmpty {
            Text("No nearby spots yet. Friends need to enable \"Share mine\" to appear here.")
                .font(.caption)
                .foregroundColor(AppColor.textFaint)
                .padding(.vertical, 8)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(viewModel.pins.enumerated()), id: \.element.id) { index, pin in
                    NearbyRow(pin: pin)
                    if index < viewModel.pins.count - 1 {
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

private struct NearbyRow: View {
    let pin: MapActivityPin

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(AppColor.raised).frame(width: 34, height: 34)
                Text(String(pin.friendName.prefix(1)))
                    .font(.system(.caption, weight: .semibold))
                    .foregroundColor(AppColor.textMuted)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(pin.friendName)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundColor(AppColor.textMain)
                    Text("spotted a \(pin.carLabel)")
                        .font(.system(.subheadline))
                        .foregroundColor(AppColor.textMuted)
                }
                .lineLimit(1)
                Text(pin.locationLabel ?? "nearby")
                    .font(.system(.caption))
                    .foregroundColor(AppColor.textFaint)
            }
            Spacer()
            Text(pin.timeAgo)
                .font(.system(.caption))
                .foregroundColor(AppColor.textFaint)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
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
    let items:    [GroupDisplayItem]
    let onTap:    (GroupDisplayItem) -> Void
    let onCreate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Your Groups")

            if !items.isEmpty {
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
