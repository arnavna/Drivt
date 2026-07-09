import SwiftUI
import MapKit

// MARK: - Annotation model

private final class ActivityAnnotation: NSObject, MKAnnotation {
    let pin: MapActivityPin
    var coordinate: CLLocationCoordinate2D { pin.coordinate }
    var title: String? { nil }
    init(_ pin: MapActivityPin) { self.pin = pin }
}

// MARK: - Annotation view (hosts ActivityMapPin via UIHostingController)

private final class ActivityAnnotationView: MKAnnotationView {
    static let reuseID = "ActivityPin"
    private var hostingController: UIHostingController<ActivityMapPin>?

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        clusteringIdentifier = "activityPin"
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(pin: MapActivityPin, isSelected: Bool) {
        let rootView = ActivityMapPin(pin: pin, isSelected: isSelected)
        let pinSize: CGSize = isSelected
            ? CGSize(width: 68, height: 72)
            : CGSize(width: 52, height: 56)

        if let hc = hostingController {
            hc.rootView = rootView
            hc.view.frame = CGRect(origin: .zero, size: pinSize)
        } else {
            let hc = UIHostingController(rootView: rootView)
            hc.overrideUserInterfaceStyle = .dark
            hc.view.backgroundColor = .clear
            hc.view.isOpaque = false
            hc.view.clipsToBounds = false
            hc.view.frame = CGRect(origin: .zero, size: pinSize)
            addSubview(hc.view)
            hostingController = hc
        }

        frame.size = pinSize
        centerOffset = CGPoint(x: 0, y: -(pinSize.height / 2))
    }
}

// MARK: - Cluster view

private final class ClusterAnnotationView: MKAnnotationView {
    private let label = UILabel()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        let size: CGFloat = 38
        frame = CGRect(origin: .zero, size: CGSize(width: size, height: size))
        centerOffset = CGPoint(x: 0, y: -(size / 2))
        backgroundColor = UIColor(AppColor.surface).withAlphaComponent(0.95)
        layer.cornerRadius = size / 2
        layer.borderWidth = 2
        layer.borderColor = UIColor(AppColor.teal).cgColor
        clipsToBounds = true
        label.frame = bounds
        label.textAlignment = .center
        label.font = .systemFont(ofSize: 13, weight: .bold)
        label.textColor = UIColor(AppColor.textMain)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(count: Int) { label.text = "\(count)" }
}

// MARK: - Focus request (drawer tap → map pan/zoom)

/// A single "zoom to this coordinate" request. Carries its own `token` so two
/// taps on the *same* pin back-to-back still compare as distinct requests —
/// comparing by pin ID alone would silently no-op the second tap.
private struct MapFocusTarget: Equatable {
    let coordinate: CLLocationCoordinate2D
    let token: UUID

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.token == rhs.token }
}

// MARK: - UIViewRepresentable bridge

private struct ActivityMapRepresentable: UIViewRepresentable {
    let pins: [MapActivityPin]
    /// Bounding region around the pins (or user-location fallback), computed
    /// by `MapActivityViewModel`. Nil until that computation finishes, at
    /// which point the coordinator applies it exactly once.
    let initialRegion: MKCoordinateRegion?
    /// Set whenever the drawer requests a pan/zoom to a specific pin.
    let focusTarget: MapFocusTarget?
    @Binding var selectedPinID: UUID?
    @Binding var selectedClusterPins: [MapActivityPin]

