import SwiftUI
import MapKit
import NukeUI
import Nuke

// MARK: - Host view

struct CrewMapView: View {
    @ObservedObject var viewModel: MapActivityViewModel
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var hasCenteredOnInitialRegion = false
    @State private var scrollToPinID: UUID?
    @State private var showMapSettings = false

    /// Single source of truth for what the map/drawer is currently focused
    /// on. Replaces two separately-mutated `@State` vars (a selected pin ID
    /// and a selected cluster's pins) that had to be kept mutually exclusive
    /// by hand at every call site — this makes that exclusivity structural.
    private enum MapFocusState: Equatable {
        case feed
        case singlePin(UUID)
        case clusterFiltered(clusterID: String, pinIDs: [UUID])
        case postDetail(UUID)
    }
    @State private var focusState: MapFocusState = .feed

    private var selectedPinID: UUID? {
        switch focusState {
        case .singlePin(let id), .postDetail(let id): return id
        case .feed, .clusterFiltered: return nil
        }
    }

    private var selectedClusterPins: [MapActivityPin] {
        guard case .clusterFiltered(_, let pinIDs) = focusState else { return [] }
        // Reconstruct in `pinIDs`' order (its order is the original cluster's
        // pin order) rather than filtering `viewModel.pins`, whose ordering
        // may differ.
        return pinIDs.compactMap { id in viewModel.pins.first { $0.id == id } }
    }

    /// True whenever the drawer should show a back button instead of the
    /// plain "Activity" title — a cluster filter, or a card-tap-initiated
    /// post detail wireframe (see `focusMap(on:)`).
    private var isDrawerBackButtonActive: Bool {
        switch focusState {
        case .clusterFiltered, .postDetail: return true
        case .feed, .singlePin: return false
        }
    }

    /// What the drawer's list shows: everything; just one cluster's members
    /// when a cluster filter is active; or, for `.postDetail`, just the
    /// tapped pin as a stand-in until the real detail view replaces this
    /// list entirely in a later phase.
    private var drawerPins: [MapActivityPin] {
        switch focusState {
        case .clusterFiltered: return selectedClusterPins
        case .postDetail(let id): return viewModel.pins.filter { $0.id == id }
        case .feed, .singlePin: return viewModel.pins
        }
    }

    /// Rows the drawer should render as highlighted: the single selected
    /// pin, or every pin in an active cluster filter (they're all "the
    /// cluster" the user tapped).
    private var drawerHighlightedPinIDs: Set<UUID> {
        switch focusState {
        case .singlePin(let id), .postDetail(let id): return [id]
        case .clusterFiltered(_, let pinIDs): return Set(pinIDs)
        case .feed: return []
        }
    }

    /// The spring every drawer-detent transition snaps with — one constant
    /// so the tap-to-expand shortcut and any future programmatic detent
    /// change feel identical.
    private static let drawerSpring = Animation.spring(response: 0.35, dampingFraction: 0.8)
    /// Specifically for the drag-release snap: `.interactiveSpring` stays
    /// responsive to the gesture's exit velocity instead of restarting from
    /// zero velocity like a plain `.spring`, which is what a natural,
    /// non-jittery release feels like.
    private static let dragSnapSpring = Animation.interactiveSpring(response: 0.35, dampingFraction: 0.85)
    /// Retriggered on every `onChanged` update of the handle drag —
    /// `.interactiveSpring` is specifically designed to be re-fired mid-
    /// gesture like this: each call smoothly blends the live height toward
    /// the new target instead of snapping straight to it, which is what
    /// turns raw per-frame finger tracking into the fluid, non-stuttery feel
    /// native sheets have. A plain (non-interactive) spring or no animation
    /// at all is what produced the frame-to-frame catching/jitter.
    private static let liveDragSpring = Animation.interactiveSpring(response: 0.35, dampingFraction: 0.8)
    private static let cameraMoveAnimation = Animation.easeInOut(duration: 0.5)
    /// Above this release velocity (points/sec), a flick jumps exactly one
    /// detent in the swipe direction regardless of how far the finger
    /// actually traveled — a fast, short flick should feel as responsive as
    /// a slow, long drag that happens to cross a whole detent. Applied
    /// identically to upward and downward swipes, and at every starting
    /// detent — 15%→40%, 40%→100%, and back down, all get the same
    /// snappiness rather than favoring one direction.
    private static let flickVelocityThreshold: CGFloat = 350
    /// How much farther a sub-flick-velocity drag is projected to travel
    /// than its raw `predictedEndTranslation` alone — applied to every
    /// direction, not just downward, so a deliberate (not-flicked) drag
    /// only has to cross roughly half the distance to the next detent
    /// before landing there, in either direction.
    private static let dragProjectionMultiplier: CGFloat = 1.6

