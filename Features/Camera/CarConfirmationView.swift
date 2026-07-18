import SwiftUI

struct CarConfirmationView: View {
    @ObservedObject var viewModel: CameraSpottingViewModel
    let image: UIImage

    // Snapshot the AI-populated values the moment this screen appears so
    // "Revert to AI Guess" knows what to go back to.
    @State private var initialMake = ""
    @State private var initialModel = ""
    @State private var initialColor = ""
    @State private var initialYear = ""

    @State private var showMakePicker = false
    @State private var showModelPicker = false
    @State private var showYearPicker = false
    // Wheel picker needs a concrete Int binding — synced to viewModel.year on confirm.
    @State private var pendingYear = Calendar.current.component(.year, from: Date())

    private let photoHeight: CGFloat = 320
    private let photoCornerRadius: CGFloat = 20

    var body: some View {
        ZStack {
            backgroundTint.ignoresSafeArea()

            VStack(spacing: 0) {
                header

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        photo
                            .padding(.horizontal, 16)

                        if viewModel.aiResult != nil {
                            aiMatchCard
                                .padding(.horizontal, 16)
                        }

                        if isEdited {
                            revertButton
                                .padding(.horizontal, 16)
                        }

                        detailRowsCard
                            .padding(.horizontal, 16)

                        captionSection
                            .padding(.horizontal, 16)
                    }
                    .padding(.top, 12)
                    .padding(.bottom, 8)
                }

                bottomBar
            }
        }
        .onAppear {
            initialMake = viewModel.make
            initialModel = viewModel.model
            initialColor = viewModel.color
            initialYear = viewModel.year
            pendingYear = Int(viewModel.year) ?? Calendar.current.component(.year, from: Date())
            if viewModel.requiresRetake { viewModel.isShowingRetakeAlert = true }
        }
        .onChange(of: viewModel.requiresRetake) { _, newValue in
            if newValue { viewModel.isShowingRetakeAlert = true }
        }
        .alert(
            "That entry doesn't match the car in the image.",
            isPresented: $viewModel.isShowingRetakeAlert
        ) {
            Button("Retake photo", action: viewModel.retake)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Please take another photo to verify this spot.")
        }
    }

    // MARK: - Helpers

    private var isEdited: Bool {
        guard viewModel.aiResult != nil else { return false }
        return viewModel.make != initialMake
            || viewModel.model != initialModel
            || viewModel.color != initialColor
            || viewModel.year != initialYear
    }

    private var yearPickerRange: ClosedRange<Int> {
        let current = Calendar.current.component(.year, from: Date())
        return 1970...(current + 1)
    }

    /// Plain "Make Model" readout overlaid on the photo — separate from the
    /// editable Make/Model rows below, which stay the actual way to change
    /// either value. Empty until there's something real to show.
    private var carName: String {
        [viewModel.make, viewModel.model]
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .joined(separator: " ")
    }

    /// A very subtle rarity-tinted wash behind the whole screen, persistent
    /// for as long as this screen instance is shown (resets whenever a
    /// fresh confirmation screen appears, e.g. after a retake) — see
    /// `RarityTier.badgeColor`.
    private var backgroundTint: some View {
        ZStack {
            AppColor.background
            if let tier = viewModel.matchedDefinition?.definition.rarityTier {
                tier.badgeColor.opacity(0.12)
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            // Not always a literal "retake" — mid-carousel (reviewing a
            // queued offline draft), this button means "discard this one
            // and move to the next," not "recapture this photo." See
            // `CameraSpottingViewModel.discardCurrentReviewOrRetake`.
            Button(action: viewModel.discardCurrentReviewOrRetake) {
                HStack(spacing: 4) {
                    Image(systemName: "chevron.left")
                    Text("Retake")
                }
                .font(.subheadline.weight(.medium))
                .foregroundColor(AppColor.textMuted)
                .padding(.vertical, 8)
                .contentShape(Rectangle())
            }
            Spacer()
            Text("Spot a car")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppColor.textMain)
            Spacer()
            Color.clear.frame(width: 56, height: 1)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    // MARK: - Photo

    private var photo: some View {
        ZStack {
            Image(uiImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(height: photoHeight)
                .frame(maxWidth: .infinity)
                .clipped()
                .cornerRadius(photoCornerRadius)

            if let tier = viewModel.matchedDefinition?.definition.rarityTier {
                PhotoBezelGlow(tier: tier, cornerRadius: photoCornerRadius)
                    .frame(height: photoHeight)
                    .frame(maxWidth: .infinity)
            } else {
                RoundedRectangle(cornerRadius: photoCornerRadius)
                    .stroke(AppColor.border, lineWidth: 1)
                    .frame(height: photoHeight)
                    .frame(maxWidth: .infinity)
            }

            VStack {
                HStack {
                    if viewModel.currentStreak >= 2 {
                        StreakSticker(days: viewModel.currentStreak)
                    }
                    Spacer()
                    if viewModel.isFirstTimeSpot {
                        NewCarSticker()
                    }
                }
                Spacer()
            }
            .padding(14)
            .frame(height: photoHeight)
            .frame(maxWidth: .infinity)

            if !carName.isEmpty {
                carNameBox
                    .frame(maxWidth: .infinity, maxHeight: photoHeight, alignment: .bottomLeading)
            }
        }
    }

    /// Flush against the photo's own left+bottom edges — an "L-shaped tag,"
    /// not a floating pill. Rounded at top-right and bottom-left (the
    /// bottom-left radius matches `photoCornerRadius` exactly so the tag
    /// nests seamlessly inside the photo's own rounded corner instead of a
    /// sharp edge poking past it); top-left and bottom-right stay sharp.
    /// Tinted by rarity so it reads as an extension of the bezel glow
    /// pooling in the corner, not a separate dark scrim. Sized to the text
    /// via `.background` (only the padding below adds to it), not a fixed
    /// frame, so the tag stays only slightly larger than the car's name.
    private var carNameBox: some View {
        Text(carName)
            .font(.system(size: 22, weight: .bold))
            .foregroundColor(.white)
            .multilineTextAlignment(.center)
            .shadow(color: .black.opacity(0.5), radius: 4, y: 1)
            .lineLimit(2)
            .frame(maxWidth: 190)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                ZStack {
                    TopRightBottomLeftRoundedRect(radius: photoCornerRadius)
                        .fill(nameBoxTint)
                    ShineOverlay()
                        .clipShape(TopRightBottomLeftRoundedRect(radius: photoCornerRadius))
                }
            )
    }

    /// Solid fill — same color driving `PhotoBezelGlow` for this car's
    /// rarity tier (grey for Common, up through blue/violet/gold for rarer
    /// tiers), so the tag reads as solid version of the glow, not a
    /// translucent scrim. Falls back to the Common grey when there's no
    /// match yet.
    private var nameBoxTint: Color {
        (viewModel.matchedDefinition?.definition.rarityTier ?? .common).badgeColor
    }

    // MARK: - AI Match card

    @ViewBuilder
    private var aiMatchCard: some View {
        if let ai = viewModel.aiResult {
            HStack(spacing: 8) {
                Text("\(Int((ai.confidence * 100).rounded()))% Match")
                    .font(.caption.weight(.bold))
                    .foregroundColor(matchTextColor)
                if !viewModel.locationLabel.isEmpty {
                    Text("· \(viewModel.locationLabel)")
                        .font(.caption2.weight(.medium))
                        .foregroundColor(AppColor.textMuted)
                        .lineLimit(1)
                }
                Spacer()
                if let tier = viewModel.matchedDefinition?.definition.rarityTier {
                    rarityBadge(tier)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(AppColor.raised)
            .cornerRadius(10)
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppColor.border, lineWidth: 1))
        }
    }

    /// Plain (no pill/background) so it doesn't visually duplicate
    /// `rarityBadge`'s capsule treatment on the same row — tinted by
    /// rarity when there's a real match to tie it to, otherwise a neutral
    /// fallback.
    private var matchTextColor: Color {
        viewModel.matchedDefinition?.definition.rarityTier.badgeColor ?? AppColor.textMuted
    }

    private func rarityBadge(_ tier: RarityTier) -> some View {
        Text(tier.displayName.uppercased())
            .font(.caption2.weight(.bold))
            .foregroundColor(tier.badgeColor)
            .kerning(0.3)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tier.badgeColor.opacity(0.16))
            .clipShape(Capsule())
    }

    // MARK: - Revert button

    private var revertButton: some View {
        Button {
            viewModel.make = initialMake
            viewModel.model = initialModel
            viewModel.color = initialColor
            viewModel.year = initialYear
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "sparkles")
                    .font(.caption)
                Text("Revert to AI Guess")
                    .font(.caption.weight(.semibold))
            }
            .foregroundColor(AppColor.brakeOrange)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Detail rows card
    //
    // Make/Model are the dominant, large-type fields; Year and Color are a
    // smaller secondary row beneath — both still editable (Year via the
    // wheel picker), except Color, which is a non-interactive swatch for
    // now (the real color picker is coming in a later pass).

    private var detailRowsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 0) {
                dominantRow(label: "Make", value: viewModel.make, placeholder: "Select make") {
                    showMakePicker = true
                }
                .sheet(isPresented: $showMakePicker) {
                    SpotSearchablePickerSheet(
                        title: "Choose make",
                        options: viewModel.makeOptions,
                        selection: $viewModel.make
                    )
                }

                dominantRow(label: "Model", value: viewModel.model, placeholder: "Select model") {
                    showModelPicker = true
                }
                .sheet(isPresented: $showModelPicker) {
                    SpotModelPickerSheet(options: viewModel.modelOptions, selection: $viewModel.model)
                }
            }

            Divider().background(AppColor.border)

            HStack(spacing: 20) {
                secondaryYearRow
                Spacer()
                secondaryColorSwatch
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(AppColor.raised)
        .cornerRadius(14)
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppColor.border, lineWidth: 1))
        .sheet(isPresented: $showYearPicker) {
            SpotYearPickerSheet(
                range: yearPickerRange,
                selected: $pendingYear,
                onConfirm: { viewModel.year = "\(pendingYear)" },
                onClear: { viewModel.year = "" }
            )
        }
    }

    private func dominantRow(
        label: String,
        value: String,
        placeholder: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(alignment: .center) {
                Text(label)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(AppColor.textFaint)
                    .textCase(.uppercase)
                    .kerning(0.3)
                    .frame(width: 80, alignment: .leading)
                Text(value.isEmpty ? placeholder : value)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundColor(value.isEmpty ? AppColor.textFaint : AppColor.textMain)
                    .lineLimit(1)
                Spacer()
                Image(systemName: "chevron.down")
                    .font(.caption)
                    .foregroundColor(AppColor.textFaint)
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var secondaryYearRow: some View {
        Button {
            if let y = Int(viewModel.year) { pendingYear = y }
            showYearPicker = true
        } label: {
            HStack(spacing: 4) {
                Text("Year")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(AppColor.textFaint)
                Text(viewModel.year.isEmpty ? "—" : viewModel.year)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(viewModel.year.isEmpty ? AppColor.textFaint : AppColor.textMuted)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9))
                    .foregroundColor(AppColor.textFaint)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Non-interactive for now — a small preview of the current color only.
    /// The real tap-to-open swatch picker is a follow-up pass.
    private var secondaryColorSwatch: some View {
        HStack(spacing: 6) {
            Text("Color")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(AppColor.textFaint)
            Circle()
                .fill(colorSwatchFill)
                .frame(width: 18, height: 18)
                .overlay(Circle().strokeBorder(AppColor.border, lineWidth: 1))
        }
    }

    private var colorSwatchFill: Color {
        guard !viewModel.color.isEmpty,
              let entry = CarCatalog.colorSwatchMap.first(where: { $0.name == viewModel.color })
        else { return AppColor.raised }
        return entry.color
    }

    // MARK: - Caption

    /// The "Caption" label is its own row, separate from the input box
    /// beneath it — grouped tightly (spacing: 8) so the label alone lands
    /// within the initial viewport (no scroll needed) while the box itself
    /// sits just below the fold, only revealed once the user scrolls.
    private var captionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Caption")
                .font(.subheadline.weight(.semibold))
                .foregroundColor(AppColor.textMain)
            captionField
        }
    }

    private var captionField: some View {
        TextField("Add a caption…", text: $viewModel.caption, axis: .vertical)
            .lineLimit(1...2)
            .font(.system(size: 14))
            .foregroundColor(AppColor.textMain)
            .padding(12)
            .background(AppColor.raised)
            .cornerRadius(12)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
    }

    // MARK: - Bottom bar (pinned)

    private var bottomBar: some View {
        VStack(spacing: 8) {
            Divider().background(AppColor.border)

            SwiftUI.Group {
                if let reason = viewModel.mismatchReason {
                    SpotRetakeRequiredBanner(reason: reason, onRetake: viewModel.retake)
                } else if viewModel.isLikelyScreenPhoto {
                    SpotScreenPhotoWarningBanner(onRetake: viewModel.retake)
                } else if viewModel.claimStatus != .notClaimed {
                    SpotAlreadyClaimedBanner(claimStatus: viewModel.claimStatus)
                } else if let preview = viewModel.pointPreview {
                    SpotPointBuildupView(preview: preview)
                } else {
                    SpotPointsBanner(
                        status: viewModel.effectiveVerificationStatus,
                        earnsPoints: viewModel.earnsPoints
                    )
                }
            }
            .padding(.horizontal, 16)

            SpotSubmitButton(
                isEnabled: viewModel.canSubmit && !viewModel.requiresRetake,
                action: viewModel.submit
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 20)
        }
        .padding(.top, 8)
        .background(AppColor.background)
    }
}

