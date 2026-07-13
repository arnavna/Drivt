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
    private static let cameraMoveAnimation = Animation.easeInOut(duration: 0.5)

    // MARK: - Drawer state
    //
    // Deliberately NOT a `.sheet` — a `.sheet` is a modal presentation that
    // covers the whole window, including the tab bar beneath this view. The
    // drawer instead lives inline in this view's own ZStack, so it never
    // extends past the content area the TabView already reserves above its
    // tab bar, which stays fully visible and tappable.
    private enum DrawerDetent { case collapsed, medium, expanded }
    @State private var drawerDetent: DrawerDetent = .collapsed
    @State private var liveDragHeight: CGFloat?
    @State private var dragBaseHeight: CGFloat?

    private func drawerHeight(for detent: DrawerDetent, in proxy: GeometryProxy) -> CGFloat {
        switch detent {
        case .collapsed: return 120
        case .medium:    return proxy.size.height * 0.45
        case .expanded:  return proxy.size.height * 0.88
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
                // Only reached for taps on empty map space — pin/cluster
                // content below has its own `.onTapGesture` that consumes
                // the tap first.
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

            // Cluster taps no longer surface a popup here — the drawer
            // itself becomes the cluster's filtered activity list instead
            // (see `drawerPins`/`isDrawerBackButtonActive`).
            if case .singlePin = focusState, let selected = viewModel.pins.first(where: { $0.id == selectedPinID }) {
                ActivityCalloutCard(pin: selected)
                    .padding(.top, 64)
                    .padding(.leading, 12)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.9, anchor: .topLeading)),
                        removal: .opacity
                    ))
            }
        }
        .onChange(of: focusState) { _, newValue in
            switch newValue {
            case .singlePin(let id):
                scrollToPinID = id
            case .feed, .clusterFiltered, .postDetail:
                break
            }
            // Bring the drawer up far enough to actually show the focused
            // content — a collapsed (120pt) drawer would hide it.
            if drawerDetent == .collapsed, newValue != .feed {
                withAnimation(Self.drawerSpring) {
                    drawerDetent = .medium
                }
            }
        }
    }

    @ViewBuilder
    private func mapItemView(for item: MapItem) -> some View {
        switch item {
        case .single(let pin):
            ActivityMapPin(pin: pin, isSelected: pin.id == selectedPinID)
                .onTapGesture {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        focusState = (selectedPinID == pin.id) ? .feed : .singlePin(pin.id)
                    }
                }
        case .cluster(_, let count, _, _):
            ClusterBadge(count: count)
                .onTapGesture { focusMap(onCluster: item) }
        }
    }

    @ViewBuilder
    private func drawer(in proxy: GeometryProxy) -> some View {
        let collapsedHeight = drawerHeight(for: .collapsed, in: proxy)
        let mediumHeight = drawerHeight(for: .medium, in: proxy)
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
                        // Raw offset tracking only — no threshold/snapping
                        // decisions here. Snapping mid-drag (even just
                        // computing "nearest detent" every frame) is what
                        // caused the jitter: it fought the final `onEnded`
                        // snap for the same state on every touch update.
                        .onChanged { value in
                            let base = dragBaseHeight ?? restingHeight
                            dragBaseHeight = base
                            liveDragHeight = min(max(base - value.translation.height, collapsedHeight), expandedHeight)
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
                            //
                            // Snap target is picked from the gesture's
                            // *projected* end height (`predictedEndTranslation`,
                            // which factors in release velocity), not the
                            // raw height at the moment of lift-off — this is
                            // what native sheets and Find My's activity card
                            // use to let a quick flick jump a full detent even
                            // over a short drag distance, while a slow drag
                            // still lands on whichever detent it's nearest to.
                            let base = dragBaseHeight ?? restingHeight
                            let projected = min(max(base - value.predictedEndTranslation.height, collapsedHeight), expandedHeight)
                            let candidates: [(DrawerDetent, CGFloat)] = [
                                (.collapsed, collapsedHeight), (.medium, mediumHeight), (.expanded, expandedHeight)
                            ]
                            let nearest = candidates.min { abs($0.1 - projected) < abs($1.1 - projected) }!.0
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
                onSelectPin: focusMap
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
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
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
                                .animation(.easeInOut(duration: 0.25))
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
        .animation(.spring(response: 0.25), value: isSelected)
    }

    private var initialsView: some View {
        Circle()
            .fill(AppColor.raised)
            .overlay(
                Text(String(pin.actorName.prefix(1)).uppercased())
                    .font(.system(size: circleSize * 0.32, weight: .semibold))
                    .foregroundColor(AppColor.textMuted)
            )
            .frame(width: circleSize - 4, height: circleSize - 4)
    }
}

// MARK: - Callout card

private struct ActivityCalloutCard: View {
    let pin: MapActivityPin

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(pin.actorName)
                    .font(.subheadline.bold())
                    .foregroundColor(AppColor.textMain)
                    .lineLimit(1)
                Text(pin.activityType.mapTypeLabel)
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(pin.activityType.mapBadgeColor)
                Text(pin.activityDescription)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(AppColor.textMain)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(pin.timeAgo)
                        .font(.caption)
                        .foregroundColor(AppColor.textFaint)
                    if let loc = pin.locationLabel {
                        Text("·").font(.caption).foregroundColor(AppColor.textFaint)
                        HStack(spacing: 2) {
                            Image(systemName: "mappin").font(.system(size: 8))
                            Text(loc).font(.caption).lineLimit(1)
                        }
                        .foregroundColor(AppColor.teal)
                    }
                }
            }
            if let urlStr = pin.imageURL,
               let url = URL(string: urlStr)?.supabaseThumbnail(width: 62, height: 62) {
                LazyImage(url: url) { state in
                    if let img = state.image {
                        img.resizable().scaledToFill()
                    } else {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(AppColor.raised)
                            .overlay(Image(systemName: "photo").font(.caption).foregroundColor(AppColor.textFaint))
                    }
                }
                .processors([ImageProcessors.Resize(size: CGSize(width: 62, height: 62))])
                .animation(.easeInOut(duration: 0.25))
                .frame(width: 62, height: 62)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12).fill(AppColor.surface.opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 10, x: 0, y: 4)
        .frame(maxWidth: 270)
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
    var mapTypeLabel: String {
        switch self {
        case .carSpotted:     return "Spotted a car"
        case .driveLogged:    return "Logged a drive"
        case .carAdded:       return "Added to garage"
        case .modificationAdded: return "Added a modification"
        case .friendAccepted: return "New friend"
        case .gameWon:        return "Won a challenge"
        case .gameProgress:   return "Challenge update"
        }
    }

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