    // MARK: - Drawer state
    //
    // Deliberately NOT a `.sheet` — a `.sheet` is a modal presentation that
    // covers the whole window, including the tab bar beneath this view. The
    // drawer instead lives inline in this view's own ZStack, so it never
    // extends past the content area the TabView already reserves above its
    // tab bar, which stays fully visible and tappable.
    private enum DrawerDetent { case collapsed, compact, expanded }
    @State private var drawerDetent: DrawerDetent = .collapsed
    @State private var liveDragHeight: CGFloat?
    @State private var dragBaseHeight: CGFloat?

    /// Mirrors the native detent fractions this drawer would use as a real
    /// `.presentationDetents` set (`.fraction(0.15)`, `.fraction(0.4)`,
    /// `.large`) — kept as a plain height-driven inline container rather
    /// than an actual `.sheet` so the tab bar underneath stays visible and
    /// tappable at every detent (a real sheet covers the whole window,
    /// including the tab bar, even at its smallest detent). Resizing is
    /// exclusively via the handle-strip drag gesture below — no custom
    /// scroll-offset tracking or drag-handoff. The inner list/ScrollView is
    /// simply `.scrollDisabled` below `.expanded` (see `isScrollLocked` at
    /// its call site) so a drag anywhere on the drawer moves the drawer
    /// itself rather than fighting the list's own scroll gesture; at
    /// `.expanded` it's unlocked and scrolls natively.
    private func drawerHeight(for detent: DrawerDetent, in proxy: GeometryProxy) -> CGFloat {
        switch detent {
        case .collapsed: return proxy.size.height * 0.15
        case .compact:   return proxy.size.height * 0.4
        case .expanded:  return proxy.size.height
        }
    }

    /// Called once `viewModel.initialRegion` is available (on first load, or
    /// immediately on appear if it already loaded before this view existed).
    private func centerOnInitialRegionIfNeeded() {
        guard let region = viewModel.initialRegion, !hasCenteredOnInitialRegion else { return }
        hasCenteredOnInitialRegion = true
        cameraPosition = .region(region)
        viewModel.updateVisibleItems(region: region)
    }

    /// Called when a drawer row (activity card) is tapped while on the map:
    /// pans + zooms the camera directly onto its coordinate, same as before.
    /// Sets `.postDetail` rather than `.singlePin` — a card tap no longer
    /// surfaces the on-map callout ("pin menu pop-up"), and instead swaps the
    /// drawer to the full `ActivityCarSpotCard` Detail Mode post (see
    /// `drawerContent(in:)`/`postDetailContent(for:)`).
    private func focusMap(on pin: MapActivityPin) {
        withAnimation(Self.drawerSpring) {
            focusState = .postDetail(pin.id)
        }
        let region = MKCoordinateRegion(center: pin.coordinate, latitudinalMeters: 900, longitudinalMeters: 900)
        withAnimation(Self.cameraMoveAnimation) {
            cameraPosition = .region(region)
        }
    }

