import SwiftUI
import Auth
import Supabase

/// Minimal settings screen, reached from Garage's "Edit" affordance.
/// Currently just stats privacy; a natural home for future account-level
/// preferences.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var statsPrivate = false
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
                        } header: {
                            Text("Privacy")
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

    private func load() async {
        isLoading = true
        defer { isLoading = false }
        await runCatchingCancellation {
            let userID = try await supabase.auth.session.user.id
            statsPrivate = try await userService.fetchStatsPrivacy(id: userID)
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
}

#Preview {
    SettingsView()
}
