import AVFoundation
import SwiftUI

/// Bridges an `AVCaptureVideoPreviewLayer` into SwiftUI for the live camera feed.
struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession
    /// Tap-to-focus callback: `viewPoint` is where to draw the focus
    /// reticle (in this view's own SwiftUI-local coordinate space —
    /// what the caller needs is `AVCaptureVideoPreviewLayer`'s own
    /// `.resizeAspectFill`-aware conversion, not a hand-rolled
    /// coordinate transform, which is why this lives here rather than
    /// as a plain SwiftUI `.onTapGesture` on the caller's side); `devicePoint`
    /// is the same tap already converted to the 0...1 device point
    /// `AVCaptureDevice.focusPointOfInterest`/`exposurePointOfInterest`
    /// expect.
    var onTapToFocus: (_ viewPoint: CGPoint, _ devicePoint: CGPoint) -> Void = { _, _ in }

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        let startTime = CACurrentMediaTime()
        view.videoPreviewLayer.session = session
        let duration = (CACurrentMediaTime() - startTime) * 1000
        print("⏱️ CameraPreviewView session assignment took: \(duration) ms")
        view.videoPreviewLayer.videoGravity = .resizeAspectFill

        let tapGesture = UITapGestureRecognizer(
            target: context.coordinator, action: #selector(Coordinator.handleTap(_:))
        )
        view.addGestureRecognizer(tapGesture)
        context.coordinator.previewView = view

        return view
    }

    func updateUIView(_ uiView: PreviewView, context: Context) {
        context.coordinator.onTapToFocus = onTapToFocus
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onTapToFocus: onTapToFocus)
    }

    final class Coordinator: NSObject {
        var onTapToFocus: (_ viewPoint: CGPoint, _ devicePoint: CGPoint) -> Void
        weak var previewView: PreviewView?

        init(onTapToFocus: @escaping (_ viewPoint: CGPoint, _ devicePoint: CGPoint) -> Void) {
            self.onTapToFocus = onTapToFocus
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let previewView else { return }
            let viewPoint = gesture.location(in: previewView)
            // `captureDevicePointConverted(fromLayerPoint:)` is what
            // correctly accounts for `.resizeAspectFill` — the visible
            // video content doesn't map 1:1 to the layer's bounds
            // whenever the camera's aspect ratio doesn't match the
            // view's, so a manual proportion-based conversion here would
            // be wrong on plenty of devices/orientations.
            let devicePoint = previewView.videoPreviewLayer.captureDevicePointConverted(fromLayerPoint: viewPoint)
            onTapToFocus(viewPoint, devicePoint)
        }
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

        var videoPreviewLayer: AVCaptureVideoPreviewLayer {
            // swiftlint:disable:next force_cast
            layer as! AVCaptureVideoPreviewLayer
        }
    }
}