    /// Tapping a cluster badge: zoom into its area and surface the
    /// horizontal "N activities here" list so the user isn't stuck zooming
    /// repeatedly just to reach one pin inside it.
    private func focusMap(onCluster item: MapItem) {
        guard case let .cluster(clusterID, _, coordinate, pins) = item else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
            focusState = .clusterFiltered(clusterID: clusterID, pinIDs: pins.map { $0.id })
        }
        let region = MKCoordinateRegion(center: coordinate, latitudinalMeters: 1600, longitudinalMeters: 1600)
        withAnimation(Self.cameraMoveAnimation) {
            cameraPosition = .region(region)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                mapLayer
                drawer(in: proxy)
            }
        }
    }

    private var mapLayer: some View {
        ZStack(alignment: .topLeading) {
            Map(position: $cameraPosition) {
                ForEach(viewModel.visibleItems) { item in
                    Annotation("", coordinate: item.coordinate) {
                        mapItemView(for: item)
                    }
                }
            }
            .mapStyle(.standard(emphasis: .muted, pointsOfInterest: .excludingAll))
            .colorScheme(.dark)
            // Data-driven clustering (see `MapActivityViewModel.updateVisibleItems`)
            // replaces MapKit's native `clusteringIdentifier` clustering, which
            // proved unreliable with our custom annotation content — pins would
            // fragment on zoom and never reliably recombine. Recomputing
            // `visibleItems` fresh every time the camera settles guarantees
            // clustering always matches the current viewport.
            .onMapCameraChange(frequency: .onEnd) { context in
                viewModel.updateVisibleItems(region: context.region)
            }
            .onTapGesture {
                // Only reached for taps on empty map space — the pin/cluster
                // `Button`s below are proper SwiftUI descendants of this
                // view, so by SwiftUI's normal gesture-priority rules they
                // already consume a tap at their own location before it
                // reaches this exclusive `.onTapGesture` (this is the same
                // depth-based priority every other tappable-row-inside-a-
                // tappable-container in the app already relies on).
                withAnimation(.easeOut(duration: 0.2)) {
                    focusState = .feed
                }
            }
            .onAppear { centerOnInitialRegionIfNeeded() }
            // Keyed off a plain Bool rather than `.onChange(of:
            // viewModel.initialRegion)` — `MKCoordinateRegion` isn't
            // guaranteed `Equatable` across SDKs, and a Bool flip is all we
            // actually need to detect "it just became available."
            .onChange(of: viewModel.initialRegion == nil) { _, _ in centerOnInitialRegionIfNeeded() }
            .ignoresSafeArea()

            Button {
                showMapSettings = true
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(AppColor.textMain)
                    .frame(width: 34, height: 34)
                    .background(AppColor.surface.opacity(0.95))
                    .clipShape(Circle())
                    .overlay(Circle().stroke(AppColor.border, lineWidth: 1))
            }
            .shadow(color: .black.opacity(0.3), radius: 4, x: 0, y: 2)
            .padding(.top, 8)
            .padding(.leading, 12)
            .popover(isPresented: $showMapSettings, arrowEdge: .top) {
                MapSettingsPanel(
                    locationSharingEnabled: viewModel.locationSharingEnabled,
                    locationPermissionDenied: viewModel.locationPermissionDenied,
                    onToggle: { on in Task { await viewModel.toggleLocationSharing(on) } }
                )
                .presentationCompactAdaptation(.popover)
            }

            // No on-map callout/popup for a single-pin tap — `mapItemView`'s
            // Button sets `focusState = .singlePin(id)` directly, and the
            // `onChange(of: focusState)` below raises the drawer straight to
            // `.compact` (40%) as the only surface for that selection.
            // Cluster taps work the same way, just to `.expanded` instead
            // (see `drawerPins`/`isDrawerBackButtonActive`).
        }
        .onChange(of: focusState) { _, newValue in
            // Every focus transition now drives the detent directly and
            // deterministically, rather than only nudging up from
            // `.collapsed` — a single pin (or a card tap into post detail)
            // always lands at 40%, a cluster always snaps straight to full
            // screen, and returning to the feed always collapses. Doing this
            // unconditionally (not just "if collapsed") is what makes
            // e.g. tapping a second pin while already at 40% stay locked at
            // 40% instead of drifting, and a cluster tap while some other
            // pin's card is open jump straight to full screen instead of
            // stopping at 40% first.
            switch newValue {
            case .singlePin(let id):
                scrollToPinID = id
                withAnimation(Self.drawerSpring) { drawerDetent = .compact }
            case .postDetail:
                withAnimation(Self.drawerSpring) { drawerDetent = .compact }
            case .clusterFiltered:
                withAnimation(Self.drawerSpring) { drawerDetent = .expanded }
            case .feed:
                withAnimation(Self.drawerSpring) { drawerDetent = .collapsed }
            }
        }
    }

    // `Button` rather than `.onTapGesture` here deliberately — annotation
    // content sits inside MapKit's own view hierarchy, which adds its own
    // pan/tap `UIGestureRecognizer`s underneath. A bare `.onTapGesture`
    // (backed by a plain `UITapGestureRecognizer`) can lose the gesture-arena
    // race against those, especially right after a programmatic camera move
    // like `focusMap` triggers — which is what read as "intermittently
    // unclickable until a hard reload." `Button`'s `UIControl`-based touch
    // handling resolves against UIKit's recognizers more reliably.
    // `.frame(width: 66, height: 66)` + `.contentShape(Rectangle())` are
    // applied directly to the `Button` itself, after the label, rather than
    // to the label's own content — that pins the hit-testing geometry
    // MapKit registers for this annotation to one fixed rectangle. 66pt
    // (not 44) specifically to cover the *selected* pin's full visual
    // extent — 50pt circle + 14pt glow ring on each side — so the hit box
    // never shrinks smaller than what's actually on screen; a tap anywhere
    // in that box resolves as one definitive tap regardless of `isSelected`.
    @ViewBuilder
    private func mapItemView(for item: MapItem) -> some View {
        switch item {
        case .single(let pin):
            let isSelected = pin.id == selectedPinID
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    focusState = isSelected ? .feed : .singlePin(pin.id)
                }
            } label: {
                ActivityMapPin(pin: pin, isSelected: isSelected)
            }
            .buttonStyle(.plain)
            .frame(width: 66, height: 66)
            .contentShape(Rectangle())
            .allowsHitTesting(true)
            // `.highPriorityGesture(TapGesture().onChanged { ... })` isn't
            // usable here — `TapGesture`'s `Value` is `Void` and it has no
            // "changing" phase to observe, only `onEnded`, so `.onChanged`
            // on a `TapGesture` never fires. `.zIndex` is the actual lever:
            // raising the *selected* pin above its neighbors so it's the
            // topmost view at any point where its (larger, 66pt) hit box
            // overlaps a neighboring pin's. Note this only reorders SwiftUI
            // content within a single parent; if MapKit hosts each
            // `Annotation` as its own independent overlay rather than true
            // ZStack siblings, this has no effect on hit-testing there — it
            // costs nothing to include either way.
            .zIndex(isSelected ? 100 : 0)
        case .cluster(_, let count, _, _):
            Button {
                focusMap(onCluster: item)
            } label: {
                ClusterBadge(count: count)
            }
            .buttonStyle(.plain)
            .frame(width: 66, height: 66)
            .contentShape(Rectangle())
            .allowsHitTesting(true)
        }
    }

    @ViewBuilder
    private func drawer(in proxy: GeometryProxy) -> some View {
        let collapsedHeight = drawerHeight(for: .collapsed, in: proxy)
        let compactHeight = drawerHeight(for: .compact, in: proxy)
        let expandedHeight = drawerHeight(for: .expanded, in: proxy)
        let restingHeight = drawerHeight(for: drawerDetent, in: proxy)
        let height = liveDragHeight ?? restingHeight

        VStack(spacing: 0) {
            // The drag gesture lives on this handle strip alone, not the
            // whole card — attaching it to the full drawer (including the
            // scrollable activity list below) made the two gesture
            // recognizers fight each other, which is what read as "laggy"
            // when dragging from inside the list.
            Capsule()
                .fill(AppColor.textFaint.opacity(0.5))
                .frame(width: 36, height: 5)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 1)
                        // Every update is wrapped in `Self.liveDragSpring`
                        // (retriggerable `.interactiveSpring`) rather than
                        // set bare — that's what smooths out the per-frame
                        // stutter between detents instead of the height
                        // jumping straight to each new finger position.
                        .onChanged { value in
                            let base = dragBaseHeight ?? restingHeight
                            dragBaseHeight = base
                            let target = min(max(base - value.translation.height, collapsedHeight), expandedHeight)
                            withAnimation(Self.liveDragSpring) {
                                liveDragHeight = target
                            }
                        }
                        .onEnded { value in
                            // All threshold/snapping logic lives here, and
                            // every state mutation for the release — clearing
                            // the live-drag offset AND committing the new
                            // detent — happens inside the SAME `withAnimation`
                            // transaction. Previously the offset reset was
                            // applied outside the animation block, so it
                            // jumped instantly while the detent change
                            // animated separately: two different rates of
                            // change to the same rendered height in one
                            // update, which is what read as jitter.
                            let base = dragBaseHeight ?? restingHeight
                            let candidates: [(DrawerDetent, CGFloat)] = [
                                (.collapsed, collapsedHeight), (.compact, compactHeight), (.expanded, expandedHeight)
                            ]

                            let nearest: DrawerDetent
                            // A fast flick — either direction, from any
                            // starting detent — jumps exactly one detent in
                            // the swipe direction regardless of how short the
                            // drag was. Negative `velocity.height` means the
                            // finger moved up, which grows the drawer, so
                            // that maps to the next *larger* detent.
                            if abs(value.velocity.height) > Self.flickVelocityThreshold,
                               let currentIndex = candidates.firstIndex(where: { $0.0 == drawerDetent }) {
                                let direction = value.velocity.height < 0 ? 1 : -1
                                let targetIndex = min(max(currentIndex + direction, 0), candidates.count - 1)
                                nearest = candidates[targetIndex].0
                            } else {
                                // Slower releases still snap from the
                                // gesture's *projected* end height
                                // (`predictedEndTranslation`, which factors
                                // in exit velocity), amplified by
                                // `dragProjectionMultiplier` in either
                                // direction — without it, a deliberate
                                // (not-flicked) drag needed the finger to
                                // travel most of the way to the next detent
                                // before the projected point crossed the
                                // halfway threshold, which is what read as
                                // "heavy."
                                let predictedTranslation = value.predictedEndTranslation.height * Self.dragProjectionMultiplier
                                let projected = min(max(base - predictedTranslation, collapsedHeight), expandedHeight)
                                nearest = candidates.min { abs($0.1 - projected) < abs($1.1 - projected) }!.0
                            }

                            withAnimation(Self.dragSnapSpring) {
                                drawerDetent = nearest
                                liveDragHeight = nil
                                dragBaseHeight = nil
                            }
                        }
                )

            drawerContent
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(AppColor.background)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20))
        .overlay(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: 20, topTrailingRadius: 20)
                .stroke(AppColor.border, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.35), radius: 16, x: 0, y: -4)
    }

    /// What sits below the drag handle: the normal activity list/cluster
    /// filter, or — for `.postDetail` — the tapped pin's full post, reusing
    /// `ActivityCarSpotCard`'s Detail Mode (same layout Garage's spot detail
    /// uses) rather than the plain drawer list.
    @ViewBuilder
    private var drawerContent: some View {
        if case .postDetail(let id) = focusState, let pin = viewModel.pins.first(where: { $0.id == id }) {
            postDetailContent(for: pin)
        } else {
            ActivityDrawerView(
                pins: drawerPins,
                highlightedPinIDs: drawerHighlightedPinIDs,
                isFilterActive: isDrawerBackButtonActive,
                onBack: { withAnimation(Self.drawerSpring) { focusState = .feed } },
                scrollToPinID: $scrollToPinID,
                onSelectPin: focusMap,
                isScrollLocked: drawerDetent != .expanded
            )
        }
    }

    private func postDetailContent(for pin: MapActivityPin) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(Self.drawerSpring) { focusState = .feed }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.headline)
                    .foregroundColor(AppColor.textMain)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 12)
            .padding(.bottom, 4)

            ScrollView {
                ActivityCarSpotCard(
                    spot: pin.spotActivity,
                    likeCount: pin.likeSummary.count,
                    isLiked: pin.likeSummary.likedByMe,
                    commentCount: pin.commentCount,
                    onToggleLike: { Task { await viewModel.toggleLike(spotID: pin.spotActivity.spotID) } },
                    onCommentCountChange: { viewModel.setCommentCount(activityID: pin.spotActivity.id, count: $0) },
                    isDetailView: true
                )
                .padding(.bottom, 24)
            }
            .scrollDisabled(drawerDetent != .expanded)
        }
        .background(AppColor.background)
    }
}