// MARK: - Bezel glow

/// Half of a rounded-rect outline traced from the top-center point down to
/// the bottom-center point — paired with its mirror (`leading: false`) so
/// the two halves can animate independently outward from the top and meet
/// at the bottom, tracing the glow "down both sides" around the photo.
private struct RoundedRectHalfOutline: Shape {
    let cornerRadius: CGFloat
    let leading: Bool

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let r = min(cornerRadius, rect.width / 2, rect.height / 2)
        let topCenter = CGPoint(x: rect.midX, y: rect.minY)
        let bottomCenter = CGPoint(x: rect.midX, y: rect.maxY)
        let nearCorner = CGPoint(x: leading ? rect.minX : rect.maxX, y: rect.minY)
        let farCorner = CGPoint(x: leading ? rect.minX : rect.maxX, y: rect.maxY)

        path.move(to: topCenter)
        path.addArc(tangent1End: nearCorner, tangent2End: farCorner, radius: r)
        path.addArc(tangent1End: farCorner, tangent2End: bottomCenter, radius: r)
        path.addLine(to: bottomCenter)
        return path
    }
}

/// A rectangle rounded at its top-right and bottom-left corners — top-left
/// and bottom-right stay a sharp 90° join. Used for the car-name tag: the
/// bottom-left radius is passed as `photoCornerRadius` so it nests exactly
/// into the photo's own rounded corner (see `carNameBox`), while top-right
/// rounds the corner facing into the photo.
private struct TopRightBottomLeftRoundedRect: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let r = min(radius, rect.width / 2, rect.height / 2)
        let topLeft = CGPoint(x: rect.minX, y: rect.minY)
        let topRight = CGPoint(x: rect.maxX, y: rect.minY)
        let bottomRight = CGPoint(x: rect.maxX, y: rect.maxY)
        let bottomLeft = CGPoint(x: rect.minX, y: rect.maxY)

        path.move(to: topLeft)
        path.addArc(tangent1End: topRight, tangent2End: bottomRight, radius: r)
        path.addLine(to: bottomRight)
        path.addArc(tangent1End: bottomLeft, tangent2End: topLeft, radius: r)
        path.closeSubpath()
        return path
    }
}

