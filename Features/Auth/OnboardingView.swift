import SwiftUI
import PhotosUI
import NukeUI
import Nuke

/// First-run screen for a signed-in user whose `profiles.username` is still
/// null. Collects a unique username and an optional avatar, then hands the
/// updated `Profile` back so RootView can route into the main tabs.
struct OnboardingView: View {
    let profile: Profile
    let onComplete: (Profile) -> Void

    private let userService = UserService()

    @State private var username = ""
    @State private var usernameStatus: UsernameStatus = .idle
    @State private var usernameCheckTask: Task<Void, Never>?

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var selectedImageData: Data?

    @State private var isSaving = false
    @State private var errorMessage: String?

    private enum UsernameStatus: Equatable {
        case idle, checking, available, taken, invalid
    }

    var body: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                Text("Set up your profile")
                    .font(.system(size: 28, weight: .semibold, design: .rounded))
                    .foregroundColor(AppColor.textMain)

                Text("Pick a username and an avatar so your crew can find you.")
                    .font(.subheadline)
                    .foregroundColor(AppColor.textMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            avatarPicker

            VStack(alignment: .leading, spacing: 6) {
                AuthTextField(
                    placeholder: "Username",
                    text: $username,
                    keyboardType: .asciiCapable,
                    textContentType: .username
                )
                .onChange(of: username) { _, newValue in
                    scheduleUsernameCheck(newValue)
                }

                statusLabel
            }

            Button(action: save) {
                if isSaving {
                    ProgressView().tint(AppColor.textMain)
                } else {
                    Text("Continue")
                        .fontWeight(.semibold)
                }
            }
            .frame(height: 48)
            .background(AppColor.brakeOrange)
            .foregroundColor(AppColor.textMain)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .disabled(!canSave)
            .opacity(canSave ? 1 : 0.5)

            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 48)
        .background(AppColor.background.ignoresSafeArea())
        .onChange(of: selectedPhotoItem) { _, newItem in
            Task {
                selectedImageData = try? await newItem?.loadTransferable(type: Data.self)
            }
        }
        .alert(
            "Couldn't save profile",
            isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var avatarPicker: some View {
        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
            ZStack {
                Circle().fill(AppColor.surface)

                if let selectedImageData, let uiImage = UIImage(data: selectedImageData) {
                    Image(uiImage: uiImage).resizable().scaledToFill()
                } else if let avatarURLString = profile.avatarURL,
                          let url = URL(string: avatarURLString)?.supabaseThumbnail(width: 96, height: 96) {
                    LazyImage(url: url) { state in
                        if let image = state.image {
                            image.resizable().scaledToFill()
                        } else {
                            ProgressView().tint(AppColor.textFaint)
                        }
                    }
                    .processors([ImageProcessors.Resize(size: CGSize(width: 96, height: 96))])
                    .animation(.easeInOut(duration: 0.25))
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "camera")
                            .font(.system(size: 20))
                            .foregroundColor(AppColor.textFaint)
                        Text("Add photo")
                            .font(.caption2)
                            .foregroundColor(AppColor.textFaint)
                    }
                }
            }
            .frame(width: 96, height: 96)
            .clipShape(Circle())
            .overlay(Circle().stroke(AppColor.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var statusLabel: some View {
        switch usernameStatus {
        case .idle:
            EmptyView()
        case .checking:
            Text("Checking availability…")
                .font(.caption)
                .foregroundColor(AppColor.textFaint)
        case .available:
            Text("Available")
                .font(.caption)
                .foregroundColor(AppColor.successGreen)
        case .taken:
            Text("Already taken")
                .font(.caption)
                .foregroundColor(AppColor.brakeOrange)
        case .invalid:
            Text("3–20 characters: lowercase letters, numbers, underscore")
                .font(.caption)
                .foregroundColor(AppColor.textFaint)
        }
    }

    private var canSave: Bool {
        usernameStatus == .available && !isSaving
    }

    private func scheduleUsernameCheck(_ rawValue: String) {
        usernameCheckTask?.cancel()

        let normalized = normalize(rawValue)
        guard isValidFormat(normalized) else {
            usernameStatus = normalized.isEmpty ? .idle : .invalid
            return
        }

        usernameStatus = .checking
        usernameCheckTask = Task {
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled else { return }
            do {
                let available = try await userService.isUsernameAvailable(normalized)
                guard !Task.isCancelled else { return }
                usernameStatus = available ? .available : .taken
            } catch {
                guard !Task.isCancelled else { return }
                usernameStatus = .idle
            }
        }
    }

    private func normalize(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func isValidFormat(_ value: String) -> Bool {
        let pattern = "^[a-z0-9_]{3,20}$"
        return value.range(of: pattern, options: .regularExpression) != nil
    }

    private func save() {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                if let selectedImageData {
                    _ = try await userService.uploadAvatar(selectedImageData)
                }
                let updated = try await userService.updateUsername(normalize(username))
                onComplete(updated)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
