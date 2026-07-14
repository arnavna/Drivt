import AVFoundation
import UIKit
import Combine

/// Owns the AVCaptureSession lifecycle for the custom in-app camera.
/// Session configuration/start/stop happens on a dedicated serial queue per
/// Apple's guidance — those calls can block and must never run on the main thread.
final class CameraSessionManager: NSObject, ObservableObject {
    enum PermissionState {
        case unknown, authorized, denied
    }

    @Published private(set) var permissionState: PermissionState = .unknown
    @Published private(set) var isFlashOn = false
    @Published private(set) var isFrontCamera = false
    /// Mirrors whether the session is actually expected to be delivering
    /// frames right now — not just `session.isRunning` (which can go
    /// stale after a runtime error the session itself doesn't clearly
    /// surface). This is what the UI should trust to show a "camera
    /// unavailable" fallback instead of a silent black/frozen preview.
    @Published private(set) var isSessionRunning = false
    /// Current `videoZoomFactor` on the active device — 1.0 is that
    /// device's own natural field of view (already the widest available
    /// lens when a multi-lens virtual device is in use, not "no zoom" in
    /// some absolute sense).
    @Published private(set) var zoomFactor: CGFloat = 1.0
    @Published private(set) var minZoomFactor: CGFloat = 1.0
    @Published private(set) var maxZoomFactor: CGFloat = 1.0

