import SwiftUI
import PhotosUI
import NukeUI
import Nuke

/// Real edit-profile flow, reached from Settings (pushed) and from Garage's
/// "Edit Profile" button (sheet). Display name, username (same live-
/// availability check as `OnboardingView`), and profile photo — restyled to
/// match `OnboardingView`'s premium dark theme, but saves through the same
/// `UserService` methods and never touches signup/profile-creation itself,
/// only edits an existing row.
///
/// No custom back/close chrome here — pushed (Settings) gets the native
/// NavigationStack back button for free, sheeted (Garage) has no back stack
/// so none appears, and relies on the standard swipe-down-to-dismiss.
struct EditProfileView: View {
    let profile: Profile
    var onSave: (Profile) -> Void

    private let userService = UserService()

    @State private var displayName: String
    @State private var username: String
    @State private var usernameStatus: UsernameStatus = .unchanged
    @State private var usernameCheckTask: Task<Void, Never>?

    @FocusState private var displayNameFocused: Bool
    @FocusState private var handleFocused: Bool

    // MARK: Photo — ported from OnboardingView's photo step + cropper.

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isLoadingPhoto = false
    @State private var rawImageForCropping: UIImage?
    @State private var croppedAvatarImage: UIImage?
    @State private var showCropper = false
    @State private var cropperID = UUID()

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
            Color.black.ignoresSafeArea()
                .onTapGesture {
                    displayNameFocused = false
                    handleFocused = false
                }

            VStack(spacing: 32) {
                Text("Edit Profile")
                    .font(.system(size: 32, weight: .black, design: .rounded))
                    .foregroundColor(.white)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)

                photoCircle

                VStack(spacing: 24) {
                    displayNameField
                    handleField
                }

                if didSave {
                    Label("Saved", systemImage: "checkmark.circle.fill")
                        .font(.subheadline)
                        .foregroundColor(AppColor.successGreen)
                }

                Spacer()