// MARK: - Map settings popover

private struct MapSettingsPanel: View {
    let locationSharingEnabled: Bool
    let locationPermissionDenied: Bool
    let onToggle: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text("Share my location")
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(AppColor.textMain)
                Spacer()
                Toggle("", isOn: Binding(get: { locationSharingEnabled }, set: onToggle))
                    .labelsHidden()
                    .tint(AppColor.teal)
            }

            if locationPermissionDenied {
                Text("Location access denied. Enable it in Settings → Privacy → Location Services so your spots can appear on friends' maps.")
                    .font(.caption)
                    .foregroundColor(AppColor.textFaint)
            }
        }
        .padding(14)
        .frame(width: 260)
    }
}

// MARK: - Cluster badge

private struct ClusterBadge: View {
    let count: Int

    var body: some View {
        ZStack {
            Circle()
                .fill(AppColor.surface.opacity(0.95))
                .frame(width: 38, height: 38)
                .overlay(Circle().stroke(AppColor.teal, lineWidth: 2))
            Text("\(count)")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(AppColor.textMain)
        }
        .shadow(color: .black.opacity(0.3), radius: 4, x: 0, y: 2)
    }
}

// MARK: - Pin SwiftUI view

private struct ActivityMapPin: View {
    let pin: MapActivityPin
    let isSelected: Bool

