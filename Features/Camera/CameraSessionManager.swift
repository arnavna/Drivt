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

    let session = AVCaptureSession()

    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "camera.session.queue")
    private var currentInput: AVCaptureDeviceInput?
    private var captureCompletion: ((UIImage?) -> Void)?
    private var didConfigure = false

    func requestAccessAndStart() {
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
        sessionQueue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
    }

    private func startSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if !self.didConfigure {
                self.configureSession()
            }
            if !self.session.isRunning {
                self.session.startRunning()
            }
        }
    }

    private func configureSession() {
        session.beginConfiguration()
        session.sessionPreset = .photo

        if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
           let input = try? AVCaptureDeviceInput(device: device),
           session.canAddInput(input) {
            session.addInput(input)
            currentInput = input
        }

        if session.canAddOutput(photoOutput) {
            photoOutput.maxPhotoQualityPrioritization = .balanced
            session.addOutput(photoOutput)
        }

        session.commitConfiguration()
        didConfigure = true
    }

    func flipCamera() {
        sessionQueue.async { [weak self] in
            guard let self, let currentInput = self.currentInput else { return }
            let newPosition: AVCaptureDevice.Position = currentInput.device.position == .back ? .front : .back
            guard let newDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: newPosition),
                  let newInput = try? AVCaptureDeviceInput(device: newDevice) else { return }

            self.session.beginConfiguration()
            self.session.removeInput(currentInput)
            if self.session.canAddInput(newInput) {
                self.session.addInput(newInput)
                self.currentInput = newInput
            } else {
                self.session.addInput(currentInput)
            }
            self.session.commitConfiguration()

            DispatchQueue.main.async { self.isFrontCamera = newPosition == .front }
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
