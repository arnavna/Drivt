import SwiftUI

// MARK: - Theme colors (local to Crew; move to Components when shared)
private extension Color {
    static let apexBackground = Color(red: 0.051, green: 0.047, blue: 0.039)  // #0D0C0A
    static let apexSurface    = Color(red: 0.094, green: 0.078, blue: 0.059)  // #18140F
    static let apexRaised     = Color(red: 0.129, green: 0.106, blue: 0.078)  // #211B14
    static let apexBorder     = Color(red: 0.200, green: 0.157, blue: 0.118)  // #33281E
    static let apexOrange     = Color(red: 1.000, green: 0.333, blue: 0.220)  // #FF5538
    static let apexTeal       = Color(red: 0.094, green: 0.749, blue: 0.639)  // #18BFA3
    static let apexGreen      = Color(red: 0.298, green: 0.788, blue: 0.435)  // #4CC96F
    static let apexTextMain   = Color(red: 0.969, green: 0.949, blue: 0.918)  // #F7F2EA
    static let apexTextMuted  = Color(red: 0.651, green: 0.604, blue: 0.553)  // #A69A8D
    static let apexTextFaint  = Color(red: 0.435, green: 0.400, blue: 0.369)  // #6F665E
    static let apexMapBg      = Color(red: 0.055, green: 0.122, blue: 0.110)  // #0E1F1C
}

// MARK: - Root View

struct CrewView: View {
    @StateObject private var viewModel = CrewViewModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {

                if !viewModel.incomingRequests.isEmpty {
                    IncomingRequestsSection(
                        requests: viewModel.incomingRequests,
                        onAccept:  { r in Task { await viewModel.acceptRequest(r) } },
                        onDecline: { r in Task { await viewModel.declineRequest(r) } }
                    )
                }

                InviteFriendsSection(
                    friends:    viewModel.suggestedFriends,
                    pendingIds: viewModel.pendingIds,
                    isLoading:  viewModel.isLoading,
                    onInvite:   { u in Task { await viewModel.sendFriendRequest(to: u) } }
                )

                NearbyActivitySection()
                GroupsSection()
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 40)
        }
        .background(Color.apexBackground)
        .navigationTitle("Crew")
        .navigationBarTitleDisplayMode(.large)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .task { await viewModel.load() }
        .alert("Error", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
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
            .foregroundColor(.apexTextMain)
    }
}

// MARK: - Incoming Requests Section

private struct IncomingRequestsSection: View {
    let requests: [IncomingRequest]
    let onAccept:  (IncomingRequest) -> Void
    let onDecline: (IncomingRequest) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 6) {
                SectionHeader(title: "Friend Requests")
                Text("\(requests.count)")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundColor(.apexOrange)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.apexOrange.opacity(0.15))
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
                        Divider()
                            .background(Color.apexBorder)
                            .padding(.leading, 54)
                    }
                }
            }
            .background(Color.apexSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.apexBorder, lineWidth: 1))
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
                Circle()
                    .fill(Color.apexRaised)
                    .frame(width: 38, height: 38)
                Text(request.sender.initials)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundColor(.apexTextMuted)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(request.sender.displayName)
                    .font(.system(.subheadline, weight: .semibold))
                    .foregroundColor(.apexTextMain)
                if let car = request.sender.carLabel {
                    Text(car)
                        .font(.system(.caption))
                        .foregroundColor(.apexTextFaint)
                }
            }

            Spacer()

            HStack(spacing: 8) {
                Button(action: onDecline) {
                    Text("Decline")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundColor(.apexTextMuted)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.apexRaised)
                        .clipShape(Capsule())
                        .overlay(Capsule().stroke(Color.apexBorder, lineWidth: 1))
                }
                Button(action: onAccept) {
                    Text("Accept")
                        .font(.system(.caption, weight: .semibold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.apexGreen)
                        .clipShape(Capsule())
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }
}

// MARK: - Invite Friends Section

private struct InviteFriendsSection: View {
    let friends:    [UserProfile]
    let pendingIds: Set<UUID>
    let isLoading:  Bool
    let onInvite:   (UserProfile) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeader(title: "Invite Friends")
                Spacer()
                Button("See All") {}
                    .font(.system(.subheadline))
                    .foregroundColor(.apexTextMuted)
            }

            if isLoading && friends.isEmpty {
                HStack {
                    ProgressView()
                        .tint(Color.apexTextFaint)
                    Text("Loading…")
                        .font(.system(.caption))
                        .foregroundColor(.apexTextFaint)
                }
                .padding(.vertical, 8)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(friends) { user in
                            FriendCard(
                                user:      user,
                                isPending: pendingIds.contains(user.id),
                                onInvite:  { onInvite(user) }
                            )
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}

private struct FriendCard: View {
    let user:      UserProfile
    let isPending: Bool
    let onInvite:  () -> Void

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(Color.apexRaised)
                    .frame(width: 52, height: 52)
                Text(user.initials)
                    .font(.system(.title3, weight: .semibold))
                    .foregroundColor(.apexTextMuted)
            }

            VStack(spacing: 2) {
                Text(user.displayName)
                    .font(.system(.subheadline, weight: .medium))
                    .foregroundColor(.apexTextMain)
                    .lineLimit(1)
                Text(user.carLabel ?? "—")
                    .font(.system(.caption))
                    .foregroundColor(.apexTextFaint)
                    .lineLimit(1)
            }

            Button(action: onInvite) {
                Text(isPending ? "Pending" : "Invite")
                    .font(.system(.caption, weight: .semibold))
                    .foregroundColor(isPending ? .apexTextMuted : .white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .background(isPending ? Color.apexRaised : Color.apexOrange)
                    .clipShape(Capsule())
            }
            .disabled(isPending)
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 12)
        .frame(width: 118)
        .background(Color.apexSurface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.apexBorder, lineWidth: 1))
    }
}

