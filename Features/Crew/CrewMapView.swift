import SwiftUI
import MapKit
import NukeUI
import Nuke
import UIKit

// MARK: - Host view

struct CrewMapView: View {
    @ObservedObject var viewModel: MapActivityViewModel
    @EnvironmentObject private var router: AppRouter
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var hasCenteredOnInitialRegion = false
    @State private var showMapSettings = false
    /// One-shot override consulted by `onChange(of: focusState)` the next
    /// time it fires, then cleared — lets a specific transition (the
    /// postDetail back button) land on a detent other than that focus
    /// state's normal default, without racing `onChange`'s own assignment
    /// (which runs *after* this closure, so setting `drawerDetent` directly
    /// alongside `focusState` in the same action would just get clobbered).
    @State private var pendingDetentOverride: DrawerDetent?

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
        // pin order). Full metadata is fetched on demand by
        // `focusMap(onCluster:)` into `viewModel.clusterDetailPins` — a pin
        // whose fetch hasn't completed yet simply drops out via
        // `compactMap` until it lands.
        return pinIDs.compactMap { id in viewModel.clusterDetailPins[id] }
    }

    /// True whenever the drawer should show a back button instead of the
    /// plain "Activity" title — a single-pin or cluster filter, or a
    /// card-tap-initiated post detail wireframe (see `focusMap(on:)`).
    private var isDrawerBackButtonActive: Bool {
        switch focusState {
        case .singlePin, .clusterFiltered, .postDetail: return true
        case .feed: return false
        }
    }

    /// What the drawer's list shows: everything; just the tapped pin's card
    /// for `.singlePin` (fetched on demand, same as a cluster — see
    /// `focusMap(onSingle:)`); just one cluster's members for
    /// `.clusterFiltered`; or, for `.postDetail`, just the tapped pin as a
    /// stand-in until the real detail view replaces this list entirely in a
    /// later phase.
    private var drawerPins: [MapActivityPin] {
        switch focusState {
        case .singlePin(let id): return viewModel.clusterDetailPins[id].map { [$0] } ?? []
        case .clusterFiltered: return selectedClusterPins
        case .postDetail(let id): return viewModel.pin(for: id).map { [$0] } ?? []
        case .feed: return viewModel.feedActivities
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
    // dampingFraction 0.78 (down from 0.8/0.85) across all three drawer
    // springs — matches Find My's crisp, slightly bouncier detent-snap feel
    // rather than the heavier, more damped motion 0.85 produced.
    private static let drawerSpring = Animation.spring(response: 0.35, dampingFraction: 0.78)
    /// Specifically for the drag-release snap: `.interactiveSpring` stays
    /// responsive to the gesture's exit velocity instead of restarting from
    /// zero velocity like a plain `.spring`, which is what a natural,
    /// non-jittery release feels like.
    private static let dragSnapSpring = Animation.interactiveSpring(response: 0.35, dampingFraction: 0.78)
    /// Retriggered on every `onChanged` update of the handle drag —
    /// `.interactiveSpring` is specifically designed to be re-fired mid-
    /// gesture like this: each call smoothly blends the live height toward
    /// the new target instead of snapping straight to it, which is what
    /// turns raw per-frame finger tracking into the fluid, non-stuttery feel
    /// native sheets have. A plain (non-interactive) spring or no animation
    /// at all is what produced the frame-to-frame catching/jitter.
    private static let liveDragSpring = Animation.interactiveSpring(response: 0.35, dampingFraction: 0.78)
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
    //
    // `.postDetail60` is reachable only programmatically (see
    // `onChange(of: focusState)`'s `.postDetail` case) and only becomes a
    // manual-drag snap target while `focusState` actually is `.postDetail`
    // (see the candidate list built in `drawer(in:)`'s release handler) — a
    // user just browsing clusters/pins can drag *through* 60% but never
    // snaps there, keeping the detent exclusive to the post-detail view.
    private enum DrawerDetent { case collapsed, compact, postDetail60, expanded }
    // Defaults to `.compact` (40%), not `.collapsed` — the map now opens
    // with the activity list already partially visible.
    @State private var drawerDetent: DrawerDetent = .compact
    @State private var liveDragHeight: CGFloat?
    @State private var dragBaseHeight: CGFloat?

    private static let collapsedDetentFraction: CGFloat = 0.15
    private static let compactDetentFraction: CGFloat = 0.4
    private static let postDetailDetentFraction: CGFloat = 0.6

    /// Mirrors the native detent fractions this drawer would use as a real
    /// `.presentationDetents` set (`.fraction(0.15)`, `.fraction(0.4)`,
    /// `.fraction(0.6)`, `.large`) — kept as a plain height-driven inline
    /// container rather than an actual `.sheet` so the tab bar underneath
    /// stays visible and tappable at every detent (a real sheet covers the
    /// whole window, including the tab bar, even at its smallest detent).
    /// Resizing is exclusively via the handle-strip drag gesture below — no
    /// custom scroll-offset tracking or drag-handoff. The inner list/
    /// ScrollView is simply `.scrollDisabled` at `.collapsed` (see
    /// `isScrollLocked` at its call site) so a drag anywhere on the drawer
    /// moves the drawer itself rather than fighting the list's own scroll
    /// gesture there; at every taller detent it's unlocked and scrolls
    /// natively.
    private func drawerHeight(for detent: DrawerDetent, in proxy: GeometryProxy) -> CGFloat {
        switch detent {
        case .collapsed:    return proxy.size.height * Self.collapsedDetentFraction
        case .compact:      return proxy.size.height * Self.compactDetentFraction
        case .postDetail60: return proxy.size.height * Self.postDetailDetentFraction
        case .expanded:     return proxy.size.height
        }
    }

    /// Wraps every non-drag-driven detent change with the same spring and a
    /// `.medium` impact, so `onChange(of: focusState)`'s cases (and the
    /// postDetail-back override) can't drift out of sync on either. No-ops
    /// if the target is already current, so e.g. re-tapping an
    /// already-selected pin's already-compact detent doesn't buzz for
    /// nothing. The drag-release snap has its own inline haptic instead of
    /// this helper — it mutates `liveDragHeight`/`dragBaseHeight` atomically
    /// alongside `drawerDetent`, which this single-detent helper doesn't do.
    private func setDrawerDetent(_ target: DrawerDetent, animation: Animation = Self.drawerSpring) {
        guard target != drawerDetent else { return }
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(animation) { drawerDetent = target }
    }

    /// Called once `viewModel.initialRegion` is available (on first load, or
    /// immediately on appear if it already loaded before this view existed).
    private func centerOnInitialRegionIfNeeded() {
        guard let region = viewModel.initialRegion, !hasCenteredOnInitialRegion else { return }
        hasCenteredOnInitialRegion = true
        cameraPosition = .region(region)
        viewModel.updateVisibleItems(region: region)
    }

    /// Re-tapping the already-selected Map tab icon — see
    /// `RootTabView.selectionBinding` / `AppRouter.mapTabResetTrigger`.
    /// Also drops any pin/cluster/post focus back to the plain feed view,
    /// same as any other fresh camera move onto a point that isn't a pin.
    private func centerOnUserLocation() async {
        let region = await viewModel.regionForCurrentLocation()
        withAnimation(Self.cameraMoveAnimation) {
            focusState = .feed
            cameraPosition = .region(region)
        }
        viewModel.updateVisibleItems(region: region)
    }


    /// Shifts a region's *center* south of `coordinate` (never the point
    /// itself) so `coordinate` renders in the vertical middle of the map's
    /// still-visible top portion — not the true center of the full screen,
    /// which the drawer is about to cover — once `drawerFraction` of the
    /// screen's bottom is taken up by the drawer. Moving the *center* south
    /// is what pushes `coordinate` up on-screen; the offset is half of
    /// `drawerFraction`'s share of the span because the target should land
    /// in the middle of the remaining (1 - drawerFraction) visible strip,
    /// not pinned to its very top edge.
    private static func paddedCameraRegion(
        centeredOn coordinate: CLLocationCoordinate2D,
        metersSpan: CLLocationDistance,
        drawerFraction: CGFloat
    ) -> MKCoordinateRegion {
        let base = MKCoordinateRegion(center: coordinate, latitudinalMeters: metersSpan, longitudinalMeters: metersSpan)
        let latitudeOffset = base.span.latitudeDelta * Double(drawerFraction) / 2
        let shiftedCenter = CLLocationCoordinate2D(
            latitude: coordinate.latitude - latitudeOffset,
            longitude: coordinate.longitude
        )
        return MKCoordinateRegion(center: shiftedCenter, span: base.span)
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
        // `.postDetail` lands the drawer at 60% (see `onChange(of:
        // focusState)`), so the camera pads for that fraction — otherwise
        // the post would center on a point the drawer is about to cover.
        let region = Self.paddedCameraRegion(centeredOn: pin.coordinate, metersSpan: 900, drawerFraction: Self.postDetailDetentFraction)
        withAnimation(Self.cameraMoveAnimation) {
            cameraPosition = .region(region)
        }
    }

    /// Tapping a cluster badge: zoom into its area and surface the
    /// horizontal "N activities here" list so the user isn't stuck zooming
    /// repeatedly just to reach one pin inside it. The cluster's members are
    /// only lightweight `MapPinMarker`s at this point — full card metadata
    /// for them is fetched on demand (see `MapActivityViewModel.
    /// loadClusterDetails(ids:)`), not pre-loaded.
    private func focusMap(onCluster item: MapItem) {
        guard case let .cluster(clusterID, _, coordinate, markers) = item else { return }
        let pinIDs = markers.map { $0.id }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
            focusState = .clusterFiltered(clusterID: clusterID, pinIDs: pinIDs)
        }
        // `.clusterFiltered` lands the drawer at 40% — pad for that fraction
        // so the cluster's center stays visible above it.
        let region = Self.paddedCameraRegion(centeredOn: coordinate, metersSpan: 1600, drawerFraction: Self.compactDetentFraction)
        withAnimation(Self.cameraMoveAnimation) {
            cameraPosition = .region(region)
        }
        Task { await viewModel.loadClusterDetails(ids: pinIDs) }
    }

    /// Tapping an individual (non-cluster) pin: treated the same as a
    /// one-member cluster — filters the drawer down to just this pin's card
    /// instead of scrolling/highlighting it inside the full chronological
    /// feed list (the drawer's `hasMorePages` paging doesn't compose with
    /// "scroll to a row that might not be loaded yet"). Full card metadata is
    /// fetched on demand via the same `loadClusterDetails(ids:)` cluster taps
    /// use, keyed off this one id. Reset back to the full feed via either the
    /// drawer's back button or tapping empty map space (see `handleMapTap`'s
    /// deselect branch).
    private func focusMap(onSingle marker: MapPinMarker) {
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
            focusState = .singlePin(marker.id)
        }
        // `.singlePin` lands the drawer at 40% — pad for that fraction so the
        // pin stays visible above it, same as a cluster tap.
        let region = Self.paddedCameraRegion(centeredOn: marker.coordinate, metersSpan: 1600, drawerFraction: Self.compactDetentFraction)
        withAnimation(Self.cameraMoveAnimation) {
            cameraPosition = .region(region)
        }
        Task { await viewModel.loadClusterDetails(ids: [marker.id]) }
    }

    /// True while the map has nothing meaningful to show yet — either the
    /// initial camera target hasn't resolved (`initialRegion == nil`, the
    /// user's location/bounding-region computation in `load()`) or the
    /// first fetch of pins/feed is still in flight. Drives the top-60%
    /// warmup spinner in `body` below.
    ///
    /// `viewModel.isLoading` alone would also re-trigger this on every
    /// background revalidation — including the one right after a cache hit
    /// (see `MapActivityViewModel.hydrateFromCache()`), blanking the pins it
    /// just painted on frame 1. Once there's already something to show
    /// (`mapMarkers` non-empty), a background reload no longer counts as
    /// "loading" for this spinner's purposes.
    private var isMapLoading: Bool {
        viewModel.initialRegion == nil || (viewModel.isLoading && viewModel.mapMarkers.isEmpty)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                mapLayer
                drawer(in: proxy)

                if isMapLoading {
                    // Vertically centered within the top 60% of the
                    // screen — the drawer's default `.compact` detent
                    // covers the bottom 40%, so this keeps the spinner
                    // clear of it rather than centering on the whole
                    // screen (which would sit half-hidden behind the
                    // drawer on appear).
                    AppSpinner()
                        .frame(width: proxy.size.width, height: proxy.size.height * 0.6)
                        .position(x: proxy.size.width / 2, y: proxy.size.height * 0.3)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private var mapLayer: some View {
        MapReader { proxy in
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
                // Manual hit-testing via `MapReader`, replacing per-annotation
                // `Button`s. SwiftUI's `Map`/`Annotation` hosts each
                // annotation's content inside MapKit's own view hierarchy,
                // where it has to resolve against `MKMapView`'s own pan/pinch
                // gesture recognizers in the same UIKit gesture arena — a race
                // app code doesn't control. That race is what read as "pins
                // only clickable on a second tap, or right after tapping empty
                // map space first": a tap right after a camera move/animation
                // (or cold, before any other gesture has resolved the arena)
                // could lose to MapKit's still-active recognizers. A single
                // `SpatialTapGesture` on the `Map` itself — with no competing
                // gesture recognizer on the annotations (see `mapItemView`'s
                // `.allowsHitTesting(false)`) — sidesteps that arena entirely;
                // hit-testing against `visibleItems` happens here, in plain
                // Swift, keyed off `proxy.convert`.
                .gesture(
                    SpatialTapGesture()
                        .onEnded { value in
                            handleMapTap(at: value.location, proxy: proxy)
                        }
                )
                .onAppear { centerOnInitialRegionIfNeeded() }
                // Keyed off a plain Bool rather than `.onChange(of:
                // viewModel.initialRegion)` — `MKCoordinateRegion` isn't
                // guaranteed `Equatable` across SDKs, and a Bool flip is all we
                // actually need to detect "it just became available."
                .onChange(of: viewModel.initialRegion == nil) { _, _ in centerOnInitialRegionIfNeeded() }
                .onChange(of: router.mapTabResetTrigger) { _, _ in
                    Task { await centerOnUserLocation() }
                }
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

                // No on-map callout/popup for a single-pin tap — `handleMapTap`
                // routes it through `focusMap(onSingle:)`, which sets
                // `focusState = .singlePin(id)` and fetches that one pin's
                // card on demand (`loadClusterDetails(ids:)`), and the
                // `onChange(of: focusState)` below raises the drawer straight
                // to `.compact` (40%) as the only surface for that selection —
                // the drawer list is filtered down to just this pin (see
                // `drawerPins`), not scrolled within the full feed. Cluster
                // taps work the same way, also landing at `.compact`; only
                // tapping an individual activity card pushes further, to 60%.
            }
            .onChange(of: focusState) { _, newValue in
                // A pending override (currently only set by the postDetail
                // back button) wins over the normal per-case default below,
                // then clears itself — see `pendingDetentOverride`'s doc for
                // why this indirection exists instead of setting
                // `drawerDetent` directly alongside `focusState`.
                if let override = pendingDetentOverride {
                    pendingDetentOverride = nil
                    setDrawerDetent(override)
                    return
                }
                // Every focus transition drives the detent directly and
                // deterministically: a single pin lands at 40%, a card tap
                // into post detail lands at 60%, a cluster filter lands at
                // 40%, and returning to the feed collapses to 15%. Doing
                // this unconditionally (not just "if collapsed") is what
                // makes e.g. tapping a second pin while already at 40% stay
                // locked at 40% instead of drifting, and a cluster tap while
                // some other pin's card is open jump straight back to 40%
                // instead of stopping at 60% first.
                switch newValue {
                case .singlePin:
                    setDrawerDetent(.compact)
                case .postDetail:
                    // The one transition that pushes past 40% — everything
                    // else here (selecting a pin, filtering a cluster) stays
                    // at browsing height, so 60% is reserved for actually
                    // reading a post. See `DrawerDetent.postDetail60`.
                    setDrawerDetent(.postDetail60)
                case .clusterFiltered:
                    setDrawerDetent(.compact)
                case .feed:
                    setDrawerDetent(.collapsed)
                }
            }
        }
    }

    /// Finds the closest `visibleItems` entry within `hitRadius` of a raw tap
    /// point and drives `focusState` exactly like the old per-annotation
    /// `Button`s did — same actions, just triggered from one manual hit-test
    /// instead of per-pin gesture recognizers competing with MapKit's own.
    /// Falls back to `.feed` (deselect) when nothing is hit, matching the old
    /// exclusive `.onTapGesture` behavior for taps on empty map space.
    private func handleMapTap(at point: CGPoint, proxy: MapProxy) {
        // Half of the 66pt frame every pin/cluster annotation renders at
        // (see `mapItemView`) — matches the same tappable extent the old
        // `Button` hit boxes covered.
        let hitRadius: CGFloat = 33

        var closestItem: MapItem?
        var closestDistance = CGFloat.greatestFiniteMagnitude
        for item in viewModel.visibleItems {
            guard let itemPoint = proxy.convert(item.coordinate, to: .local) else { continue }
            let distance = hypot(itemPoint.x - point.x, itemPoint.y - point.y)
            guard distance <= hitRadius, distance < closestDistance else { continue }
            closestDistance = distance
            closestItem = item
        }

        guard let item = closestItem else {
            withAnimation(.easeOut(duration: 0.2)) {
                focusState = .feed
            }
            return
        }

        // `.light` — a tap that actually hit a pin/cluster, not the
        // deselect-on-empty-space fallback above.
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        switch item {
        case .single(let marker):
            let isSelected = marker.id == selectedPinID
            if isSelected {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    focusState = .feed
                }
            } else {
                focusMap(onSingle: marker)
            }
        case .cluster:
            focusMap(onCluster: item)
        }
    }

    /// Tap handling for both cases lives entirely in `handleMapTap` now —
    /// this just renders the visual content. `.allowsHitTesting(false)` is
    /// deliberate: with no `Button`/gesture on the annotation itself, every
    /// touch passes straight through to the underlying `MKMapView`, where the
    /// single `SpatialTapGesture` attached to the `Map` in `mapLayer` is the
    /// only thing resolving taps — see the comment there for why that avoids
    /// the gesture-arena race per-annotation `Button`s used to lose.
    @ViewBuilder
    private func mapItemView(for item: MapItem) -> some View {
        switch item {
        case .single(let marker):
            let isSelected = marker.id == selectedPinID
            ActivityMapPin(pin: marker, isSelected: isSelected)
                .frame(width: 66, height: 66)
                .allowsHitTesting(false)
        case .cluster(_, let count, _, _):
            ClusterBadge(count: count)
                .frame(width: 66, height: 66)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func drawer(in proxy: GeometryProxy) -> some View {
        let collapsedHeight = drawerHeight(for: .collapsed, in: proxy)
        let compactHeight = drawerHeight(for: .compact, in: proxy)
        let postDetailHeight = drawerHeight(for: .postDetail60, in: proxy)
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
                            // `.postDetail60` only joins the snap candidates
                            // while actually viewing a post — otherwise a
                            // normal browsing drag (feed/pin/cluster) could
                            // land on it, which is exactly what "exclusive to
                            // postDetail" rules out. Dragging *through* 60%
                            // while browsing still works fine (the height is
                            // continuous); only the snap target set changes.
                            var candidates: [(DrawerDetent, CGFloat)] = [
                                (.collapsed, collapsedHeight), (.compact, compactHeight), (.expanded, expandedHeight)
                            ]
                            if case .postDetail = focusState {
                                candidates.insert((.postDetail60, postDetailHeight), at: 2)
                            }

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

                            if nearest != drawerDetent {
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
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
        if case .postDetail(let id) = focusState, let pin = viewModel.pin(for: id) {
            postDetailContent(for: pin)
        } else {
            ActivityDrawerView(
                pins: drawerPins,
                highlightedPinIDs: drawerHighlightedPinIDs,
                isFilterActive: isDrawerBackButtonActive,
                onBack: { withAnimation(Self.drawerSpring) { focusState = .feed } },
                onSelectPin: focusMap,
                // Was locked below `.expanded` entirely, but the resize
                // `DragGesture` lives only on the handle strip (see
                // `drawer(in:)`) — the list itself has no competing drag
                // gesture to protect against at 40%/60%. Only `.collapsed`
                // (15%) still needs the lock: the list is barely visible
                // there, so a stray touch is ambiguous between "scroll" and
                // "expand."
                isScrollLocked: drawerDetent == .collapsed,
                // Paging only applies to the unfiltered base feed — a
                // cluster filter's `pins` is a fixed snapshot (see
                // `ActivityDrawerView.hasMorePages`'s doc), so this is `false`
                // whenever `isDrawerBackButtonActive` already is.
                hasMorePages: !isDrawerBackButtonActive && viewModel.hasMorePages,
                isLoadingMore: viewModel.isLoadingMore,
                onLoadMore: { Task { await viewModel.loadMoreMapActivities() } },
                // The base feed's own loading state only applies to the
                // unfiltered `.feed` view — a single-pin/cluster filter's
                // "still fetching" state is `isLoadingClusterDetails`
                // instead (see below), never this. Also true before
                // `hasFetchedOnce` flips — `isLoading` already starts
                // `true` on the view model itself, but folding
                // `!hasFetchedOnce` in here too means this can never read
                // as "not loading" before a fetch has genuinely completed
                // at least once, however that state ever got reached.
                isLoading: !isDrawerBackButtonActive && (viewModel.isLoading || !viewModel.hasFetchedOnce),
                // `isDrawerBackButtonActive` is true for `.singlePin`/
                // `.clusterFiltered` here — `.postDetail` never reaches
                // this branch of `drawerContent`, it renders
                // `postDetailContent` instead.
                isLoadingDetails: isDrawerBackButtonActive && viewModel.isLoadingClusterDetails
            )
        }
    }

    private func postDetailContent(for pin: MapActivityPin) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                // Overrides the generic `.feed`-transition default
                // (`.collapsed`, 15%) with `.compact` (40%) — leaving a post
                // should return to browsing height, not collapse the drawer
                // almost entirely away. See `pendingDetentOverride`.
                pendingDetentOverride = .compact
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
            .scrollDisabled(drawerDetent == .collapsed)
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
                    .tint(AppColor.accentRed)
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
                .overlay(Circle().stroke(AppColor.accentRed, lineWidth: 2))
            Text("\(count)")
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(AppColor.textMain)
        }
        .shadow(color: .black.opacity(0.3), radius: 4, x: 0, y: 2)
    }
}

