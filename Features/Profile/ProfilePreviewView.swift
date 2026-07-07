import SwiftUI

/// Lets call sites present `ProfilePreviewView` with `.sheet(item:)` keyed
/// directly on a tapped avatar's user id, without a wrapper struct.
extension UUID: Identifiable {
    public var id: UUID { self }
}

/// Lightweight profile preview sheet — opened by tapping any avatar
/// across the app (Home feed, leaderboards, friend/group cards). A small
/// social preview, not a settings page: avatar, name, basic stats,
/// recent spots, and a way to see their full garage. Rarity/points
/// internals are never shown here — only counts.
struct ProfilePreviewView: View {
    @StateObject private var viewModel: ProfilePreviewViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showGarage = false
    @State private var showSpotted = false
    @State private var showFriends = false

    init(userID: UUID) {
        _viewModel = StateObject(wrappedValue: ProfilePreviewViewModel(userID: userID))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.background.ignoresSafeArea()

                if viewModel.isLoading && viewModel.profile == nil {
                    ProgressView().tint(AppColor.textFaint)
                } else if let profile = viewModel.profile {
                    ScrollView {
                        VStack(spacing: 20) {
                            header(profile)
                            statsRow
                            recentActivitySection
                            viewGarageButton
                        }
                        .padding(16)
                    }
                } else if let errorMessage = viewModel.errorMessage {
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundColor(AppColor.textMuted)
                        .padding(24)
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .navigationDestination(isPresented: $showGarage) {
                if let profile = viewModel.profile {
                    UserGarageGridView(userID: profile.id, displayName: displayName(profile))
                }
            }
            .navigationDestination(isPresented: $showSpotted) {
                if let profile = viewModel.profile {
                    UserSpottedCarsGridView(userID: profile.id, displayName: displayName(profile))
                }
            }
            .navigationDestination(isPresented: $showFriends) {
                if let profile = viewModel.profile {
                    UserFriendsListView(userID: profile.id, displayName: displayName(profile))
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { await viewModel.load() }
    }

    // MARK: - Header

    private func header(_ profile: Profile) -> some View {
        VStack(spacing: 10) {
            AvatarView(profile: profile, size: 88)
            VStack(spacing: 2) {
                Text(displayName(profile))
                    .font(.title3.weight(.semibold))
                    .foregroundColor(AppColor.textMain)
                if let username = profile.username {
                    Text("@\(username)")
                        .font(.subheadline)
                        .foregroundColor(AppColor.textFaint)
                }
            }
        }
        .padding(.top, 8)
    }

    private func displayName(_ profile: Profile) -> String {
        profile.displayName ?? profile.username ?? "Driver"
    }

    // MARK: - Stats

    private var statsRow: some View {
        HStack(spacing: 0) {
            if viewModel.isOwnProfile {
                statCell(value: viewModel.spottedCount, label: "Spotted")
                divider
                statCell(value: viewModel.garageCount, label: "Cars")
                divider
                statCell(value: viewModel.friendsCount, label: "Friends")
                divider
                statCell(value: viewModel.groupsCount, label: "Groups")
            } else {
                statCell(
                    value: viewModel.spottedCount, label: "Spotted",
                    isLocked: !viewModel.canViewDetails,
                    onTap: viewModel.canViewDetails ? { showSpotted = true } : nil
                )
                divider
                statCell(
                    value: viewModel.garageCount, label: "Cars",
                    isLocked: !viewModel.canViewDetails,
                    onTap: viewModel.canViewDetails ? { showGarage = true } : nil
                )
                divider
                statCell(
                    value: viewModel.friendsCount, label: "Friends",
                    isLocked: !viewModel.canViewDetails,
                    onTap: viewModel.canViewDetails ? { showFriends = true } : nil
                )
            }
        }
        .padding(.vertical, 12)
        .background(AppColor.raised)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppColor.border, lineWidth: 1))
    }

    private var divider: some View {
        Rectangle()
            .fill(AppColor.border)
            .frame(width: 1, height: 28)
    }

    @ViewBuilder
    private func statCell(value: Int?, label: String, isLocked: Bool = false, onTap: (() -> Void)? = nil) -> some View {
        if let onTap {
            Button(action: onTap) { statCellContent(value: value, label: label, isLocked: isLocked) }
                .buttonStyle(.plain)
        } else {
            statCellContent(value: value, label: label, isLocked: isLocked)
        }
    }

    private func statCellContent(value: Int?, label: String, isLocked: Bool) -> some View {
        VStack(spacing: 2) {
            if isLocked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 13))
                    .foregroundColor(AppColor.textFaint)
            } else {
                Text(value.map(String.init) ?? "—")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(AppColor.textMain)
            }
            Text(isLocked ? "Private" : label)
                .font(.caption2.weight(.medium))
                .foregroundColor(AppColor.textFaint)
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - Recent activity

    private var recentActivitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Recent activity")
                .font(.caption.weight(.semibold))
                .foregroundColor(AppColor.textFaint)
                .textCase(.uppercase)
                .kerning(0.4)

            if !viewModel.canViewDetails {
                privateNotice("This user's activity is private.")
            } else if viewModel.recentSpots.isEmpty {
                Text("No spots yet.")
                    .font(.subheadline)
                    .foregroundColor(AppColor.textFaint)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(AppColor.raised)
                    .cornerRadius(10)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppColor.border, lineWidth: 1))
            } else {
                VStack(spacing: 8) {
                    ForEach(viewModel.recentSpots) { spot in
                        recentSpotRow(spot)
                    }
                }
            }
        }
    }

    private func privateNotice(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "lock.fill")
                .foregroundColor(AppColor.textFaint)
            Text(text)
                .font(.subheadline)
                .foregroundColor(AppColor.textFaint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(AppColor.raised)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppColor.border, lineWidth: 1))
    }

    private func recentSpotRow(_ spot: Spot) -> some View {
        HStack(spacing: 12) {
            ZStack {
                AppColor.surface
                if let urlString = spot.imageURL, let url = URL(string: urlString) {
                    AsyncImage(url: url) { image in
                        image.resizable().scaledToFill()
                    } placeholder: {
                        Car2DSilhouette(type: .infer(make: spot.make, model: spot.model), tint: AppColor.textFaint)
                            .padding(6)
                    }
                } else {
                    Car2DSilhouette(type: .infer(make: spot.make, model: spot.model), tint: AppColor.textFaint)
                        .padding(6)
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text(spot.displayTitle)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(AppColor.textMain)
                Text(spot.displayLocation)
                    .font(.caption)
                    .foregroundColor(AppColor.textFaint)
            }
            Spacer()
        }
        .padding(10)
        .background(AppColor.raised)
        .cornerRadius(10)
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppColor.border, lineWidth: 1))
    }

    // MARK: - View Garage

    @ViewBuilder
    private var viewGarageButton: some View {
        if viewModel.canViewDetails {
            Button {
                showGarage = true
            } label: {
                Text("View Garage")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(AppColor.brakeOrange)
                    .cornerRadius(10)
            }
        } else {
            privateNotice("This user's garage is private.")
        }
    }
}

#Preview {
    ProfilePreviewView(userID: UUID())
}
