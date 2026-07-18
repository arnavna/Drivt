import SwiftUI

/// Full-screen "Move and Scale" cropper for garage car photos.
/// Presents over the wizard as a `.fullScreenCover`, mirrors the same
/// drag/pinch/clamp/ImageRenderer pattern used by CircularCropperView
/// for avatar photos. Output is a 2.35:1 UIImage that matches the
/// detail view photo block and the hero card image area.
struct CarImageCropperView: View {
    let image: UIImage
    let onCancel: () -> Void
    let onConfirm: (UIImage) -> Void

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var isRendering = false

    private var cropWidth: CGFloat { UIScreen.main.bounds.width - 40 }
    private var cropHeight: CGFloat { cropWidth / 2.35 }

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
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.white.opacity(0.6), lineWidth: 1))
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
            Text("Frame your car")
                .font(.system(size: 21, weight: .bold))
                .foregroundColor(.white)
            Text("Drag to pan, pinch to zoom.")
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
            .frame(width: cropWidth, height: cropHeight)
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
        let cropAspect = cropWidth / cropHeight

        let renderedWidth: CGFloat
        let renderedHeight: CGFloat
        if imageAspect > cropAspect {
            renderedHeight = cropHeight
            renderedWidth = cropHeight * imageAspect
        } else {
            renderedWidth = cropWidth
            renderedHeight = cropWidth / imageAspect
        }

        let maxX = max(0, (renderedWidth * scale - cropWidth) / 2)
        let maxY = max(0, (renderedHeight * scale - cropHeight) / 2)

        return CGSize(
            width: min(max(proposed.width, -maxX), maxX),
            height: min(max(proposed.height, -maxY), maxY)
        )
    }

    private func confirm() {
        isRendering = true
        let renderer = ImageRenderer(content: cropSurface.frame(width: cropWidth, height: cropHeight))
        renderer.scale = 2
        if let cropped = renderer.uiImage {
            onConfirm(cropped)
        } else {
            onCancel()
        }
    }
}