    func makeCoordinator() -> Coordinator { Coordinator(selectedPinID: $selectedPinID, selectedClusterPins: $selectedClusterPins) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.overrideUserInterfaceStyle = .dark
        map.preferredConfiguration = MKStandardMapConfiguration(emphasisStyle: .muted)
        map.region = initialRegion ?? MapActivityViewModel.fallbackRegion
        map.showsUserLocation = false
        map.register(ActivityAnnotationView.self,
                     forAnnotationViewWithReuseIdentifier: ActivityAnnotationView.reuseID)
        map.register(ClusterAnnotationView.self,
                     forAnnotationViewWithReuseIdentifier: MKMapViewDefaultClusterAnnotationViewReuseIdentifier)
        let tap = UITapGestureRecognizer(target: context.coordinator,
                                        action: #selector(Coordinator.handleMapTap(_:)))
        tap.delegate = context.coordinator
        map.addGestureRecognizer(tap)
        if let initialRegion {
            context.coordinator.hasAppliedInitialRegion = true
            map.setRegion(initialRegion, animated: false)
        }
        return map
    }

    func updateUIView(_ mapView: MKMapView, context: Context) {
        let existing = mapView.annotations.compactMap { $0 as? ActivityAnnotation }
        let existingIDs = Set(existing.map(\.pin.id))
        let newIDs = Set(pins.map(\.id))

        let toRemove = existing.filter { !newIDs.contains($0.pin.id) }
        let toAdd = pins.filter { !existingIDs.contains($0.id) }

        if !toRemove.isEmpty { mapView.removeAnnotations(toRemove) }
        if !toAdd.isEmpty {
            mapView.addAnnotations(toAdd.map { ActivityAnnotation($0) })
        }

        // Apply the computed bounding/fallback region exactly once, as soon
        // as it becomes available (it may still be nil on the first few
        // updates while `computeInitialRegion()` is awaiting a location fix).
        if let initialRegion, !context.coordinator.hasAppliedInitialRegion {
            context.coordinator.hasAppliedInitialRegion = true
            mapView.setRegion(initialRegion, animated: true)
        }

        // A fresh focus request from the drawer — smoothly pan/zoom directly
        // into that pin's coordinate, tight enough to read as "zoomed in on
        // this post" rather than a generic recenter.
        if let focusTarget, focusTarget != context.coordinator.lastAppliedFocusTarget {
            context.coordinator.lastAppliedFocusTarget = focusTarget
            let region = MKCoordinateRegion(
                center: focusTarget.coordinate,
                latitudinalMeters: 900,
                longitudinalMeters: 900
            )
            mapView.setRegion(region, animated: true)
        }

        // Keep visible annotation views in sync with selection state
        context.coordinator.currentSelectedID = selectedPinID
        for annotation in mapView.annotations {
            guard let act = annotation as? ActivityAnnotation,
                  let view = mapView.view(for: act) as? ActivityAnnotationView else { continue }
            view.configure(pin: act.pin, isSelected: act.pin.id == selectedPinID)
        }
    }

    // MARK: - Coordinator

    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        @Binding var selectedPinID: UUID?
        @Binding var selectedClusterPins: [MapActivityPin]
        var currentSelectedID: UUID?
        var hasAppliedInitialRegion = false
        var lastAppliedFocusTarget: MapFocusTarget?

        init(selectedPinID: Binding<UUID?>, selectedClusterPins: Binding<[MapActivityPin]>) {
            _selectedPinID = selectedPinID
            _selectedClusterPins = selectedClusterPins
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            if annotation is MKUserLocation { return nil }

            if let cluster = annotation as? MKClusterAnnotation {
                let view = mapView.dequeueReusableAnnotationView(
                    withIdentifier: MKMapViewDefaultClusterAnnotationViewReuseIdentifier,
                    for: cluster) as! ClusterAnnotationView
                view.configure(count: cluster.memberAnnotations.count)
                return view
            }

            guard let actAnn = annotation as? ActivityAnnotation else { return nil }
            let view = mapView.dequeueReusableAnnotationView(
                withIdentifier: ActivityAnnotationView.reuseID,
                for: actAnn) as! ActivityAnnotationView
            view.configure(pin: actAnn.pin, isSelected: actAnn.pin.id == currentSelectedID)
            return view
        }

        func mapView(_ mapView: MKMapView, didSelect annotation: MKAnnotation) {
            mapView.deselectAnnotation(annotation, animated: false)

            if let act = annotation as? ActivityAnnotation {
                withAnimation { selectedClusterPins = [] }
                let newID: UUID? = selectedPinID == act.pin.id ? nil : act.pin.id
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    selectedPinID = newID
                }
                for ann in mapView.annotations {
                    guard let a = ann as? ActivityAnnotation,
                          let v = mapView.view(for: a) as? ActivityAnnotationView else { continue }
                    v.configure(pin: a.pin, isSelected: a.pin.id == newID)
                }
            } else if let cluster = annotation as? MKClusterAnnotation {
                withAnimation { selectedPinID = nil }
                let clusterPins = cluster.memberAnnotations
                    .compactMap { ($0 as? ActivityAnnotation)?.pin }
                withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    selectedClusterPins = clusterPins
                }
                let span = MKCoordinateSpan(
                    latitudeDelta: mapView.region.span.latitudeDelta / 3,
                    longitudeDelta: mapView.region.span.longitudeDelta / 3
                )
                mapView.setRegion(MKCoordinateRegion(center: cluster.coordinate, span: span), animated: true)
            }
        }

        // Dismiss callout when tapping empty map space
        @objc func handleMapTap(_ gesture: UITapGestureRecognizer) {
            withAnimation(.easeOut(duration: 0.2)) {
                selectedPinID = nil
                selectedClusterPins = []
            }
        }

        // Only fire for taps that don't land on an annotation view
        func gestureRecognizer(_ gr: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            var view: UIView? = touch.view
            while let v = view {
                if v is MKAnnotationView { return false }
                view = v.superview
            }
            return true
        }

        func gestureRecognizer(_ gr: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

// MARK: - Host view

struct CrewMapView: View {
    @ObservedObject var viewModel: MapActivityViewModel
    @State private var selectedPinID: UUID?
    @State private var selectedClusterPins: [MapActivityPin] = []
    @State private var scrollToPinID: UUID?
    @State private var focusTarget: MapFocusTarget?

    /// The spring every drawer-detent transition snaps with — one constant
    /// so the drag-release snap, the tap-to-expand shortcut, and any future
    /// programmatic detent change all feel identical.
    private static let drawerSpring = Animation.spring(response: 0.35, dampingFraction: 0.8)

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

    /// Called when a drawer row is tapped: highlights the pin, scrolls/
    /// expands the drawer to it (via the existing `selectedPinID` watcher),
    /// and asks the map to smoothly pan + zoom directly onto its coordinate.
    private func focusMap(on pin: MapActivityPin) {
        withAnimation(Self.drawerSpring) {
            selectedPinID = pin.id
        }
        focusTarget = MapFocusTarget(coordinate: pin.coordinate, token: UUID())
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
            ActivityMapRepresentable(
                pins: viewModel.pins,
                initialRegion: viewModel.initialRegion,
                focusTarget: focusTarget,
                selectedPinID: $selectedPinID,
                selectedClusterPins: $selectedClusterPins
            )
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
                        .onChanged { value in
                            let base = dragBaseHeight ?? restingHeight
                            dragBaseHeight = base
                            liveDragHeight = min(max(base - value.translation.height, collapsedHeight), expandedHeight)
                        }
                        .onEnded { _ in
                            let final = liveDragHeight ?? restingHeight
                            dragBaseHeight = nil
                            liveDragHeight = nil
                            let candidates: [(DrawerDetent, CGFloat)] = [
                                (.collapsed, collapsedHeight), (.medium, mediumHeight), (.expanded, expandedHeight)
                            ]
                            let nearest = candidates.min { abs($0.1 - final) < abs($1.1 - final) }!.0
                            withAnimation(Self.drawerSpring) {
                                drawerDetent = nearest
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
                            if let urlStr = pin.avatarURL, let url = URL(string: urlStr) {
                                AsyncImage(url: url) { phase in
                                    if let img = phase.image {
                                        img.resizable().scaledToFill()
                                    } else {
                                        initialsView
                                    }
                                }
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
            if let urlStr = pin.imageURL, let url = URL(string: urlStr) {
                AsyncImage(url: url) { phase in
                    if let img = phase.image {
                        img.resizable().scaledToFill()
                    } else {
                        RoundedRectangle(cornerRadius: 8)
                            .fill(AppColor.raised)
                            .overlay(Image(systemName: "photo").font(.caption).foregroundColor(AppColor.textFaint))
                    }
                }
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
                    if let urlStr = pin.avatarURL, let url = URL(string: urlStr) {
                        AsyncImage(url: url) { phase in
                            if let img = phase.image {
                                img.resizable().scaledToFill()
                            } else {
                                initialsCircle
                            }
                        }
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