/// A single diagonal light band that sweeps once across whatever it's
/// clipped to (~1.5s, starting shortly after appear) — the "shine" on the
/// car-name tag. Purely decorative, never blocks anything.
private struct ShineOverlay: View {
    @State private var progress: CGFloat = -0.6

    var body: some View {
        GeometryReader { geo in
            LinearGradient(
                colors: [.clear, .white.opacity(0.55), .clear],
                startPoint: .top, endPoint: .bottom
            )
            .frame(width: max(geo.size.width, geo.size.height) * 0.35)
            .rotationEffect(.degrees(20))
            .offset(x: geo.size.width * progress)
        }
        .allowsHitTesting(false)
        .task {
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 1.5)) {
                progress = 1.6
            }
        }
    }
}

/// The rarity-colored trace-in animation around the photo — plays once on
/// appear (~1s), then settles into a continuously rotating highlight
/// (medium speed, forever) traveling around the perimeter, plus an ambient
/// shadow pulse and (once that entrance trace is done) `RotatingGlowBorder`
/// — the same rotating-glow technique the leaderboard chart's box uses,
/// tinted to this spot's rarity color instead of orange, layered in behind
/// everything else so this reads at the same vibrancy as the chart rather
/// than the calmer native `.shadow` alone. Uncommon-tier-and-above cars get
/// a bigger, faster shadow pulse "burst" — common stays calmer. Only the
/// gradient's shading rotates, not the shape itself, so the rounded rect
/// never visually distorts.
private struct PhotoBezelGlow: View {
    let tier: RarityTier
    let cornerRadius: CGFloat