                saveButton
            }
            .padding(.horizontal, 24)
            .padding(.top, 48)
            .padding(.bottom, 24)
        }
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .onChange(of: selectedPhotoItem) { _, newItem in
            loadPickedPhoto(newItem)
        }
        .fullScreenCover(isPresented: $showCropper) {
            if let rawImageForCropping {
                CircularCropperView(
                    image: rawImageForCropping,
                    onCancel: {
                        showCropper = false
                        self.rawImageForCropping = nil
                        selectedPhotoItem = nil
                    },
                    onConfirm: { cropped in
                        croppedAvatarImage = cropped
                        showCropper = false
                        self.rawImageForCropping = nil
                    }
                )
                .id(cropperID)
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

    // MARK: - Photo picker (ported from OnboardingView.photoCircle)

    private var photoCircle: some View {
        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.06))

                if isLoadingPhoto {
                    ProgressView()
                        .scaleEffect(1.4)
                        .tint(.white)
                } else if let croppedAvatarImage {
                    Image(uiImage: croppedAvatarImage)
                        .resizable()
                        .scaledToFill()
                } else if let avatarURLString = profile.avatarURL,
                          let url = URL(string: avatarURLString)?.supabaseThumbnail(width: 240, height: 240) {
                    LazyImage(url: url) { state in
                        if let image = state.image {
                            image.resizable().scaledToFill()
                        } else {
                            ProgressView().scaleEffect(1.4).tint(.white.opacity(0.5))
                        }
                    }
                    .processors([ImageProcessors.Resize(size: CGSize(width: 240, height: 240))])
                    .animation(.easeInOut(duration: 0.25))
                } else {
                    VStack(spacing: 14) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 36))
                            .foregroundColor(.white.opacity(0.35))
                        Text("Add photo")
                            .font(.body.weight(.medium))
                            .foregroundColor(.white.opacity(0.35))
                    }
                }
            }
            .frame(width: 240, height: 240)
            .clipShape(Circle())
            .overlay(
                Circle().stroke(Color.white.opacity(0.15), lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .disabled(isLoadingPhoto)
        .frame(maxWidth: .infinity)
    }

    private func loadPickedPhoto(_ item: PhotosPickerItem?) {
        guard let item else { return }
        isLoadingPhoto = true
        Task {
            defer { isLoadingPhoto = false }
            guard
                let data = try? await item.loadTransferable(type: Data.self),
                let uiImage = UIImage(data: data)
            else { return }
            rawImageForCropping = uiImage
            cropperID = UUID()
            showCropper = true
        }
    }

    // MARK: - Fields (ported from OnboardingView.displayNameField / handleField)

    private var displayNameField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("DISPLAY NAME")
                .font(.caption.weight(.bold))
                .foregroundColor(.white.opacity(0.4))
                .tracking(0.5)

            VStack(spacing: 8) {
                TextField(
                    "",
                    text: $displayName,
                    prompt: Text("Your name").foregroundColor(.white.opacity(0.35))
                )
                .textContentType(.name)
                .autocorrectionDisabled()
                .focused($displayNameFocused)
                .foregroundColor(.white)
                .padding(.vertical, 10)

                Rectangle()
                    .fill(displayNameFocused ? AppColor.brakeOrange : Color.white.opacity(0.25))
                    .frame(height: 1.5)
                    .shadow(
                        color: displayNameFocused ? AppColor.brakeOrange.opacity(0.6) : .clear,
                        radius: 6
                    )
            }
            .animation(.easeInOut(duration: 0.2), value: displayNameFocused)
        }
    }

    private var handleField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("HANDLE")
                .font(.caption.weight(.bold))
                .foregroundColor(.white.opacity(0.4))
                .tracking(0.5)

            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    Text("@")
                        .font(.body.weight(.semibold))
                        .foregroundColor(.white.opacity(0.35))

                    TextField(
                        "",
                        text: $username,
                        prompt: Text("handle").foregroundColor(.white.opacity(0.35))
                    )
                    .keyboardType(.asciiCapable)
                    .textContentType(.username)
                    .autocapitalization(.none)
                    .autocorrectionDisabled()
                    .focused($handleFocused)
                    .foregroundColor(.white)
                    .onChange(of: username) { _, newValue in
                        scheduleUsernameCheck(newValue)
                    }

                    handleStatusIcon
                }
                .padding(.vertical, 10)

                Rectangle()
                    .fill(handleBorderColor)
                    .frame(height: 1.5)
                    .shadow(color: handleBorderColor.opacity(0.6), radius: handleFocused ? 6 : 0)
            }
            .animation(.easeInOut(duration: 0.2), value: handleFocused)
            .animation(.easeInOut(duration: 0.2), value: usernameStatus)

            handleHelperText
        }
    }

    @ViewBuilder
    private var handleStatusIcon: some View {
        switch usernameStatus {
        case .unchanged, .invalid:
            EmptyView()
        case .checking:
            ProgressView()
                .scaleEffect(0.75)
        case .available:
            Image(systemName: "checkmark.circle.fill")
                .foregroundColor(AppColor.successGreen)
        case .taken:
            Image(systemName: "xmark.circle.fill")
                .foregroundColor(.red)
        }
    }

    @ViewBuilder
    private var handleHelperText: some View {
        switch usernameStatus {
        case .unchanged, .checking:
            EmptyView()
        case .available:
            Text("This handle is available.")
                .font(.caption.weight(.medium))
                .foregroundColor(AppColor.successGreen)
        case .taken:
            Text("This handle is already taken.")
                .font(.caption.weight(.medium))
                .foregroundColor(.red)
        case .invalid:
            Text("3–20 characters: lowercase letters, numbers, underscore")
                .font(.caption)
                .foregroundColor(.white.opacity(0.4))
        }
    }

    private var handleBorderColor: Color {
        switch usernameStatus {
        case .available: return AppColor.successGreen
        case .taken: return .red
        default: return handleFocused ? AppColor.brakeOrange : Color.white.opacity(0.25)
        }
    }

    // MARK: - Save (ported button style from OnboardingView.saveButton)

    private var saveButton: some View {
        Button(action: save) {
            SwiftUI.Group {
                if isSaving {
                    ProgressView().tint(.white)
                } else {
                    Text("Save Profile")
                        .font(.body.weight(.bold))
                }
            }
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(AppColor.brakeOrange)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
        .disabled(!canSave)
        .opacity(canSave ? 1 : 0.5)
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
                if let croppedAvatarImage, let data = croppedAvatarImage.jpegData(compressionQuality: 0.9) {
                    _ = try await userService.uploadAvatar(data)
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

/// A minimal, self-contained circular "move and scale" cropper — ported
/// verbatim from `OnboardingView`'s `CircularCropperView` (that one is
/// file-private there, so it can't be shared directly). Renders the exact
/// on-screen composition (image + user pan/zoom) via `ImageRenderer` rather
/// than computing a crop rect, so preview and output can never drift apart.
private struct CircularCropperView: View {
    let image: UIImage
    let onCancel: () -> Void
    let onConfirm: (UIImage) -> Void

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var isRendering = false

    private let cropDiameter: CGFloat = 280

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                VStack(spacing: 20) {
                    topBar
                    instructions
                }
                .padding(.top, windowTopInset + 12)
                .padding(.horizontal, 20)

                Spacer(minLength: 0)

                cropSurface
                    .clipShape(Circle())
                    .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 1))
                    .contentShape(Rectangle())
                    .simultaneousGesture(dragGesture)
                    .simultaneousGesture(magnificationGesture)

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
    }

    private var windowTopInset: CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap(\.windows)
        let window = windows.first(where: \.isKeyWindow) ?? windows.first
        return window?.safeAreaInsets.top ?? 0
    }

    private var topBar: some View {
        HStack {
            Button("Cancel", action: onCancel)
                .foregroundColor(.white.opacity(0.8))

            Spacer()

            Text("Move and Scale")
                .font(.headline)
                .foregroundColor(.white)

            Spacer()

            Button {
                confirm()
            } label: {
                if isRendering {
                    ProgressView().tint(.white)
                } else {
                    Text("Choose").fontWeight(.semibold)
                }
            }
            .foregroundColor(AppColor.brakeOrange)
            .disabled(isRendering)
        }
    }

    private var instructions: some View {
        VStack(spacing: 6) {
            Text("Crop your photo")
                .font(.system(size: 21, weight: .bold))
                .foregroundColor(.white)

            Text("Drag to pan, pinch to zoom to find the perfect crop.")
                .font(.system(size: 14))
                .foregroundColor(.white.opacity(0.5))
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private var cropSurface: some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFill()
            .frame(width: cropDiameter, height: cropDiameter)
            .scaleEffect(scale)
            .offset(offset)
            .clipped()
    }

    private var dragGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                let proposed = CGSize(
                    width: lastOffset.width + value.translation.width,
                    height: lastOffset.height + value.translation.height
                )
                offset = clampedOffset(proposed, scale: scale)
            }
            .onEnded { _ in lastOffset = offset }
    }

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                let newScale = max(1, lastScale * value)
                scale = newScale
                offset = clampedOffset(offset, scale: newScale)
            }
            .onEnded { _ in
                lastScale = scale
                lastOffset = offset
            }
    }

    private func clampedOffset(_ proposed: CGSize, scale: CGFloat) -> CGSize {
        let imageAspect = image.size.width / max(image.size.height, 1)
        let renderedWidth = imageAspect >= 1 ? cropDiameter * imageAspect : cropDiameter
        let renderedHeight = imageAspect >= 1 ? cropDiameter : cropDiameter / imageAspect

        let maxX = max(0, (renderedWidth * scale - cropDiameter) / 2)
        let maxY = max(0, (renderedHeight * scale - cropDiameter) / 2)

        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }

    private func confirm() {
        isRendering = true
        let renderer = ImageRenderer(content: cropSurface.frame(width: cropDiameter, height: cropDiameter))
        renderer.scale = 2
        if let cropped = renderer.uiImage {
            onConfirm(cropped)
        } else {
            onCancel()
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
