import SwiftUI
import Auth
import Supabase

/// Settings screen, reached from Garage's gear icon. Account-level
/// controls (privacy, notifications, log out) live here rather than
/// cluttering the Garage profile header, which stays a plain summary.
struct SettingsView: View {
    @EnvironmentObject private var auth: AuthService
    @Environment(\.dismiss) private var dismiss
    @State private var profile: Profile?
    @State private var statsPrivate = false
    @State private var activityLocationEnabled = false
    @State private var locationSharingEnabled = true
    @State private var remindersEnabled = ReminderService.isEnabled
    @State private var gameNotificationsEnabled = true
    @State private var friendNotificationsEnabled = true
    @State private var spotEngagementNotificationsEnabled = true
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var showLogOutConfirmation = false

    private let userService = UserService()

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.background.ignoresSafeArea()

                if isLoading {
                    AppSpinner(size: 44)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        // Settings usually loads fast enough that a bare
                        // spinner would just flash for a frame or two —
                        // fading it in (rather than popping in instantly)
                        // reads as intentional either way, whether it's
                        // gone in an instant or sticks around on a slow
                        // connection.
                        .transition(.opacity)
                } else {
                    Form {
                        if let profile {
                            Section {
                                NavigationLink {
                                    EditProfileView(profile: profile) { updated in
                                        self.profile = updated
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        AvatarView(profile: profile, size: 40)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(profile.displayName ?? profile.username ?? "Edit profile")
                                                .foregroundColor(AppColor.textMain)
                                            if let username = profile.username {
                                                Text("@\(username)")
                                                    .font(.caption)
                                                    .foregroundColor(AppColor.textFaint)
                                            }
                                        }
                                    }
                                }
                            } header: {
                                Text("Profile")
                            }
                        }

                        Section {
                            Toggle(isOn: statsPrivacyBinding) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Private stats")
                                        .foregroundColor(AppColor.textMain)
                                    Text("When on, other users can see your basic profile but can't open your spotted cars, garage, or friends list.")
                                        .font(.caption)
                                        .foregroundColor(AppColor.textFaint)
                                }
                            }
                            .tint(AppColor.brakeOrange)