    @State private var traceProgress: CGFloat = 0
    @State private var shadowRadius: CGFloat
    @State private var shadowOpacity: Double
    @State private var rotation: Double = 0
    @State private var highlightOpacity: Double = 0
    @State private var glowOpacity: Double = 0

    private var color: Color { tier.badgeColor }
    private var isHighTier: Bool { tier >= .uncommon }

    init(tier: RarityTier, cornerRadius: CGFloat) {
        self.tier = tier
        self.cornerRadius = cornerRadius
        let baseRadius: CGFloat = tier >= .uncommon ? 3 : 2
        let baseOpacity: Double = tier >= .uncommon ? 0.35 : 0.3
        _shadowRadius = State(initialValue: baseRadius)
        _shadowOpacity = State(initialValue: baseOpacity)
    }

    /// A conic gradient with one bright white "shine" spot (rest stays dim,
    /// near the base tier color) — rotating `startAngle`/`endAngle` together
    /// over time sweeps that shine around the border continuously, like a
    /// glint of light traveling over metal rather than just a brighter
    /// patch of the same tint.
    private var travelingGradient: AngularGradient {
        AngularGradient(
            gradient: Gradient(stops: [
                .init(color: color.opacity(0.35), location: 0.0),
                .init(color: color.opacity(0.35), location: 0.78),
                .init(color: color, location: 0.85),
                .init(color: .white, location: 0.90),
                .init(color: color, location: 0.95),
                .init(color: color.opacity(0.35), location: 1.0),
            ]),
            center: .center,
            startAngle: .degrees(rotation),
            endAngle: .degrees(rotation + 360)
        )
    }

