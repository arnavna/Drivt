import SwiftUI
import PhotosUI
import NukeUI
import Nuke

/// First-run screen for a signed-in user whose `profiles.username` is still
/// null. Two-step flow: profile picture (with circular crop), then display
/// name + handle. Hands the updated `Profile` back so RootView can route
/// into the main tabs.
struct OnboardingView: View {
    let profile: Profile
    let onComplete: (Profile) -> Void

    private let userService = UserService()

    private enum Step {
        case photo, details
    }

    @State private var step: Step = .photo

    // MARK: Step 1 — photo

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isLoadingPhoto = false
    @State private var rawImageForCropping: UIImage?
    @State private var croppedAvatarImage: UIImage?
    @State private var showCropper = false

    // MARK: Step 2 — details

    @State private var displayName = ""
    @State private var username = ""
    @State private var usernameStatus: UsernameStatus = .idle
    @State private var usernameCheckTask: Task<Void, Never>?

    @FocusState private var displayNameFocused: Bool
    @FocusState private var handleFocused: Bool

    @State private var isSaving = false
    @State private var errorMessage: String?

    private enum UsernameStatus: Equatable {
        case idle, checking, available, taken, invalid
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            switch step {
            case .photo:
                photoStep
                    .transition(.asymmetric(
                        insertion: .move(edge: .leading).combined(with: .opacity),
                        removal: .move(edge: .leading).combined(with: .opacity)
                    ))
            case .details:
                detailsStep
                    .transition(.asymmetric(
                        insertion: .move(edge: .trailing).combined(with: .opacity),
                        removal: .move(edge: .trailing).combined(with: .opacity)
                    ))
            }
        }
        .task {
            guard displayName.isEmpty else { return }
            if let oauthName = await userService.oauthDisplayName() {
                displayName = oauthName
            }
        }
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

    // MARK: - Step 1: Profile Picture

    private var photoStep: some View {
        VStack(spacing: 32) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Set your profile picture.")
                    .font(.system(size: 32, weight: .black, design: .rounded))
                    .foregroundColor(.white)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Choose a photo from your camera roll.")
                    .font(.title3.weight(.medium))
                    .foregroundColor(.white.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Spacer()

            photoCircle

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.3)) {
                    step = .details
                }
            } label: {
                Text("Continue")
                    .font(.body.weight(.bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(AppColor.brakeOrange)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .disabled(croppedAvatarImage == nil)
            .opacity(croppedAvatarImage == nil ? 0.5 : 1)
        }
        .padding(.horizontal, 24)
        .padding(.top, 48)
        .padding(.bottom, 24)
    }

    private var photoCircle: some View {
        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(0.06))

                if isLoadingPhoto {
                    ProgressView()
                        .tint(.white)
                } else if let croppedAvatarImage {
                    Image(uiImage: croppedAvatarImage)
                        .resizable()
                        .scaledToFill()
                } else if let avatarURLString = profile.avatarURL,
                          let url = URL(string: avatarURLString)?.supabaseThumbnail(width: 180, height: 180) {
                    LazyImage(url: url) { state in
                        if let image = state.image {
                            image.resizable().scaledToFill()
                        } else {
                            ProgressView().tint(.white.opacity(0.5))
                        }
                    }
                    .processors([ImageProcessors.Resize(size: CGSize(width: 180, height: 180))])
                    .animation(.easeInOut(duration: 0.25))
                } else {
                    VStack(spacing: 10) {
                        Image(systemName: "camera.fill")
                            .font(.system(size: 28))
                            .foregroundColor(.white.opacity(0.35))
                        Text("Add photo")
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(.white.opacity(0.35))
                    }
                }
            }
            .frame(width: 180, height: 180)
            .clipShape(Circle())
            .overlay(
                Circle().stroke(Color.white.opacity(0.15), lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .disabled(isLoadingPhoto)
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
            showCropper = true
        }
    }

    // MARK: - Step 2: Details

    private var detailsStep: some View {
        VStack(spacing: 32) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Let's set up your profile.")
                    .font(.system(size: 32, weight: .black, design: .rounded))
                    .foregroundColor(.white)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Enter your display name and a unique handle.")
                    .font(.title3.weight(.medium))
                    .foregroundColor(.white.opacity(0.6))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(spacing: 24) {
                displayNameField
                handleField
            }

            saveButton

            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 48)
        .padding(.bottom, 24)
    }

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
        case .idle, .invalid:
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
        case .idle:
            EmptyView()
        case .checking:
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

    private var saveButton: some View {
        Button(action: save) {
            SwiftUI.Group {
                if isSaving {
                    ProgressView().tint(.white)
                } else {
                    Text("Continue")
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
        !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && usernameStatus == .available
            && !isSaving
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
                if let croppedAvatarImage, let data = croppedAvatarImage.jpegData(compressionQuality: 0.9) {
                    _ = try await userService.uploadAvatar(data)
                }
                let updated = try await userService.updateProfile(
                    displayName: displayName.trimmingCharacters(in: .whitespacesAndNewlines),
                    username: normalize(username)
                )
                onComplete(updated)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// A minimal, self-contained circular "move and scale" cropper — no
/// TOCropViewController/Mantis dependency is in `Package.resolved`, so this
/// bridges the same UX with plain SwiftUI gestures. Renders the exact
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

    private let cropDiameter: CGFloat = 300

    var body: some View {
        VStack(spacing: 0) {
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
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 12)

            Spacer()

            cropSurface
                .clipShape(Circle())
                .overlay(Circle().stroke(Color.white.opacity(0.6), lineWidth: 1))
                .contentShape(Rectangle())
                .simultaneousGesture(dragGesture)
                .simultaneousGesture(magnificationGesture)

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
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
                offset = CGSize(
                    width: lastOffset.width + value.translation.width,
                    height: lastOffset.height + value.translation.height
                )
            }
            .onEnded { _ in lastOffset = offset }
    }

    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { value in
                scale = max(1, lastScale * value)
            }
            .onEnded { _ in lastScale = scale }
    }

    private func confirm() {
        isRendering = true
        // 2x is comfortably above UserService.uploadAvatar's 200x200 upload
        // target — that call downscales/recompresses again before anything
        // reaches Storage, so rendering any higher here would just burn
        // local CPU/memory without improving the final upload.
        let renderer = ImageRenderer(content: cropSurface.frame(width: cropDiameter, height: cropDiameter))
        renderer.scale = 2
        if let cropped = renderer.uiImage {
            onConfirm(cropped)
        } else {
            onCancel()
        }
    }
}
