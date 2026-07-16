import SwiftUI
import NukeUI
import Nuke

/// Real edit-profile flow, reached from Settings: display name, username
/// (same live-availability check as `OnboardingView`), and profile photo.
/// Saves through the same `UserService` methods onboarding already uses —
/// this never touches signup/profile-creation itself, only edits an
/// existing row.
struct EditProfileView: View {
    let profile: Profile
    var onSave: (Profile) -> Void

    private let userService = UserService()

    @State private var displayName: String
    @State private var username: String
    @State private var usernameStatus: UsernameStatus = .unchanged
    @State private var usernameCheckTask: Task<Void, Never>?

    @State private var showImagePicker = false
    @State private var selectedImageData: Data?

    @State private var isSaving = false
    @State private var didSave = false
    @State private var errorMessage: String?

    private enum UsernameStatus: Equatable {
        case unchanged, checking, available, taken, invalid
    }

    init(profile: Profile, onSave: @escaping (Profile) -> Void) {
        self.profile = profile
        self.onSave = onSave
        _displayName = State(initialValue: profile.displayName ?? "")
        _username = State(initialValue: profile.username ?? "")
    }

    var body: some View {
        ZStack {
            AppColor.background.ignoresSafeArea()

            VStack(spacing: 24) {
                avatarPicker

                VStack(alignment: .leading, spacing: 14) {
                    AuthTextField(placeholder: "Display name", text: $displayName)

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
                }

                if didSave {
                    Label("Saved", systemImage: "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundColor(AppColor.successGreen)
                }

                Spacer()

                SwiftUI.Button(role: nil, action: save, label: {
                    SwiftUI.Group {
                        if isSaving {
                            ProgressView().tint(AppColor.textMain)
                        } else {
                            Text("Save").fontWeight(.semibold)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .background(AppColor.brakeOrange)
                    .foregroundColor(AppColor.textMain)
                    .contentShape(Rectangle())
                })
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.5)
            }
            .padding(24)
        }
        .navigationTitle("Edit Profile")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showImagePicker) {
            ImagePickerWithCrop(imageData: $selectedImageData)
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
        Button { showImagePicker = true } label: {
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
        case .unchanged:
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
        guard !isSaving else { return false }
        switch usernameStatus {
        case .unchanged, .available: return true
        case .checking, .taken, .invalid: return false
        }
    }

    private func scheduleUsernameCheck(_ rawValue: String) {
        usernameCheckTask?.cancel()

        let normalized = normalize(rawValue)
        guard normalized != (profile.username ?? "") else {
            usernameStatus = .unchanged
            return
        }
        guard isValidFormat(normalized) else {
            usernameStatus = .invalid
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
                usernameStatus = .unchanged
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
        didSave = false
        Task {
            defer { isSaving = false }
            do {
                if let selectedImageData {
                    _ = try await userService.uploadAvatar(selectedImageData)
                }

                let normalizedUsername = normalize(username)
                if normalizedUsername != (profile.username ?? "") {
                    try await userService.updateUsername(normalizedUsername)
                }

                // Empty means "leave unchanged" here, matching
                // updateProfile's nil-means-unchanged semantics — there's
                // no way to explicitly clear display_name back to null
                // from this screen, a reasonable v1 limitation.
                let trimmedDisplayName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedDisplayName.isEmpty, trimmedDisplayName != (profile.displayName ?? "") {
                    try await userService.updateProfile(displayName: trimmedDisplayName)
                }

                let updated = try await userService.fetchProfile()
                didSave = true
                onSave(updated)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

private struct ImagePickerWithCrop: UIViewControllerRepresentable {
    @Binding var imageData: Data?

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.allowsEditing = true
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: ImagePickerWithCrop
        init(_ parent: ImagePickerWithCrop) { self.parent = parent }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            let picked = info[.editedImage] as? UIImage
                      ?? info[.originalImage] as? UIImage
            parent.imageData = picked?.jpegData(compressionQuality: 0.9)
            picker.dismiss(animated: true)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true)
        }
    }
}

#Preview {
    NavigationStack {
        EditProfileView(
            profile: Profile(
                id: UUID(),
                username: "sujan",
                displayName: "Sujan K.",
                avatarURL: nil,
                dailyDriverCarID: nil,
                createdAt: .now
            ),
            onSave: { _ in }
        )
    }
    .preferredColorScheme(.dark)
}