    private var circleSize: CGFloat { isSelected ? 50 : 44 }
    private var strokeColor: Color { isSelected ? AppColor.teal : Color.white.opacity(0.9) }

    var body: some View {
        VStack(spacing: -2) {
            ZStack(alignment: .bottomTrailing) {
                if isSelected {
                    Circle()
                        .fill(AppColor.teal.opacity(0.22))
                        .frame(width: circleSize + 14, height: circleSize + 14)
                }
                Circle()
                    .fill(AppColor.surface)
                    .frame(width: circleSize, height: circleSize)
                    .overlay(Circle().stroke(strokeColor, lineWidth: isSelected ? 2.5 : 2))
                    .overlay {
                        SwiftUI.Group {
                            if let urlStr = pin.avatarURL,
                               let url = URL(string: urlStr)?.supabaseThumbnail(width: Int(circleSize), height: Int(circleSize)) {
                                LazyImage(url: url) { state in
                                    if let img = state.image {
                                        img.resizable().scaledToFill()
                                    } else {
                                        initialsView
                                    }
                                }
                                .processors([ImageProcessors.Resize(size: CGSize(width: circleSize, height: circleSize))])
                                .frame(width: circleSize - 4, height: circleSize - 4)
                                .clipShape(Circle())
                            } else {
                                initialsView
                            }
                        }
                    }
                ZStack {
                    Circle()
                        .fill(pin.activityType.mapBadgeColor)
                        .frame(width: 18, height: 18)
                        .overlay(Circle().stroke(AppColor.background, lineWidth: 1.5))
                    Image(systemName: pin.activityType.mapBadgeIcon)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundColor(.white)
                }
                .offset(x: 4, y: 4)
            }
            TriangleTail()
                .fill(strokeColor)
                .frame(width: 10, height: 7)
        }
        .shadow(
            color: isSelected ? AppColor.teal.opacity(0.45) : Color.black.opacity(0.3),
            radius: isSelected ? 10 : 4,
            x: 0, y: 2
        )
        // No `.animation()` on this view itself — an implicit animation
        // here re-triggers a layout pass on every `isSelected` flip *inside*
        // the same view MapKit is currently hit-testing against, which is
        // what made a tap need to land twice: the first tap's state change
        // kicked off this view's own re-layout/re-render before the touch
        // had fully resolved, so the annotation's UIKit-hosted geometry was
        // still settling when the second (or a third) tap arrived. The pin
        // is now static — `isSelected`'s visual changes (circle size, glow,
        // stroke) apply instantly, and any animation is driven from the
        // *outside* by the `Button` action's own `withAnimation` in
        // `mapItemView`, which affects `focusState`/the drawer, not this
        // view's internal layout.
    }

