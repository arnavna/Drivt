import SwiftUI
import Combine

struct GroupDetailView: View {
    @StateObject private var viewModel: GroupDetailViewModel
    @State private var showInvite = false
    @State private var previewedUserID: UUID?
    @State private var showDeleteConfirmation = false
    @Environment(\.dismiss) private var dismiss

    init(group: Group, userRole: GroupMemberRole) {
        _viewModel = StateObject(wrappedValue: GroupDetailViewModel(group: group, userRole: userRole))
    }

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            if viewModel.isLoading && viewModel.members.isEmpty {
                ProgressView().tint(AppColor.textMuted)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        membersSection
                        activitySection
                        if !viewModel.challenges.isEmpty {
                            gamesSection
                        }
                        Spacer(minLength: 40)
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                }
            }
        }
        .navigationTitle(viewModel.group.name)
        .navigationBarTitleDisplayMode(.large)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
            if viewModel.userRole == .owner {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(role: .destructive) {
                        showDeleteConfirmation = true
                    } label: {
                        Image(systemName: "trash")
                    }
                }
            }
        }
        .task { await viewModel.load() }
        .sheet(isPresented: $showInvite, onDismiss: {
            Task { await viewModel.load() }
        }) {
            InviteToGroupSheet(viewModel: viewModel)
        }
        .sheet(item: $previewedUserID) { userID in
            ProfilePreviewView(userID: userID)
        }
        .confirmationDialog(
            "Delete \(viewModel.group.name)?",
            isPresented: $showDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Delete Group", role: .destructive) {
                Task { await viewModel.deleteGroup() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the group for everyone in it. This can't be undone.")
        }
        .onChange(of: viewModel.didDeleteGroup) { _, didDelete in
            if didDelete { dismiss() }
        }
        .alert("Error",
               isPresented: Binding(
                get: { viewModel.errorMessage != nil },
                set: { if !$0 { viewModel.errorMessage = nil } }
               )) {
            Button("OK", role: .cancel) { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    // MARK: - Members section

    private var membersSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Members")
                    .font(.system(.headline, weight: .semibold))
                    .foregroundColor(AppColor.textMain)
                Spacer()
                if viewModel.userRole == .owner {
                    Button {
                        Task { await viewModel.loadEligibleFriends() }
                        showInvite = true
                    } label: {
                        Label("Invite", systemImage: "person.badge.plus")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(AppColor.brakeOrange)
                    }
                }
            }

            if viewModel.members.isEmpty {
                Text("No members yet.")
                    .font(.subheadline)
                    .foregroundColor(AppColor.textFaint)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(viewModel.members.enumerated()), id: \.element.id) { index, member in
                        MemberRow(member: member, onTapAvatar: { previewedUserID = member.userID })
                        if index < viewModel.members.count - 1 {
                            Divider().background(AppColor.border).padding(.leading, 52)
                        }
                    }
                }
                .background(AppColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
            }
        }
    }

    // MARK: - Activity section

    private var activitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Recent Activity")
                .font(.system(.headline, weight: .semibold))
                .foregroundColor(AppColor.textMain)

            if viewModel.activities.isEmpty {
                Text("No activity yet.")
                    .font(.subheadline)
                    .foregroundColor(AppColor.textFaint)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .background(AppColor.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
            } else {
                let visible = Array(viewModel.activities.prefix(15))
                VStack(spacing: 0) {
                    ForEach(Array(visible.enumerated()), id: \.element.id) { index, entry in
                        GroupActivityRow(entry: entry, onTapAvatar: { previewedUserID = entry.actorID })
                        if index < visible.count - 1 {
                            Divider().background(AppColor.border).padding(.leading, 52)
                        }
                    }
                }
                .background(AppColor.surface)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
            }
        }
    }

    // MARK: - Games section

    private var gamesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Group Games")
                .font(.system(.headline, weight: .semibold))
                .foregroundColor(AppColor.textMain)

            VStack(spacing: 0) {
                ForEach(Array(viewModel.challenges.enumerated()), id: \.element.id) { index, challenge in
                    GroupChallengeRow(challenge: challenge)
                    if index < viewModel.challenges.count - 1 {
                        Divider().background(AppColor.border).padding(.leading, 52)
                    }
                }
            }
            .background(AppColor.surface)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
        }
    }
}

// MARK: - Member row

