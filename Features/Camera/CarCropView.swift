import SwiftUI

/// Crop/confirm step between capture and recognition — lets the user frame
/// just the car before the photo is sent to `recognize-car`, so the AI
/// isn't confused by background cars, signage, or bystanders. The full
/// (uncropped, plate-blurred) photo is still what gets uploaded and shown
/// in the feed/garage; only this cropped region is sent for recognition.
struct CarCropView: View {
    let image: UIImage
    /// `nil` means "use the whole photo" (user tapped skip).
    var onConfirm: (UIImage?) -> Void
    var onRetake: () -> Void

    @State private var cropRect: CGRect = .zero
    @State private var imageFrame: CGRect = .zero
    @State private var moveStartRect: CGRect?
    @State private var resizeStartRect: CGRect?

    private let minCropSide: CGFloat = 80
    private let handleDiameter: CGFloat = 26

    private enum Corner: CaseIterable, Hashable {
        case topLeft, topRight, bottomLeft, bottomRight

        func point(in rect: CGRect) -> CGPoint {
            switch self {
            case .topLeft: return CGPoint(x: rect.minX, y: rect.minY)
            case .topRight: return CGPoint(x: rect.maxX, y: rect.minY)
            case .bottomLeft: return CGPoint(x: rect.minX, y: rect.maxY)
            case .bottomRight: return CGPoint(x: rect.maxX, y: rect.maxY)
            }
        }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black.ignoresSafeArea()

                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: geo.size.width, height: geo.size.height)

                if imageFrame != .zero {
                    dimMask
                    cropBox
                    cornerHandles
                }

                VStack {
                    header
                    Spacer()
                    footer
                }
            }
            .onAppear {
                guard imageFrame == .zero else { return }
                let frame = Self.aspectFitFrame(imageSize: image.size, in: geo.size)
                imageFrame = frame
                cropRect = Self.defaultCropRect(in: frame)
            }
        }
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text("Frame the car")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.white)
            Text("Drag the corners so just the car is inside the box")
                .font(.caption)
                .foregroundColor(.white.opacity(0.7))
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var dimMask: some View {
        Rectangle()
            .fill(Color.black.opacity(0.6))
            .overlay(
                Rectangle()
                    .frame(width: cropRect.width, height: cropRect.height)
                    .position(x: cropRect.midX, y: cropRect.midY)
                    .blendMode(.destinationOut)
            )
            .compositingGroup()
            .allowsHitTesting(false)
    }

    private var cropBox: some View {
        Rectangle()
            .stroke(AppColor.brakeOrange, lineWidth: 2)
            .frame(width: cropRect.width, height: cropRect.height)
            .position(x: cropRect.midX, y: cropRect.midY)
            .gesture(moveGesture)
    }

    private var cornerHandles: some View {
        ForEach(Corner.allCases, id: \.self) { corner in
            Circle()
                .fill(AppColor.brakeOrange)
                .overlay(Circle().stroke(Color.white, lineWidth: 2))
                .frame(width: handleDiameter, height: handleDiameter)
                .position(corner.point(in: cropRect))
                .gesture(resizeGesture(for: corner))
        }
    }

    private var footer: some View {
        VStack(spacing: 12) {
            Button(action: confirmCrop) {
                Text("Use this crop")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(AppColor.background)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(AppColor.brakeOrange)
                    .cornerRadius(12)
            }

            HStack(spacing: 20) {
                Button("Retake", action: onRetake)
                Spacer()
                Button("Use whole photo") { onConfirm(nil) }
            }
            .font(.subheadline.weight(.medium))
            .foregroundColor(.white.opacity(0.85))
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 32)
    }

    private func confirmCrop() {
        onConfirm(croppedImage() ?? image)
    }

    // MARK: Gestures

    private var moveGesture: some Gesture {
        DragGesture()
            .onChanged { value in
                let start = moveStartRect ?? cropRect
                if moveStartRect == nil { moveStartRect = start }
                var rect = start
                rect.origin.x += value.translation.width
                rect.origin.y += value.translation.height
                cropRect = clamp(rect)
            }
            .onEnded { _ in moveStartRect = nil }
    }

    private func resizeGesture(for corner: Corner) -> some Gesture {
        DragGesture()
            .onChanged { value in
                let start = resizeStartRect ?? cropRect
                if resizeStartRect == nil { resizeStartRect = start }
                var rect = start
                switch corner {
                case .topLeft:
                    rect.origin.x += value.translation.width
                    rect.origin.y += value.translation.height
                    rect.size.width -= value.translation.width
                    rect.size.height -= value.translation.height
                case .topRight:
                    rect.origin.y += value.translation.height
                    rect.size.width += value.translation.width
                    rect.size.height -= value.translation.height
                case .bottomLeft:
                    rect.origin.x += value.translation.width
                    rect.size.width -= value.translation.width
                    rect.size.height += value.translation.height
                case .bottomRight:
                    rect.size.width += value.translation.width
                    rect.size.height += value.translation.height
                }
                cropRect = clamp(rect)
            }
            .onEnded { _ in resizeStartRect = nil }
    }

    private func clamp(_ rect: CGRect) -> CGRect {
        var r = rect
        r.size.width = max(minCropSide, min(r.width, imageFrame.width))
        r.size.height = max(minCropSide, min(r.height, imageFrame.height))
        r.origin.x = max(imageFrame.minX, min(r.origin.x, imageFrame.maxX - r.width))
        r.origin.y = max(imageFrame.minY, min(r.origin.y, imageFrame.maxY - r.height))
        return r
    }

    // MARK: Geometry helpers

    private static func aspectFitFrame(imageSize: CGSize, in containerSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else {
            return CGRect(origin: .zero, size: containerSize)
        }
        let scale = min(containerSize.width / imageSize.width, containerSize.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        let origin = CGPoint(x: (containerSize.width - size.width) / 2, y: (containerSize.height - size.height) / 2)
        return CGRect(origin: origin, size: size)
    }

    private static func defaultCropRect(in frame: CGRect) -> CGRect {
        let inset: CGFloat = 0.15
        let width = frame.width * (1 - inset * 2)
        let height = frame.height * (1 - inset * 2)
        return CGRect(x: frame.midX - width / 2, y: frame.midY - height / 2, width: width, height: height)
    }

    /// Renders `image` into a fixed-orientation, 1x-scale pixel buffer (so
    /// `image.size` maps 1:1 to pixels regardless of EXIF orientation),
    /// then crops it using `cropRect` mapped from view space into that
    /// pixel space via `imageFrame`.
    private func croppedImage() -> UIImage? {
        guard imageFrame.width > 0, imageFrame.height > 0 else { return nil }

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        let normalized = renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: image.size))
        }
        guard let cgImage = normalized.cgImage else { return nil }

        let scaleX = image.size.width / imageFrame.width
        let scaleY = image.size.height / imageFrame.height
        let pixelRect = CGRect(
            x: (cropRect.minX - imageFrame.minX) * scaleX,
            y: (cropRect.minY - imageFrame.minY) * scaleY,
            width: cropRect.width * scaleX,
            height: cropRect.height * scaleY
        ).intersection(CGRect(origin: .zero, size: image.size))

        guard let cropped = cgImage.cropping(to: pixelRect) else { return nil }
        return UIImage(cgImage: cropped)
    }
}

#Preview {
    CarCropView(
        image: UIImage(systemName: "car.side.fill") ?? UIImage(),
        onConfirm: { _ in },
        onRetake: {}
    )
}