                            Toggle(isOn: activityLocationBinding) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Activity location")
                                        .foregroundColor(AppColor.textMain)
                                    Text("Controls whether your posts show a general location like city/state. Exact addresses are never shown.")
                                        .font(.caption)
                                        .foregroundColor(AppColor.textFaint)
                                }
                            }
                            .tint(AppColor.brakeOrange)

                            Toggle(isOn: locationSharingBinding) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Share my location")
                                        .foregroundColor(AppColor.textMain)
                                    Text("Controls whether your spots appear as pins on friends' Crew maps.")
                                        .font(.caption)
                                        .foregroundColor(AppColor.textFaint)
                                }
                            }
                            .tint(AppColor.brakeOrange)
                        } header: {
                            Text("Privacy")
                        }

                        Section {
                            Toggle(isOn: remindersBinding) {
                                Text("Daily reminder")
                                    .foregroundColor(AppColor.textMain)
                            }
                            .tint(AppColor.brakeOrange)

                            Toggle(isOn: gameNotificationsBinding) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Games")
                                        .foregroundColor(AppColor.textMain)
                                    Text("Game invites, invite accepts, and wins.")
                                        .font(.caption)
                                        .foregroundColor(AppColor.textFaint)
                                }
                            }
                            .tint(AppColor.brakeOrange)

                            Toggle(isOn: friendNotificationsBinding) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Friends")
                                        .foregroundColor(AppColor.textMain)
                                    Text("Friend requests and accepts.")
                                        .font(.caption)
                                        .foregroundColor(AppColor.textFaint)
                                }
                            }
                            .tint(AppColor.brakeOrange)

                            Toggle(isOn: spotEngagementNotificationsBinding) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Spot activity")
                                        .foregroundColor(AppColor.textMain)
                                    Text("Likes and comments on your spots.")
                                        .font(.caption)
                                        .foregroundColor(AppColor.textFaint)
                                }
                            }
                            .tint(AppColor.brakeOrange)
                        } header: {
                            Text("Notifications")
                        }

                        Section {
                            Button(role: .destructive) {
                                showLogOutConfirmation = true
                            } label: {
                                Text("Log out")
                            }
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundColor(AppColor.brakeOrange)
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .transition(.opacity)
                }
            }
            .animation(.easeIn(duration: 0.2), value: isLoading)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { await load() }
        .confirmationDialog(
            "Are you sure you want to log out?",
            isPresented: $showLogOutConfirmation,
            titleVisibility: .visible
        ) {
            Button("Log Out", role: .destructive, action: signOut)
            Button("Cancel", role: .cancel) {}
        }
    }

    private var statsPrivacyBinding: Binding<Bool> {
        Binding(
            get: { statsPrivate },
            set: { newValue in
                let previous = statsPrivate
                statsPrivate = newValue
                Task { await save(newValue, rollbackTo: previous) }
            }
        )
    }

    private var activityLocationBinding: Binding<Bool> {
        Binding(
            get: { activityLocationEnabled },
            set: { newValue in
                let previous = activityLocationEnabled
                activityLocationEnabled = newValue
                Task { await saveActivityLocation(newValue, rollbackTo: previous) }
            }
        )
    }

    /// `ReminderService.isEnabled` is a plain local preference (no
    /// Supabase round-trip, unlike the toggles above), so this just
    /// writes straight through — no loading/rollback needed.
    private var locationSharingBinding: Binding<Bool> {
        Binding(
            get: { locationSharingEnabled },
            set: { newValue in
                let previous = locationSharingEnabled
                locationSharingEnabled = newValue
                Task { await saveLocationSharing(newValue, rollbackTo: previous) }
            }
        )
    }

    private var remindersBinding: Binding<Bool> {
        Binding(
            get: { remindersEnabled },
            set: { newValue in
                remindersEnabled = newValue
                ReminderService.isEnabled = newValue
            }
        )
    }

    private var gameNotificationsBinding: Binding<Bool> {
        Binding(
            get: { gameNotificationsEnabled },
            set: { newValue in
                let previous = gameNotificationsEnabled
                gameNotificationsEnabled = newValue
                Task { await saveGameNotifications(newValue, rollbackTo: previous) }
            }
        )
    }

    private var friendNotificationsBinding: Binding<Bool> {
        Binding(
            get: { friendNotificationsEnabled },
            set: { newValue in
                let previous = friendNotificationsEnabled
                friendNotificationsEnabled = newValue
                Task { await saveFriendNotifications(newValue, rollbackTo: previous) }
            }
        )
    }

    private var spotEngagementNotificationsBinding: Binding<Bool> {
        Binding(
            get: { spotEngagementNotificationsEnabled },
            set: { newValue in
                let previous = spotEngagementNotificationsEnabled
                spotEngagementNotificationsEnabled = newValue
                Task { await saveSpotEngagementNotifications(newValue, rollbackTo: previous) }
            }
        )
    }

    private func signOut() {
        Task {
            try? await auth.signOut()
        }
    }

    /// Was 5 sequential `await`s (profile, stats privacy, activity
    /// location, location sharing, notification prefs) — each its own
    /// network round-trip, run one after another, stacking their latencies
    /// on top of each other on every open. That's what made this screen
    /// "awfully slow": nothing here was blocking the main thread, there was
    /// just no reason to wait for `fetchProfile()` before starting the
    /// other four, since only `fetchStatsPrivacy` actually needs anything
    /// from the profile (its `id`, which is just the signed-in user's id —
    /// already resolvable up front without waiting on the profile fetch).
    /// Fanning all five out with `async let` collapses this to roughly one
    /// round-trip's worth of latency, same pattern as `HomeViewModel
    /// .performLoadHomeFeed`.
    private func load() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            let userID = try await supabase.auth.session.user.id
            async let profileTask = userService.fetchProfile()
            async let statsPrivateTask = userService.fetchStatsPrivacy(id: userID)
            async let activityLocationTask = userService.fetchActivityLocationEnabled()
            async let locationSharingTask = userService.fetchLocationSharing()
            async let notificationPreferencesTask = userService.fetchNotificationPreferences()

            let (fetchedProfile, statsPrivateValue, activityLocationValue, locationSharingValue, notificationPreferences) = try await (
                profileTask, statsPrivateTask, activityLocationTask, locationSharingTask, notificationPreferencesTask
            )
            profile = fetchedProfile
            statsPrivate = statsPrivateValue
            activityLocationEnabled = activityLocationValue
            locationSharingEnabled = locationSharingValue
            gameNotificationsEnabled = notificationPreferences.gameNotificationsEnabled
            friendNotificationsEnabled = notificationPreferences.friendNotificationsEnabled
            spotEngagementNotificationsEnabled = notificationPreferences.spotEngagementNotificationsEnabled
            errorMessage = nil
        } onError: { message in
            self.errorMessage = message
        }
    }

    private func save(_ enabled: Bool, rollbackTo previous: Bool) async {
        await runCatchingCancellation {
            try await userService.updateStatsPrivacy(enabled: enabled)
            errorMessage = nil
        } onError: { message in
            self.statsPrivate = previous
            self.errorMessage = message
        }
    }

    private func saveActivityLocation(_ enabled: Bool, rollbackTo previous: Bool) async {
        await runCatchingCancellation {
            try await userService.updateActivityLocationEnabled(enabled)
            errorMessage = nil
        } onError: { message in
            self.activityLocationEnabled = previous
            self.errorMessage = message
        }
    }

    private func saveLocationSharing(_ enabled: Bool, rollbackTo previous: Bool) async {
        await runCatchingCancellation {
            try await userService.updateLocationSharing(enabled: enabled)
            errorMessage = nil
        } onError: { message in
            self.locationSharingEnabled = previous
            self.errorMessage = message
        }
    }

    private func saveGameNotifications(_ enabled: Bool, rollbackTo previous: Bool) async {
        await runCatchingCancellation {
            try await userService.updateGameNotificationsEnabled(enabled)
            errorMessage = nil
        } onError: { message in
            self.gameNotificationsEnabled = previous
            self.errorMessage = message
        }
    }

    private func saveFriendNotifications(_ enabled: Bool, rollbackTo previous: Bool) async {
        await runCatchingCancellation {
            try await userService.updateFriendNotificationsEnabled(enabled)
            errorMessage = nil
        } onError: { message in
            self.friendNotificationsEnabled = previous
            self.errorMessage = message
        }
    }

    private func saveSpotEngagementNotifications(_ enabled: Bool, rollbackTo previous: Bool) async {
        await runCatchingCancellation {
            try await userService.updateSpotEngagementNotificationsEnabled(enabled)
            errorMessage = nil
        } onError: { message in
            self.spotEngagementNotificationsEnabled = previous
            self.errorMessage = message
        }
    }
}

#Preview {
    SettingsView()
        .environmentObject(AuthService())
}