// MARK: - Nearby Activity (static)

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

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = mapHeight

            ZStack {
                RoundedRectangle(cornerRadius: 12).fill(Color.apexMapBg)

                Canvas { ctx, _ in
                    var grid = Path()
                    stride(from: CGFloat(0), through: w, by: 38).forEach { x in
                        grid.move(to: .init(x: x, y: 0))
                        grid.addLine(to: .init(x: x, y: h))
                    }
                    stride(from: CGFloat(0), through: h, by: 28).forEach { y in
                        grid.move(to: .init(x: 0, y: y))
                        grid.addLine(to: .init(x: w, y: y))
                    }
                    ctx.stroke(grid, with: .color(Color.apexTeal.opacity(0.07)), lineWidth: 0.5)

                    var roads = Path()
                    roads.move(to: .init(x: 0, y: h * 0.52))
                    roads.addLine(to: .init(x: w, y: h * 0.44))
                    roads.move(to: .init(x: w * 0.38, y: 0))
                    roads.addLine(to: .init(x: w * 0.43, y: h))
                    ctx.stroke(roads, with: .color(Color.apexTeal.opacity(0.2)), lineWidth: 1.5)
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
                            .foregroundColor(.apexTeal.opacity(0.45))
                            .padding(.trailing, 12)
                            .padding(.bottom, 8)
                    }
                }

                RoundedRectangle(cornerRadius: 12).stroke(Color.apexTeal.opacity(0.2), lineWidth: 1)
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
                Circle().fill(Color.apexTeal.opacity(0.18)).frame(width: 22, height: 22)
                Circle().fill(Color.apexTeal).frame(width: 8, height: 8)
            }
            Text(label).font(.system(size: 9, weight: .semibold)).foregroundColor(.apexTeal)
            if let count {
                Text("\(count)").font(.system(size: 8, weight: .medium)).foregroundColor(.apexTeal.opacity(0.65))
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
                    Divider().background(Color.apexBorder).padding(.leading, 54)
                }
            }
        }
        .background(Color.apexSurface)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.apexBorder, lineWidth: 1))
    }
}

private struct ActivityRow: View {
    let item: NearbyActivityItem

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(Color.apexRaised).frame(width: 34, height: 34)
                Text(String(item.userName.prefix(1)))
                    .font(.system(.caption, weight: .semibold))
                    .foregroundColor(.apexTextMuted)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(item.userName)
                        .font(.system(.subheadline, weight: .semibold))
                        .foregroundColor(.apexTextMain)
                    Text(item.action)
                        .font(.system(.subheadline))
                        .foregroundColor(.apexTextMuted)
                }
                .lineLimit(1)
                Text(item.location).font(.system(.caption)).foregroundColor(.apexTextFaint)
            }
            Spacer()
            Text(item.timeAgo).font(.system(.caption)).foregroundColor(.apexTextFaint)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

// MARK: - Groups (static)

private struct GroupsSection: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Your Groups")

            VStack(spacing: 0) {
                ForEach(Array(CrewData.groups.enumerated()), id: \.element.id) { index, group in
                    GroupRow(group: group)
                    if index < CrewData.groups.count - 1 {
                        Divider().background(Color.apexBorder).padding(.leading, 54)
                    }
                }
            }
            .background(Color.apexSurface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.apexBorder, lineWidth: 1))

            Button(action: {}) {
                HStack(spacing: 8) {
                    Image(systemName: "plus").font(.system(.subheadline, weight: .semibold))
                    Text("Create New Group").font(.system(.subheadline, weight: .semibold))
                }
                .foregroundColor(.apexOrange)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Color.apexSurface)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.apexOrange.opacity(0.3), lineWidth: 1))
            }
        }
    }
}

private struct GroupRow: View {
    let group: CrewGroup

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(Color.apexRaised).frame(width: 36, height: 36)
                Image(systemName: "person.3.fill").font(.system(.caption)).foregroundColor(.apexTextMuted)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(group.name).font(.system(.subheadline, weight: .semibold)).foregroundColor(.apexTextMain)
                Text(group.lastActivity).font(.system(.caption)).foregroundColor(.apexTextFaint).lineLimit(1)
            }
            Spacer()
            HStack(spacing: 3) {
                Text("\(group.memberCount)").font(.system(.caption, weight: .medium)).foregroundColor(.apexTextMuted)
                Image(systemName: "person.fill").font(.system(size: 9)).foregroundColor(.apexTextFaint)
            }
            Image(systemName: "chevron.right").font(.system(.caption, weight: .medium)).foregroundColor(.apexTextFaint)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 12)
    }
}

// MARK: - Preview

#Preview {
    NavigationStack {
        CrewView()
    }
}