private struct MemberRow: View {
    let member: GroupMember
    let onTapAvatar: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(
                displayName: member.profile?.displayName,
                username: member.profile?.username,
                avatarURL: member.profile?.avatarURL,
                size: 36,
                onTap: onTapAvatar
            )
            Text(member.profile?.label ?? "Member")
                .font(.subheadline)
                .foregroundColor(AppColor.textMain)
            Spacer()
            if member.role == .owner {
                Text("Owner")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(AppColor.brakeOrange)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(AppColor.brakeOrange.opacity(0.12))
                    .cornerRadius(4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

// MARK: - Activity row

private struct GroupActivityRow: View {
    let entry: ActivityFeedEntry
    let onTapAvatar: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(
                displayName: entry.actor?.displayName,
                username: entry.actor?.username,
                avatarURL: entry.actor?.avatarURL,
                size: 36,
                onTap: onTapAvatar
            )
            VStack(alignment: .leading, spacing: 2) {
                Text(activityText)
                    .font(.subheadline)
                    .foregroundColor(AppColor.textMain)
                    .lineLimit(2)
                Text(entry.createdAt.groupRelativeLabel)
                    .font(.caption)
                    .foregroundColor(AppColor.textFaint)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var activityText: String {
        let actor = entry.actor?.label ?? "Someone"
        switch entry.type {
        case .carSpotted:
            let car = entry.spot.map { "\($0.make) \($0.model)" } ?? "a car"
            return "\(actor) spotted a \(car)"
        case .carAdded:
            let car = entry.car.map { "\($0.make) \($0.model)" } ?? "a car"
            return "\(actor) added \(car) to their garage"
        case .driveLogged:
            if let miles = entry.drive?.distanceMiles {
                return "\(actor) logged a \(String(format: "%.0f", miles))mi drive"
            }
            return "\(actor) logged a drive"
        case .friendAccepted:
            return "\(actor) made a new friend"
        default:
            return "\(actor) was active"
        }
    }
}

// MARK: - Challenge row

private struct GroupChallengeRow: View {
    let challenge: Challenge

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(AppColor.raised).frame(width: 36, height: 36)
                Image(systemName: "flag.fill")
                    .font(.system(.caption))
                    .foregroundColor(AppColor.teal)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(challenge.title)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(AppColor.textMain)
                Text(challenge.isExpired ? "Ended" : "\(challenge.timeLeftLabel) left")
                    .font(.caption)
                    .foregroundColor(challenge.isExpired ? AppColor.textFaint : AppColor.teal)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}

// MARK: - Invite sheet

private struct InviteToGroupSheet: View {
    @ObservedObject var viewModel: GroupDetailViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var previewedUserID: UUID?

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.background.ignoresSafeArea()

                if viewModel.eligibleFriends.isEmpty {
                    Text("All your friends are already in this group.")
                        .font(.subheadline)
                        .foregroundColor(AppColor.textFaint)
                        .multilineTextAlignment(.center)
                        .padding()
                } else {
                    List {
                        ForEach(viewModel.eligibleFriends) { friend in
                            InvitableFriendRow(
                                friend: friend,
                                onTapAvatar: { previewedUserID = friend.id },
                                onInvite: { Task { await viewModel.inviteFriend(userID: friend.id) } }
                            )
                            .listRowBackground(AppColor.surface)
                        }
                    }
                    .listStyle(.plain)
                    .background(AppColor.background)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("Invite Friends")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(item: $previewedUserID) { userID in
            ProfilePreviewView(userID: userID)
        }
    }
}

private struct InvitableFriendRow: View {
    let friend: Profile
    let onTapAvatar: () -> Void
    let onInvite: () -> Void
    @State private var invited = false

    var body: some View {
        HStack(spacing: 12) {
            AvatarView(profile: friend, size: 36, onTap: onTapAvatar)
            Text(friend.displayName ?? friend.username ?? "Unknown")
                .font(.subheadline)
                .foregroundColor(AppColor.textMain)
            Spacer()
            if invited {
                Text("Invited")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppColor.textFaint)
            } else {
                Button("Invite") {
                    invited = true
                    onInvite()
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(AppColor.brakeOrange)
            }
        }
        .padding(.vertical, 6)
    }
}

// MARK: - Date helper

private extension Date {
    var groupRelativeLabel: String {
        let s = -timeIntervalSinceNow
        if s < 60    { return "Just now" }
        if s < 3600  { return "\(Int(s / 60))m ago" }
        if s < 86400 { return "\(Int(s / 3600))h ago" }
        return "\(Int(s / 86400))d ago"
    }
}

#Preview {
    NavigationStack {
        GroupDetailView(
            group: Group(id: UUID(), name: "Olney Drivers", ownerID: UUID(), createdAt: .now),
            userRole: .owner
        )
    }
}