// MARK: - Pin SwiftUI view

private struct ActivityMapPin: View {
    let pin: MapPinMarker
    let isSelected: Bool

    private var circleSize: CGFloat { isSelected ? 50 : 44 }
    private var strokeColor: Color { isSelected ? AppColor.accentRed : Color.white.opacity(0.9) }

    var body: some View {
        VStack(spacing: -2) {
            // Plain (centered) `ZStack` — the glow ring and the main circle
            // are different diameters, so aligning them by corner (as
            // `.bottomTrailing` used to) offsets the glow up-and-left instead
            // of surrounding the pin evenly. Centering them here makes them
            // concentric; the badge, which does need a corner anchor, gets
            // its own `.overlay(alignment: .bottomTrailing)` on the main
            // circle below instead of sharing this ZStack's alignment.
            ZStack {
                if isSelected {
                    Circle()
                        .fill(AppColor.accentRed.opacity(0.22))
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
                    .overlay(alignment: .bottomTrailing) {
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
            }
            TriangleTail()
                .fill(strokeColor)
                .frame(width: 10, height: 7)
        }
        .shadow(
            color: isSelected ? AppColor.accentRed.opacity(0.45) : Color.black.opacity(0.3),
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

    private var initialsView: some View {
        Circle()
            .fill(AppColor.raised)
            .overlay(
                Text(pin.initials)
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
        case .gameWon:        return "flag.checkered"
        }
    }

    var mapBadgeColor: Color {
        switch self {
        case .carSpotted:     return AppColor.teal
        case .gameWon:        return AppColor.accentRed
        }
    }
}