    var body: some View {
        ZStack {
            RotatingGlowBorder(color: color, cornerRadius: cornerRadius)
                .opacity(glowOpacity)

            RoundedRectHalfOutline(cornerRadius: cornerRadius, leading: true)
                .trim(from: 0, to: traceProgress)
                .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            RoundedRectHalfOutline(cornerRadius: cornerRadius, leading: false)
                .trim(from: 0, to: traceProgress)
                .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))

            // The continuously traveling highlight — faded in only once the
            // entrance trace has fully drawn the outline underneath.
            ZStack {
                RoundedRectHalfOutline(cornerRadius: cornerRadius, leading: true)
                    .stroke(travelingGradient, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                RoundedRectHalfOutline(cornerRadius: cornerRadius, leading: false)
                    .stroke(travelingGradient, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
            .opacity(highlightOpacity)
        }
        .shadow(color: color.opacity(shadowOpacity), radius: shadowRadius)
        .onAppear {
            withAnimation(.easeOut(duration: 1.0)) {
                traceProgress = 1
            }
        }
        .task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) {
                highlightOpacity = 1
                glowOpacity = 1
            }
            withAnimation(.linear(duration: 4.5).repeatForever(autoreverses: false)) {
                rotation = 360
            }
            withAnimation(
                .easeInOut(duration: isHighTier ? 1.3 : 1.8).repeatForever(autoreverses: true)
            ) {
                shadowRadius = isHighTier ? 5 : 3.5
                shadowOpacity = isHighTier ? 0.5 : 0.42
            }
        }
    }
}

