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

// MARK: - Root View

struct CrewView: View {
    @StateObject private var viewModel = CrewViewModel()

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

                InviteFriendsSection(
                    friends:        viewModel.suggestedFriends,
                    pendingIDs:     viewModel.pendingIDs,
                    isLoading:      viewModel.isLoading,
                    contacts:       viewModel.contactSuggestions,
                    contactsStatus: viewModel.contactsStatus,
                    onInvite:       { p in Task { await viewModel.sendFriendRequest(to: p) } },
                    onRequestContacts: { Task { await viewModel.requestContactsAccess() } }
                )

                NearbyActivitySection()
                GroupsSection()
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .background(AppColor.background)
        .navigationTitle("Crew")
        .navigationBarTitleDisplayMode(.large)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task { await viewModel.start() }
        .onDisappear { Task { await viewModel.stop() } }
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

// MARK: - Nearby Activity (static placeholder)

private struct NearbyActivitySection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Nearby Activity")
            MapPlaceholder()
            ActivityFeed()
        }
    }
}

private struct MapPlaceholder: View {
    private let mapHeight: CGFloat = 164
    private let mapBg = Color(hex: 0x0E1F1C)

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = mapHeight

            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(mapBg)

                Canvas { ctx, _ in
                    var grid = Path()
                    stride(from: CGFloat(0), through: w, by: 38).forEach { x in
                        grid.move(to: .init(x: x, y: 0)); grid.addLine(to: .init(x: x, y: h))
                    }
                    stride(from: CGFloat(0), through: h, by: 28).forEach { y in
                        grid.move(to: .init(x: 0, y: y)); grid.addLine(to: .init(x: w, y: y))
                    }
                    ctx.stroke(grid, with: .color(AppColor.teal.opacity(0.07)), lineWidth: 0.5)

                    var roads = Path()
                    roads.move(to: .init(x: 0, y: h * 0.52)); roads.addLine(to: .init(x: w, y: h * 0.44))
                    roads.move(to: .init(x: w * 0.38, y: 0)); roads.addLine(to: .init(x: w * 0.43, y: h))
                    ctx.stroke(roads, with: .color(AppColor.teal.opacity(0.2)), lineWidth: 1.5)
                }
                .clipShape(RoundedRectangle(cornerRadius: 12))

                MapDot(label: "Declan", count: 108).position(x: w * 0.22, y: h * 0.45)
                MapDot(label: "Dev",    count: 97) .position(x: w * 0.56, y: h * 0.32)
                MapDot(label: "Rohan",  count: nil) .position(x: w * 0.80, y: h * 0.62)

                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Text("Olney · Rockville · Silver Spring")
                            .font(.system(size: 10))
                            .foregroundColor(AppColor.teal.opacity(0.45))
                            .padding(.trailing, 12).padding(.bottom, 8)
                    }
                }
                RoundedRectangle(cornerRadius: 12).stroke(AppColor.teal.opacity(0.2), lineWidth: 1)
            }
            .frame(width: w, height: h)
        }
        .frame(height: mapHeight)
    }
}

private struct MapDot: View {
    let label: String
    let count: Int?
    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().fill(AppColor.teal.opacity(0.18)).frame(width: 22, height: 22)
                Circle().fill(AppColor.teal).frame(width: 8, height: 8)
            }
            Text(label).font(.system(size: 9, weight: .semibold)).foregroundColor(AppColor.teal)
            if let count {
                Text("\(count)").font(.system(size: 8, weight: .medium)).foregroundColor(AppColor.teal.opacity(0.65))
            }
        }
    }
}

private struct ActivityFeed: View {
    private let items = CrewData.nearbyActivity
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                ActivityRow(item: item)
                if index < items.count - 1 {
                    Divider().background(AppColor.border).padding(.leading, 54)
                }
            }
        }
        .background(AppColor.surface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
    }
}

private struct ActivityRow: View {
    let item: NearbyActivityItem
    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(AppColor.raised).frame(width: 34, height: 34)
                Text(String(item.userName.prefix(1)))
                    .font(.system(.caption, weight: .semibold)).foregroundColor(AppColor.textMuted)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(item.userName).font(.system(.subheadline, weight: .semibold)).foregroundColor(AppColor.textMain)
                    Text(item.action).font(.system(.subheadline)).foregroundColor(AppColor.textMuted)
                }
                .lineLimit(1)
                Text(item.location).font(.system(.caption)).foregroundColor(AppColor.textFaint)
            }
            Spacer()
            Text(item.timeAgo).font(.system(.caption)).foregroundColor(AppColor.textFaint)
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }
}

// MARK: - Groups (static placeholder)

private struct GroupsSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Your Groups")
            VStack(spacing: 0) {
                ForEach(Array(CrewData.groups.enumerated()), id: \.element.id) { index, group in
                    GroupRow(group: group)
                    if index < CrewData.groups.count - 1 {
                        Divider().background(AppColor.border).padding(.leading, 54)
                    }
                }
            }
            .background(AppColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))

            Button(action: {}) {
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
    let group: CrewGroup
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(AppColor.raised).frame(width: 36, height: 36)
                Image(systemName: "person.3.fill").font(.system(.caption)).foregroundColor(AppColor.textMuted)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(group.name).font(.system(.subheadline, weight: .semibold)).foregroundColor(AppColor.textMain)
                Text(group.lastActivity).font(.system(.caption)).foregroundColor(AppColor.textFaint).lineLimit(1)
            }
            Spacer()
            HStack(spacing: 3) {
                Text("\(group.memberCount)").font(.system(.caption, weight: .medium)).foregroundColor(AppColor.textMuted)
                Image(systemName: "person.fill").font(.system(size: 9)).foregroundColor(AppColor.textFaint)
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
