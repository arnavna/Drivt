import SwiftUI
import PhotosUI
import NukeUI
import Nuke
import Auth

/// First-run screen for a signed-in user whose `profiles.username` is still
/// null. Two-step flow: profile picture (with circular crop), then display
/// name + handle. Hands the updated `Profile` back so RootView can route
/// into the main tabs.
struct OnboardingView: View {
    let profile: Profile
    let onComplete: (Profile) -> Void

    @EnvironmentObject private var auth: AuthService

    private let userService = UserService()

    private enum Step {
        case photo, details
    }

    @State private var step: Step = .photo
    /// Confirmation before backing out of Step 1 — doing so signs the user
    /// out (RootView then routes to WelcomeView), so an accidental tap/swipe
    /// shouldn't drop their session silently.
    @State private var showSignOutConfirmation = false

    // MARK: Step 1 — photo

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isLoadingPhoto = false
    @State private var rawImageForCropping: UIImage?
    @State private var croppedAvatarImage: UIImage?
    @State private var showCropper = false
    /// Regenerated once per photo pick (in `loadPickedPhoto`) so the
    /// `.id(...)` below tears down and rebuilds `CircularCropperView` from
    /// scratch each time. Without this, SwiftUI reuses the cached modal
    /// instance on the 2nd+ crop, and its safe-area layout evaluates against
    /// a stale (0-inset) pass — pushing the top bar back under the notch.
    @State private var cropperID = UUID()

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
        ZStack(alignment: .topLeading) {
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

            // Fixed above the sliding steps so the chevron stays put through
            // the Step 1 ↔ Step 2 transition; `handleBack()` routes by step.
            backButton
                .padding(.top, 8)
                .padding(.leading, 18)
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
        .alert(
            "Are you sure you want to go back?",
            isPresented: $showSignOutConfirmation
        ) {
            Button("Sign Out", role: .destructive) {
                Task { try? await auth.signOut() }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Leaving now will sign you out of your account.")
        }
        // Left-edge swipe mimics the interactive pop gesture that
        // CreatePasswordView gets for free inside the auth NavigationStack —
        // OnboardingView is presented outside that stack, so we drive the
        // same "back" intent manually.
        .gesture(edgeSwipeBackGesture)
    }

    /// A drag that starts near the left edge and travels rightward past a
    /// threshold triggers `handleBack()` — same destination as the chevron
    /// on whichever step is showing.
    private var edgeSwipeBackGesture: some Gesture {
        DragGesture(minimumDistance: 20)
            .onEnded { value in
                let startedAtEdge = value.startLocation.x < 40
                let draggedRight = value.translation.width > 80
                    && abs(value.translation.height) < 60
                if startedAtEdge && draggedRight {
                    handleBack()
                }
            }
    }

    /// Step 2 → Step 1 (animated); Step 1 → sign-out confirmation.
    private func handleBack() {
        switch step {
        case .details:
            withAnimation(.easeInOut(duration: 0.3)) {
                step = .photo
            }
        case .photo:
            showSignOutConfirmation = true
        }
    }

    /// The chevron back button, styled to match CreatePasswordView's
    /// navigation-bar leading item. OnboardingView has no nav bar (it's
    /// outside the auth NavigationStack), so it's placed as a top-leading
    /// overlay instead of a `ToolbarItem`.
    private var backButton: some View {
        Button(action: handleBack) {
            Image(systemName: "chevron.left")
                .font(.body.weight(.semibold))
                .foregroundColor(.white)
                .padding(.leading, 6)
                // Widen the tappable area beyond the glyph so the chevron is
                // as forgiving to hit as a real nav-bar back button.
                .contentShape(Rectangle())
                .padding(.vertical, 8)
                .padding(.trailing, 12)
        }
    }

    // MARK: - Step 1: Profile Picture

    private var photoStep: some View {
        VStack(spacing: 40) {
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

            photoCircle

            Spacer()

            VStack(spacing: 12) {
                skipButton {
                    withAnimation(.easeInOut(duration: 0.3)) {
                        step = .details
                    }
                }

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

            VStack(spacing: 12) {
                skipButton(action: smartSkip)
                saveButton
            }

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

    // MARK: - Skip

    /// Muted secondary action, stacked above each step's primary button.
    /// Background matches the photo placeholder; text matches the subheaders.
    private func skipButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("Skip")
                .font(.body.weight(.semibold))
                .foregroundColor(.gray)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(Color(white: 0.12))
                .clipShape(RoundedRectangle(cornerRadius: 12))
        }
        .disabled(isSaving)
        .opacity(isSaving ? 0.5 : 1)
    }

    /// Step 2 "smart skip": auto-fill a display name and a unique handle,
    /// upload any photo already cropped in Step 1, save, and complete the
    /// flow in the background — the user lands straight on the feed.
    private func smartSkip() {
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                let name = await resolvedDisplayName()
                let handle = try await generatedUniqueHandle()
                if let croppedAvatarImage, let data = croppedAvatarImage.jpegData(compressionQuality: 0.9) {
                    _ = try await userService.uploadAvatar(data)
                }
                let updated = try await userService.updateProfile(displayName: name, username: handle)
                onComplete(updated)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// The name to save when skipping: whatever they've typed, else the
    /// OAuth-provided name (Google/Apple), else a name parsed from the email
    /// prefix, else a clean automotive-themed fallback.
    private func resolvedDisplayName() async -> String {
        let typed = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        if !typed.isEmpty { return typed }
        if let oauth = await userService.oauthDisplayName() { return oauth }
        return displayNameFromEmail(auth.session?.user.email)
    }

    /// Turns an email's local part into a presentable display name:
    /// strip trailing digits (`sujan123` → `sujan`), split on `.`/`_`/`-`,
    /// capitalize each word, and join with spaces (`sujan.poudel` →
    /// `Sujan Poudel`). Falls back to "Rider" if nothing usable remains.
    private func displayNameFromEmail(_ email: String?) -> String {
        let localPart = (email ?? "").split(separator: "@").first.map(String.init) ?? ""
        // Drop trailing numbers only (keep digits that sit mid-string).
        let trimmed = localPart.replacingOccurrences(
            of: "[0-9]+$", with: "", options: .regularExpression
        )
        let words = trimmed
            .split(whereSeparator: { $0 == "." || $0 == "_" || $0 == "-" })
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
        let name = words.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? "Rider" : name
    }

    /// Derives a handle from the email's local part (e.g.
    /// `sujanpoudeloct@gmail.com` → `sujanpoudeloct`), sanitized to the
    /// `[a-z0-9_]{3,20}` rule the manual field enforces. If it's taken,
    /// appends `_` + a random 3-digit number until a free one is found
    /// (e.g. `sujanpoudel_102`). Falls open to a timestamp-suffixed handle so
    /// skip can never dead-end on collisions.
    private func generatedUniqueHandle() async throws -> String {
        let allowed = Set("abcdefghijklmnopqrstuvwxyz0123456789_")
        let localPart = (auth.session?.user.email ?? "")
            .split(separator: "@").first.map(String.init) ?? ""
        var base = String(localPart.lowercased().filter { allowed.contains($0) })
        if base.count < 3 { base = "user" }
        base = String(base.prefix(20))

        if try await userService.isUsernameAvailable(base) { return base }

        // Reserve room for a "_NNN" suffix inside the 20-char cap.
        let root = String(base.prefix(16))
        for _ in 0..<10 {
            let candidate = "\(root)_\(Int.random(in: 100...999))"
            if try await userService.isUsernameAvailable(candidate) { return candidate }
        }
        return "\(String(base.prefix(12)))_\(Int(Date().timeIntervalSince1970) % 100000)"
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

    private let cropDiameter: CGFloat = 280

    var body: some View {
        // Safe-area handling is done manually off the *window's* inset, NOT
        // SwiftUI's. `fullScreenCover` reuses its hosting/presentation layer
        // on re-present, and on the 2nd+ show the content's first layout pass
        // runs before the modal's safe-area insets propagate — so SwiftUI
        // reports a top inset of 0 and the bar snaps under the notch (first
        // present happens to be correct, every one after is not). `.id()`,
        // `GeometryReader`, and native `.padding` all read that same confused
        // SwiftUI inset. The UIWindow's `safeAreaInsets.top` is a physical
        // device property that's always correct, so we read that and ignore
        // the SwiftUI safe area entirely — deterministic on every present.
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

    /// The physical top safe-area inset read straight off the key window —
    /// see `body` for why SwiftUI's own inset can't be trusted inside a
    /// re-presented `fullScreenCover`. Falls back to any window's inset, then
    /// 0, so it degrades gracefully rather than crashing on odd scene states.
    private var windowTopInset: CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let windows = scenes.flatMap(\.windows)
        let window = windows.first(where: \.isKeyWindow) ?? windows.first
        return window?.safeAreaInsets.top ?? 0
    }

    /// Custom top bar (no NavigationStack toolbar). Its containing `VStack`
    /// respects the safe area (only the ZStack's background ignores it), so
    /// iOS keeps "Cancel"/"Choose" clear of the status bar/Dynamic Island.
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
                // Zooming out shrinks the image, so any existing offset may
                // no longer leave the crop circle fully covered — re-clamp
                // it against the new scale on every change, not just on drag.
                offset = clampedOffset(offset, scale: newScale)
            }
            .onEnded { _ in
                lastScale = scale
                lastOffset = offset
            }
    }

    /// Keeps the crop circle fully covered by the image at all times: the
    /// image (after `.scaledToFill()`) already exactly covers the crop
    /// square at `scale == 1` with zero slack in its shorter axis, so the
    /// only way a gap can appear is if the offset drags the image further
    /// than the extra width/height its longer axis has beyond the crop
    /// square. This computes that overflow per axis and clamps to it.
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