// MARK: - Stickers

/// "First time spotting this model" sticker — real signal from
/// `CameraSpottingViewModel.isFirstTimeSpot`, never shown speculatively.
private struct NewCarSticker: View {
    @State private var isVisible = false

    var body: some View {
        Text("NEW CAR")
            .font(.system(size: 11, weight: .heavy))
            .kerning(0.4)
            .foregroundColor(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(AppColor.teal)
            .clipShape(Capsule())
            .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
            .scaleEffect(isVisible ? 1 : 0.3)
            .rotationEffect(.degrees(isVisible ? -5 : -28))
            .opacity(isVisible ? 1 : 0)
            .task {
                try? await Task.sleep(nanoseconds: 300_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) {
                    isVisible = true
                }
            }
    }
}

/// Streak sticker — real signal from `CameraSpottingViewModel.currentStreak`
/// (maintained server-side, see the `20260723000000_spot_streaks`
/// migration). Only shown at 2+ so a first-ever spot doesn't read as "a
/// streak."
private struct StreakSticker: View {
    let days: Int
    @State private var isVisible = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "flame.fill")
                .font(.system(size: 11))
            Text("\(days) day streak")
                .font(.system(size: 12, weight: .bold))
        }
        .foregroundColor(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(AppColor.brakeOrange)
        .clipShape(Capsule())
        .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
        .scaleEffect(isVisible ? 1 : 0.3)
        .rotationEffect(.degrees(isVisible ? 5 : 28))
        .opacity(isVisible ? 1 : 0)
        .task {
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.55)) {
                isVisible = true
            }
        }
    }
}

// MARK: - Point build-up preview

/// Animated base → bonus point reveal, shown only when
/// `CameraSpottingViewModel.pointPreview` is non-nil (in an active game and
/// the spot earns points). Purely decorative — `SpotSubmitButton` above is
/// never disabled by this, and the animation plays independently of
/// whether the user has already tapped Post.
private struct SpotPointBuildupView: View {
    let preview: SpotPointPreview

    @State private var displayedTotal = 0
    @State private var visibleLine: SpotPointPreviewLine?
    /// Gates `BannerShineOverlay` in — only added once the buildup below
    /// has fully settled, so the continuous shine reads as a quiet "this
    /// is locked in" cue rather than competing with the reveal itself.
    @State private var showShine = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let visibleLine {
                Text("\(visibleLine.label) +\(visibleLine.points)")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(AppColor.successGreen)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .id(visibleLine.id)
            }
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundColor(AppColor.successGreen)
                Text("\(displayedTotal) points")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(AppColor.successGreen)
                    .contentTransition(.numericText())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppColor.successGreen.opacity(0.12))
        .cornerRadius(10)
        .overlay {
            if showShine {
                BannerShineOverlay()
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .task { await animateBuildup() }
    }

    // Timings are the original pass's values × 1.2 (~20% slower), per
    // design feedback that the original pace felt slightly too quick.
    private func animateBuildup() async {
        displayedTotal = 0
        withAnimation(.easeOut(duration: 0.6)) {
            displayedTotal = preview.basePoints
        }
        if !preview.bonusLines.isEmpty {
            for line in preview.bonusLines {
                try? await Task.sleep(nanoseconds: 660_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.easeOut(duration: 0.36)) {
                    visibleLine = line
                    displayedTotal += line.points
                }
            }
            try? await Task.sleep(nanoseconds: 1_680_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.36)) {
                visibleLine = nil
            }
        } else {
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
        }
        showShine = true
    }
}

/// A very faint diagonal light band that loops forever across the points
/// banner — dimmer than `ShineOverlay`'s one-shot reveal sweep (which
/// disappears after ~1.5s) since this one runs indefinitely and needs to
/// stay in the background rather than draw the eye every pass.
private struct BannerShineOverlay: View {
    @State private var progress: CGFloat = -0.6