    let session = AVCaptureSession()

    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "camera.session.queue")
    private var currentInput: AVCaptureDeviceInput?
    private var captureCompletion: ((UIImage?) -> Void)?
    private var didConfigure = false
    private var didRegisterNotifications = false
    /// Whether the *view* currently wants the camera running — set by
    /// `requestAccessAndStart`/`stopSession`. Distinct from
    /// `isSessionRunning`: an interruption-ended notification should only
    /// auto-resume the session if the view is still asking for it (e.g.
    /// not if the user already navigated away to crop/confirm since the
    /// interruption began).
    private var wantsSessionRunning = false

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    func requestAccessAndStart() {
        registerForSessionNotificationsIfNeeded()
        wantsSessionRunning = true
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            permissionState = .authorized
            startSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.permissionState = granted ? .authorized : .denied
                    if granted { self.startSession() }
                }
            }
        default:
            permissionState = .denied
        }
    }

    func stopSession() {
        wantsSessionRunning = false
        sessionQueue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
        isSessionRunning = false
    }

    /// Explicit manual retry — wired to a "Camera unavailable, tap to
    /// retry" fallback in the UI for whatever this session's own
    /// notification-driven recovery didn't manage to self-heal.
    func retry() {
        startSession()
    }

    private func startSession() {
        wantsSessionRunning = true
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.didConfigure {
                self.configureSession()
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
            let running = self.session.isRunning
            DispatchQueue.main.async { [weak self] in
                self?.isSessionRunning = running
            }
        }
    }

    private func configureSession() {
        session.beginConfiguration()
        session.sessionPreset = .photo

        if let device = Self.preferredDevice(for: .back),
           let input = try? AVCaptureDeviceInput(device: device),
           session.canAddInput(input) {
            session.addInput(input)
            currentInput = input
            updateZoomRange(for: device)
        }

        if session.canAddOutput(photoOutput) {
            photoOutput.maxPhotoQualityPrioritization = .balanced
            session.addOutput(photoOutput)
        }

        session.commitConfiguration()
        didConfigure = true
    }

    /// Caps how far zoom is allowed to push past a multi-lens device's own
    /// virtual-lens switchover range — the zoom factors beyond that are
    /// increasingly heavy digital crop on the longest physical lens, not
    /// the "switch to a better lens" zoom that makes multi-camera devices
    /// worth using in the first place.
    private static let maxUsefulZoomFactor: CGFloat = 8.0

    /// Prefers a virtual multi-lens device (ultra-wide + wide [+
    /// telephoto]) so zooming switches between physical lenses instead of
    /// purely digitally cropping a single sensor — meaningfully better
    /// quality at the zoom levels someone spotting a car across a parking
    /// lot or street actually uses. Falls back gracefully on older/cheaper
    /// devices that only have the one wide-angle lens.
    private static func preferredDevice(for position: AVCaptureDevice.Position) -> AVCaptureDevice? {
        guard position == .back else {
            // Front cameras don't come in multi-lens configurations on any
            // shipping iPhone — no zoom-quality upside to chase here.
            return AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
        }
        return AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(.builtInDualCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
    }

    /// Refreshes the published zoom range for whichever device is now
    /// active, and resets the live zoom factor back to that device's own
    /// 1.0 — a zoom level meaningful on the old device (e.g. mid-way into
    /// the back camera's telephoto range) has no correspondence on a
    /// freshly-switched-to front camera.
    private func updateZoomRange(for device: AVCaptureDevice) {
        let min = device.minAvailableVideoZoomFactor
        let max = Swift.min(device.maxAvailableVideoZoomFactor, Self.maxUsefulZoomFactor)
        DispatchQueue.main.async { [weak self] in
            self?.minZoomFactor = min
            self?.maxZoomFactor = max
            self?.zoomFactor = 1.0
        }
    }

    /// Negative EV bias applied once zoom crosses into the telephoto
    /// constituent lens's range. That lens has a narrower aperture than
    /// the wide/ultra-wide lenses, so continuous auto exposure has to
    /// raise gain further to hit the same target scene brightness —
    /// which pushes already-bright point sources (streetlights,
    /// headlights) further into clipping instead of just matching the
    /// wide lens's look. Pulling exposure down here trades a touch of
    /// overall brightness for keeping those highlights from blowing out
    /// solid white in the captured photo.
    private static let telephotoExposureBias: Float = -0.7

    /// Sets `videoZoomFactor` on the active device, clamped to its
    /// available range, and re-biases exposure depending on whether that
    /// zoom level now sits on the telephoto constituent lens (see
    /// `telephotoExposureBias`) — `virtualDeviceSwitchOverVideoZoomFactors`
    /// is empty on single-lens devices, so this is a no-op bias there.
    /// Safe to call rapidly (e.g. every frame of a pinch gesture) —
    /// `lockForConfiguration`/`unlockForConfiguration` around these
    /// property sets is cheap, and failures (device busy) are silently
    /// ignored rather than surfaced, matching how `flipCamera`/
    /// `toggleFlash` already treat device-level hiccups as best-effort.
    func setZoomFactor(_ factor: CGFloat) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentInput?.device else { return }
            // Reads the device's own bounds directly rather than the
            // published `maxZoomFactor`/`minZoomFactor` — those are only
            // ever written from the main queue, and reading them here on
            // `sessionQueue` without synchronization would be a real data
            // race. `AVCaptureDevice` properties are safe to read from any
            // thread.
            let cap = min(device.maxAvailableVideoZoomFactor, Self.maxUsefulZoomFactor)
            let clamped = min(max(factor, device.minAvailableVideoZoomFactor), cap)
            guard (try? device.lockForConfiguration()) != nil else { return }
            device.videoZoomFactor = clamped
            let onTelephoto = device.virtualDeviceSwitchOverVideoZoomFactors
                .last.map { CGFloat(truncating: $0) <= clamped } ?? false
            device.setExposureTargetBias(onTelephoto ? Self.telephotoExposureBias : 0)
            device.unlockForConfiguration()
            DispatchQueue.main.async { [weak self] in self?.zoomFactor = clamped }
        }
    }

    /// AVFoundation reports session-level problems (another app taking the
    /// camera, a media-services reset, thermal/resource issues) via these
    /// notifications rather than a Swift error thrown back at
    /// `startRunning()`/`stopRunning()`. Without observing them, a session
    /// that gets knocked out this way — very possible on a real device,
    /// much less so in a quick simulator test — just stays dead: nothing
    /// in this class would ever try again, and since `CameraSessionManager`
    /// is a long-lived `@StateObject`, no amount of retake/re-navigation
    /// recreates it — only relaunching the app does. This closes that gap.
    private func registerForSessionNotificationsIfNeeded() {
        guard !didRegisterNotifications else { return }
        didRegisterNotifications = true

        NotificationCenter.default.addObserver(
            self, selector: #selector(handleRuntimeError(_:)),
            name: .AVCaptureSessionRuntimeError, object: session
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(handleInterruption(_:)),
            name: .AVCaptureSessionWasInterrupted, object: session
        )
        NotificationCenter.default.addObserver(
            self, selector: #selector(handleInterruptionEnded(_:)),
            name: .AVCaptureSessionInterruptionEnded, object: session
        )
    }

    @objc private func handleRuntimeError(_ notification: Notification) {
        let error = notification.userInfo?[AVCaptureSessionErrorKey] as? AVError
        DispatchQueue.main.async { [weak self] in self?.isSessionRunning = false }

        // Per Apple's guidance, .mediaServicesWereReset invalidates the
        // whole capture graph — inputs/outputs need to be re-added, not
        // just started again. Anything else, a plain restart attempt is
        // enough. Only retry at all if the view still wants the camera up.
        sessionQueue.async { [weak self] in
            guard let self, self.wantsSessionRunning else { return }
            if error?.code == .mediaServicesWereReset {
                self.didConfigure = false
            }
            self.startSession()
        }
    }

    @objc private func handleInterruption(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in self?.isSessionRunning = false }
    }

    @objc private func handleInterruptionEnded(_ notification: Notification) {
        guard wantsSessionRunning else { return }
        startSession()
    }

    func flipCamera() {
        sessionQueue.async { [weak self] in
            guard let self, let currentInput = self.currentInput else { return }
            let newPosition: AVCaptureDevice.Position = currentInput.device.position == .back ? .front : .back
            guard let newDevice = Self.preferredDevice(for: newPosition),
                  let newInput = try? AVCaptureDeviceInput(device: newDevice) else { return }

            self.session.beginConfiguration()
            self.session.removeInput(currentInput)
            if self.session.canAddInput(newInput) {
                self.session.addInput(newInput)
                self.currentInput = newInput
                self.updateZoomRange(for: newDevice)
            } else {
                self.session.addInput(currentInput)
            }
            self.session.commitConfiguration()

            DispatchQueue.main.async { self.isFrontCamera = newPosition == .front }
        }
    }

    /// Tap-to-focus: `devicePoint` is already in the 0...1 device-point
    /// space `AVCaptureDevice` expects (see `CameraPreviewView`, which
    /// does that conversion via the actual preview layer rather than a
    /// hand-rolled one). Sets both focus and exposure to that point, same
    /// as the system Camera app — a tap is almost always "look here," not
    /// just "focus here."
    func focus(at devicePoint: CGPoint) {
        sessionQueue.async { [weak self] in
            guard let self, let device = self.currentInput?.device else { return }
            guard (try? device.lockForConfiguration()) != nil else { return }
            defer { device.unlockForConfiguration() }

            if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) {
                device.focusPointOfInterest = devicePoint
                device.focusMode = .autoFocus
            }
            if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.autoExpose) {
                device.exposurePointOfInterest = devicePoint
                device.exposureMode = .autoExpose
            }
        }
    }

    func toggleFlash() {
        guard let device = currentInput?.device, device.hasTorch else { return }
        isFlashOn.toggle()
    }

    func capturePhoto(completion: @escaping (UIImage?) -> Void) {
        captureCompletion = completion
        sessionQueue.async { [weak self] in
            guard let self else { return }
            let settings = AVCapturePhotoSettings()
            if self.isFlashOn, self.photoOutput.supportedFlashModes.contains(.on) {
                settings.flashMode = .on
            } else {
                settings.flashMode = .off
            }
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }
}

extension CameraSessionManager: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let image = photo.fileDataRepresentation().flatMap(UIImage.init(data:))
        DispatchQueue.main.async { [weak self] in
            self?.captureCompletion?(image)
            self?.captureCompletion = nil
        }
    }
}
