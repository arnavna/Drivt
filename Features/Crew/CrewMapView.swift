import SwiftUI
import MapKit
import NukeUI
import Nuke

// MARK: - Host view

struct CrewMapView: View {
    @ObservedObject var viewModel: MapActivityViewModel
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var hasCenteredOnInitialRegion = false
    @State private var selectedPinID: UUID?
    @State private var selectedClusterPins: [MapActivityPin] = []
    @State private var scrollToPinID: UUID?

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

    /// Called when a drawer row is tapped: highlights the pin, scrolls/
    /// expands the drawer to it (via the existing `selectedPinID` watcher),
    /// and pans + zooms the camera directly onto its coordinate.
    private func focusMap(on pin: MapActivityPin) {
        withAnimation(Self.drawerSpring) {
            selectedPinID = pin.id
            selectedClusterPins = []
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
        guard case let .cluster(_, _, coordinate, pins) = item else { return }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
            selectedPinID = nil
            selectedClusterPins = pins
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
                    selectedPinID = nil
                    selectedClusterPins = []
                }
            }
            .onAppear { centerOnInitialRegionIfNeeded() }
            // Keyed off a plain Bool rather than `.onChange(of:
            // viewModel.initialRegion)` — `MKCoordinateRegion` isn't
            // guaranteed `Equatable` across SDKs, and a Bool flip is all we
            // actually need to detect "it just became available."
            .onChange(of: viewModel.initialRegion == nil) { _, _ in centerOnInitialRegionIfNeeded() }
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("Share my location")
                        .font(.caption.weight(.medium))
                        .foregroundColor(AppColor.textMain)
                    Toggle(
                        "",
                        isOn: Binding(
                            get: { viewModel.locationSharingEnabled },
                            set: { on in Task { await viewModel.toggleLocationSharing(on) } }
                        )
                    )
                    .labelsHidden()
                    .tint(AppColor.teal)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(AppColor.surface.opacity(0.95))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(RoundedRectangle(cornerRadius: 10).stroke(AppColor.border, lineWidth: 1))

                if viewModel.locationPermissionDenied {
                    Text("Location access denied. Enable it in Settings → Privacy → Location Services so your spots can appear on friends' maps.")
                        .font(.caption)
                        .foregroundColor(AppColor.textFaint)
                        .padding(10)
                        .background(AppColor.surface.opacity(0.95))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                        .frame(maxWidth: 260)
                }
            }
            .padding(.top, 8)
            .padding(.leading, 12)

            if !selectedClusterPins.isEmpty {
                ClusterListCard(pins: selectedClusterPins) { pinID in
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        selectedPinID = pinID
                        selectedClusterPins = []
                    }
                    scrollToPinID = pinID
                }
                .padding(.top, 64)
                .padding(.leading, 12)
                .transition(.asymmetric(
                    insertion: .opacity.combined(with: .scale(scale: 0.9, anchor: .topLeading)),
                    removal: .opacity
                ))
            } else if let selected = viewModel.pins.first(where: { $0.id == selectedPinID }) {
                ActivityCalloutCard(pin: selected)
                    .padding(.top, 64)
                    .padding(.leading, 12)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.9, anchor: .topLeading)),
                        removal: .opacity
                    ))
            }
        }
        .onChange(of: selectedPinID) { _, newValue in
            guard let newValue else { return }
            scrollToPinID = newValue
            // Bring the drawer up far enough to actually show the row being
            // scrolled to — a collapsed (120pt) drawer would hide it.
            if drawerDetent == .collapsed {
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
                        selectedClusterPins = []
                        selectedPinID = selectedPinID == pin.id ? nil : pin.id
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
                        .onEnded { _ in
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
                            let final = liveDragHeight ?? restingHeight
                            let candidates: [(DrawerDetent, CGFloat)] = [
                                (.collapsed, collapsedHeight), (.medium, mediumHeight), (.expanded, expandedHeight)
                            ]
                            let nearest = candidates.min { abs($0.1 - final) < abs($1.1 - final) }!.0
                            withAnimation(Self.dragSnapSpring) {
                                drawerDetent = nearest
                                liveDragHeight = nil
                                dragBaseHeight = nil
                            }
                        }
                )

            ActivityDrawerView(
                pins: viewModel.pins,
                selectedPinID: selectedPinID,
                scrollToPinID: $scrollToPinID,
                onSelectPin: focusMap
            )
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
                SpotStatsView(
                    rarityTier: pin.rarityTier,
                    productionStartYear: pin.productionStartYear,
                    topSpeedMph: pin.topSpeedMph,
                    layout: (pin.note?.isEmpty == false) ? .inline : .stacked
                )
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

// MARK: - Cluster list card

private struct ClusterListCard: View {
    let pins: [MapActivityPin]
    let onSelect: (UUID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(pins.count) activities here")
                .font(.caption.weight(.semibold))
                .foregroundColor(AppColor.textMuted)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(pins) { pin in
                        Button { onSelect(pin.id) } label: {
                            ClusterListItem(pin: pin)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(AppColor.surface.opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.border, lineWidth: 1))
        .shadow(color: .black.opacity(0.4), radius: 10, x: 0, y: 4)
        .frame(maxWidth: 270)
    }
}

private struct ClusterListItem: View {
    let pin: MapActivityPin

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ZStack(alignment: .bottomTrailing) {
                SwiftUI.Group {
                    if let urlStr = pin.avatarURL,
                       let url = URL(string: urlStr)?.supabaseThumbnail(width: 36, height: 36) {
                        LazyImage(url: url) { state in
                            if let img = state.image {
                                img.resizable().scaledToFill()
                            } else {
                                initialsCircle
                            }
                        }
                        .processors([ImageProcessors.Resize(size: CGSize(width: 36, height: 36))])
                        .animation(.easeInOut(duration: 0.25))
                        .frame(width: 36, height: 36)
                        .clipShape(Circle())
                    } else {
                        initialsCircle
                    }
                }
                ZStack {
                    Circle()
                        .fill(pin.activityType.mapBadgeColor)
                        .frame(width: 14, height: 14)
                        .overlay(Circle().stroke(AppColor.surface, lineWidth: 1))
                    Image(systemName: pin.activityType.mapBadgeIcon)
                        .font(.system(size: 6, weight: .bold))
                        .foregroundColor(.white)
                }
                .offset(x: 3, y: 3)
            }
            .frame(width: 36, height: 36)

            Text(pin.actorName)
                .font(.caption2.weight(.semibold))
                .foregroundColor(AppColor.textMain)
                .lineLimit(1)
                .frame(width: 68, alignment: .leading)

            Text(pin.activityDescription)
                .font(.caption2)
                .foregroundColor(AppColor.textMuted)
                .lineLimit(1)
                .frame(width: 68, alignment: .leading)

            Text(pin.timeAgo)
                .font(.caption2)
                .foregroundColor(AppColor.textFaint)
                .frame(width: 68, alignment: .leading)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(AppColor.raised))
        .frame(width: 84)
    }

    private var initialsCircle: some View {
        Circle()
            .fill(AppColor.raised)
            .frame(width: 36, height: 36)
            .overlay(
                Text(String(pin.actorName.prefix(1)).uppercased())
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(AppColor.textMuted)
            )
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