    var body: some View {
        GeometryReader { geo in
            LinearGradient(
                colors: [.clear, .white.opacity(0.18), .clear],
                startPoint: .top, endPoint: .bottom
            )
            .frame(width: max(geo.size.width, geo.size.height) * 0.35)
            .rotationEffect(.degrees(20))
            .offset(x: geo.size.width * progress)
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.linear(duration: 2.4).repeatForever(autoreverses: false)) {
                progress = 1.6
            }
        }
    }
}

// MARK: - Searchable picker sheet (Make)

struct SpotSearchablePickerSheet: View {
    let title: String
    let options: [String]
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var filtered: [String] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return options }
        let prefix = options.filter { $0.lowercased().hasPrefix(q) }.sorted()
        let rest = options
            .filter { !$0.lowercased().hasPrefix(q) && $0.lowercased().contains(q) }
            .sorted()
        return prefix + rest
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.background.ignoresSafeArea()
                List {
                    ForEach(filtered, id: \.self) { option in
                        Button {
                            selection = option
                            dismiss()
                        } label: {
                            HStack {
                                Text(option)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(AppColor.textMain)
                                Spacer()
                                if option == selection {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(AppColor.brakeOrange)
                                }
                            }
                        }
                        .listRowBackground(AppColor.raised)
                    }
                }
                .scrollContentBackground(.hidden)
                .searchable(text: $query, prompt: "Search")
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Model picker sheet (searchable, but you can also type a new one)

/// A dropdown you can still type a brand-new value into: searches
/// `options` as you type, and whenever the typed text doesn't exactly
/// match an existing option, offers a "Use '<text>'" row to confirm it as
/// a new model. Works even when `options` is empty (make not yet matched
/// in the catalog) — the list is just always empty and typing is the only
/// way in.
struct SpotModelPickerSheet: View {
    let options: [String]
    @Binding var selection: String
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }

    private var filtered: [String] {
        let q = trimmedQuery.lowercased()
        guard !q.isEmpty else { return options }
        let prefix = options.filter { $0.lowercased().hasPrefix(q) }.sorted()
        let rest = options
            .filter { !$0.lowercased().hasPrefix(q) && $0.lowercased().contains(q) }
            .sorted()
        return prefix + rest
    }

    private var exactMatchExists: Bool {
        options.contains { $0.caseInsensitiveCompare(trimmedQuery) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.background.ignoresSafeArea()
                List {
                    if !trimmedQuery.isEmpty && !exactMatchExists {
                        Button {
                            selection = trimmedQuery
                            dismiss()
                        } label: {
                            HStack {
                                Image(systemName: "plus.circle.fill")
                                    .foregroundColor(AppColor.brakeOrange)
                                Text("Use “\(trimmedQuery)”")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(AppColor.textMain)
                                Spacer()
                            }
                        }
                        .listRowBackground(AppColor.raised)
                    }
                    ForEach(filtered, id: \.self) { option in
                        Button {
                            selection = option
                            dismiss()
                        } label: {
                            HStack {
                                Text(option)
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(AppColor.textMain)
                                Spacer()
                                if option == selection {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(AppColor.brakeOrange)
                                }
                            }
                        }
                        .listRowBackground(AppColor.raised)
                    }
                }
                .scrollContentBackground(.hidden)
                .searchable(text: $query, prompt: "Search or type a new model")
            }
            .navigationTitle("Choose model")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

// MARK: - Year wheel picker sheet

private struct SpotYearPickerSheet: View {
    let range: ClosedRange<Int>
    @Binding var selected: Int
    let onConfirm: () -> Void
    let onClear: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                AppColor.background.ignoresSafeArea()
                Picker("Year", selection: $selected) {
                    ForEach(Array(range).reversed(), id: \.self) { year in
                        Text(verbatim: "\(year)").tag(year)
                    }
                }
                .pickerStyle(.wheel)
                .labelsHidden()
            }
            .navigationTitle("Select year")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear") {
                        onClear()
                        dismiss()
                    }
                    .foregroundColor(AppColor.textFaint)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        onConfirm()
                        dismiss()
                    }
                    .foregroundColor(AppColor.brakeOrange)
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}

#Preview {
    ZStack {
        AppColor.background.ignoresSafeArea()
        CarConfirmationView(
            viewModel: CameraSpottingViewModel(),
            image: UIImage(systemName: "car.side.fill") ?? UIImage()
        )
    }
}
