import SwiftUI
import Auth

/// Settings screen, reached from Garage's gear icon. Account-level
/// controls (privacy, notifications, log out) live here rather than
/// cluttering the Garage profile header, which stays a plain summary.
struct SettingsView: View {
    @EnvironmentObject private var auth: AuthService
    @Environment(\.dismiss) private var dismiss
    @State private var profile: Profile?
    @State private var statsPrivate = false
    @State private var activityLocationEnabled = false
    @State private var remindersEnabled = ReminderService.isEnabled
    @State private var isLoading = true
    @State private var errorMessage: String?

    private let userService = UserService()

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.background.ignoresSafeArea()

                if isLoading {
                    ProgressView().tint(AppColor.textFaint)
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
                        } header: {
                            Text("Privacy")
                        }

                        Section {
                            Toggle(isOn: remindersBinding) {
                                Text("Daily reminder")
                                    .foregroundColor(AppColor.textMain)
                            }
                            .tint(AppColor.brakeOrange)
                        } header: {
                            Text("Notifications")
                        }

                        Section {
                            Button(role: .destructive, action: signOut) {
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
                }
            }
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
    private var remindersBinding: Binding<Bool> {
        Binding(
            get: { remindersEnabled },
            set: { newValue in
                remindersEnabled = newValue
                ReminderService.isEnabled = newValue
            }
        )
    }

    private func signOut() {
        Task {
            try? await auth.signOut()
        }
    }

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            let fetchedProfile = try await userService.fetchProfile()
            profile = fetchedProfile
            statsPrivate = try await userService.fetchStatsPrivacy(id: fetchedProfile.id)
            activityLocationEnabled = try await userService.fetchActivityLocationEnabled()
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
}

#Preview {
    SettingsView()
        .environmentObject(AuthService())
}