    /// Up to two letters ("Priya Nair" → "PN") — matches the standard
    /// two-initial badge convention used elsewhere in the app (see
    /// `ActivityCarSpotCard.initials`) rather than a single-letter fallback.
    private var initials: String {
        let letters = pin.actorName.split(separator: " ").prefix(2).compactMap(\.first)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    private var initialsView: some View {
        Circle()
            .fill(AppColor.raised)
            .overlay(
                Text(initials)
                    .font(.system(size: circleSize * 0.32, weight: .semibold))
                    .foregroundColor(AppColor.textMuted)
            )
            .frame(width: circleSize - 4, height: circleSize - 4)
    }
}

// MARK: - Shapes & extensions

private struct TriangleTail: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.closeSubpath()
        return p
    }
}

private extension ActivityType {
    var mapBadgeIcon: String {
        switch self {
        case .carSpotted:     return "camera.fill"
        case .driveLogged:    return "road.lanes"
        case .carAdded:       return "car.side.fill"
        case .modificationAdded: return "wrench.and.screwdriver.fill"
        case .friendAccepted: return "person.2.fill"
        case .gameWon:        return "flag.checkered"
        case .gameProgress:   return "flag.fill"
        }
    }

    var mapBadgeColor: Color {
        switch self {
        case .carSpotted:     return AppColor.teal
        case .driveLogged:    return AppColor.amber
        case .carAdded:       return AppColor.garageBlue
        case .modificationAdded: return AppColor.garageBlue
        case .friendAccepted: return AppColor.teal
        case .gameWon:        return AppColor.brakeOrange
        case .gameProgress:   return AppColor.brakeOrange
        }
    }
}
