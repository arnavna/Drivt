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

// MARK: - UIViewRepresentable bridge

private struct ActivityMapRepresentable: UIViewRepresentable {
    let pins: [MapActivityPin]
    @Binding var selectedPinID: UUID?
    @Binding var selectedClusterPins: [MapActivityPin]

    private static let fallbackRegion = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 39.15, longitude: -77.2),
        span: MKCoordinateSpan(latitudeDelta: 0.5, longitudeDelta: 0.5)
    )

    func makeCoordinator() -> Coordinator { Coordinator(selectedPinID: $selectedPinID, selectedClusterPins: $selectedClusterPins) }

    func makeUIView(context: Context) -> MKMapView {
        let map = MKMapView()
        map.delegate = context.coordinator
        map.overrideUserInterfaceStyle = .dark
        map.preferredConfiguration = MKStandardMapConfiguration(emphasisStyle: .muted)
        map.region = Self.fallbackRegion
        map.showsUserLocation = false
        map.register(ActivityAnnotationView.self,
                     forAnnotationViewWithReuseIdentifier: ActivityAnnotationView.reuseID)
        map.register(ClusterAnnotationView.self,
                     forAnnotationViewWithReuseIdentifier: MKMapViewDefaultClusterAnnotationViewReuseIdentifier)
        let tap = UITapGestureRecognizer(target: context.coordinator,
                                        action: #selector(Coordinator.handleMapTap(_:)))
        tap.delegate = context.coordinator
        map.addGestureRecognizer(tap)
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
            if !context.coordinator.hasSetInitialRegion, let first = toAdd.first {
                context.coordinator.hasSetInitialRegion = true
                mapView.setRegion(
                    MKCoordinateRegion(center: first.coordinate,
                                      latitudinalMeters: 30_000,
                                      longitudinalMeters: 30_000),
                    animated: false
                )
            }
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
        var hasSetInitialRegion = false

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

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Activity Location")
                    .font(.caption)
                    .foregroundColor(AppColor.textMuted)
                Toggle(
                    "",
                    isOn: Binding(
                        get: { viewModel.locationSharingEnabled },
                        set: { on in Task { await viewModel.toggleLocationSharing(on) } }
                    )
                )
                .labelsHidden()
                .tint(AppColor.teal)
                .frame(width: 44)
                Spacer()
            }

            if viewModel.locationPermissionDenied {
                Text("Location access denied. Enable it in Settings → Privacy → Location Services so your spots can appear on friends' maps.")
                    .font(.caption)
                    .foregroundColor(AppColor.textFaint)
            }

            ZStack(alignment: .topLeading) {
                ActivityMapRepresentable(pins: viewModel.pins, selectedPinID: $selectedPinID, selectedClusterPins: $selectedClusterPins)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(AppColor.teal.opacity(0.2), lineWidth: 1))

                if !selectedClusterPins.isEmpty {
                    ClusterListCard(pins: selectedClusterPins) { pinID in
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                            selectedPinID = pinID
                            selectedClusterPins = []
                        }
                    }
                    .padding(12)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.9, anchor: .topLeading)),
                        removal: .opacity
                    ))
                } else if let selected = viewModel.pins.first(where: { $0.id == selectedPinID }) {
                    ActivityCalloutCard(pin: selected)
                        .padding(12)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.9, anchor: .topLeading)),
                            removal: .opacity
                        ))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 16)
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
