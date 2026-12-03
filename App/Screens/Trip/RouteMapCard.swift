import SwiftUI
import MapKit
import Core

// MARK: - Palette

/// MapKit не умеет динамические цвета SwiftUI: карта всегда тёмная,
/// поэтому токены темы разворачиваются один раз в тёмной схеме.
struct RouteMapPalette {
    private let traits = UITraitCollection(userInterfaceStyle: .dark)

    func resolve(_ color: Color) -> UIColor {
        UIColor(color).resolvedColor(with: traits)
    }

    var accent: UIColor { resolve(Theme.Color.accent) }
    var onAccent: UIColor { resolve(Theme.Color.onAccent) }
    var passed: UIColor { resolve(Theme.Color.textTertiary) }
    var hollow: UIColor { resolve(Theme.Color.textSecondary) }
    var label: UIColor { resolve(Theme.Color.textPrimary) }
    var casing: UIColor { UIColor.white.withAlphaComponent(0.10) }
}

// MARK: - Pin

/// Станция на карте: точка, её роль в поездке и нужна ли подпись.
struct RouteMapPin: Equatable {
    enum Kind: Equatable { case passed, current, upcoming, technical }

    let id: UUID
    let name: String
    let coordinate: CLLocationCoordinate2D
    let kind: Kind
    let showsTitle: Bool

    static func == (lhs: RouteMapPin, rhs: RouteMapPin) -> Bool {
        lhs.id == rhs.id
            && lhs.kind == rhs.kind
            && lhs.showsTitle == rhs.showsTitle
            && lhs.name == rhs.name
            && lhs.coordinate.latitude == rhs.coordinate.latitude
            && lhs.coordinate.longitude == rhs.coordinate.longitude
    }
}

// MARK: - Snapshot

/// Всё, что карте нужно знать о поездке, одним снимком.
struct RouteMapSnapshot {
    let path: [Coordinate]
    let passed: [Coordinate]
    let remaining: [Coordinate]
    let pins: [RouteMapPin]
    let train: Coordinate?
    let mapRect: MKMapRect?
    let currentStationName: String?
    let nextStationName: String?
    let countdown: TimeInterval?

    var isUsable: Bool { path.count >= 2 }
}

// MARK: - Composer

/// Снимок строится одинаково для карточки и для полноэкранного режима.
enum RouteMapComposer {

    static func snapshot(runtime: TripRuntime, path: RoutePath?) -> RouteMapSnapshot? {
        guard let route = path, route.points.count >= 2 else { return nil }
        let points = route.points
        let fractions = RouteGeometry.fractions(of: runtime.trip.stations, on: points)
        let travelled = travelledFraction(runtime: runtime, fractions: fractions)
        let split = RouteGeometry.split(points, at: travelled)

        var pins: [RouteMapPin] = []
        let lastIndex = runtime.trip.stations.indices.last
        for index in runtime.trip.stations.indices {
            guard fractions.indices.contains(index), let fraction = fractions[index] else { continue }
            guard let point = coordinate(at: fraction, on: points) else { continue }
            let station = runtime.trip.stations[index]
            pins.append(
                RouteMapPin(
                    id: station.id,
                    name: station.name,
                    coordinate: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude),
                    kind: kind(index: index, runtime: runtime, isTechnical: station.isTechnical),
                    showsTitle: index == runtime.currentIndex
                        || index == runtime.nextIndex
                        || index == lastIndex
                )
            )
        }

        let train = RouteGeometry.position(
            on: points,
            stationFractions: fractions,
            tripProgress: runtime.progress
        )

        return RouteMapSnapshot(
            path: points,
            passed: split.passed,
            remaining: split.remaining,
            pins: pins,
            train: train,
            mapRect: mapRect(for: points),
            currentStationName: runtime.currentStation?.name ?? runtime.nextStation?.name,
            nextStationName: runtime.nextStation?.name,
            countdown: runtime.countdown
        )
    }

    // MARK: Helpers

    static func travelledFraction(runtime: TripRuntime, fractions: [Double?]) -> Double {
        guard let current = runtime.currentIndex, fractions.indices.contains(current) else { return 0 }
        guard let from = fractions[current] else { return 0 }

        if let next = runtime.nextIndex,
           fractions.indices.contains(next),
           let to = fractions[next],
           to > from {
            let progress = min(max(runtime.progress, 0), 1)
            return from + (to - from) * progress
        }
        return from
    }

    private static func kind(index: Int, runtime: TripRuntime, isTechnical: Bool) -> RouteMapPin.Kind {
        if isTechnical { return .technical }
        if index == runtime.currentIndex || index == runtime.nextIndex { return .current }
        if runtime.stations.indices.contains(index), runtime.stations[index].status == .passed {
            return .passed
        }
        return .upcoming
    }

    /// Координата на доле пути: интерполяция по накопленным километрам.
    static func coordinate(at fraction: Double, on path: [Coordinate]) -> Coordinate? {
        guard let first = path.first else { return nil }
        guard path.count > 1 else { return first }

        let total = RouteGeometry.totalKilometres(path)
        guard total > 0 else { return first }
        let target = total * min(max(fraction, 0), 1)

        var travelled = 0.0
        for index in 1..<path.count {
            let segment = RouteGeometry.distanceKilometres(path[index - 1], path[index])
            if travelled + segment >= target {
                let t = segment > 0 ? (target - travelled) / segment : 0
                return RouteGeometry.interpolate(path[index - 1], path[index], fraction: t)
            }
            travelled += segment
        }
        return path.last
    }

    /// Прямоугольник всего маршрута; короткие отрезки принудительно расширяем.
    static func mapRect(for points: [Coordinate]) -> MKMapRect? {
        guard let first = points.first else { return nil }

        var rect = MKMapRect.null
        for point in points {
            let mapPoint = MKMapPoint(
                CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
            )
            rect = rect.union(MKMapRect(x: mapPoint.x, y: mapPoint.y, width: 0, height: 0))
        }
        guard !rect.isNull else { return nil }

        let minimum = 400 * MKMapPointsPerMeterAtLatitude(first.latitude)
        if rect.width < minimum { rect = rect.insetBy(dx: -(minimum - rect.width) / 2, dy: 0) }
        if rect.height < minimum { rect = rect.insetBy(dx: 0, dy: -(minimum - rect.height) / 2) }
        return rect
    }
}

// MARK: - Card

/// Карта маршрута: линия пути, станции и текущее положение поезда.
/// По умолчанию карта неинтерактивна — жесты отданы странице, а тап
/// по карточке открывает полноэкранный режим через `onOpen`.
struct RouteMapCard: View {
    private let runtime: TripRuntime
    private let height: CGFloat
    private let interactive: Bool
    private let onSelectStation: ((UUID) -> Void)?
    private let onOpen: (() -> Void)?

    @ObservedObject private var loader = RouteGeometryLoader.shared

    init(
        runtime: TripRuntime,
        height: CGFloat = 240,
        interactive: Bool = false,
        onSelectStation: ((UUID) -> Void)? = nil,
        onOpen: (() -> Void)? = nil
    ) {
        self.runtime = runtime
        self.height = height
        self.interactive = interactive
        self.onSelectStation = onSelectStation
        self.onOpen = onOpen
    }

    private var insets: UIEdgeInsets {
        UIEdgeInsets(top: 32, left: 24, bottom: 32, right: 24)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)

        ZStack {
            if let snapshot = RouteMapComposer.snapshot(runtime: runtime, path: loader.path) {
                mapLayer
                if !interactive, onOpen != nil {
                    tapCatcher
                }
                chrome(snapshot)
            } else if loader.isLoading {
                // Пока геометрия грузится, не пугаем «недоступен» — просто держим фон.
                Color.clear
            } else {
                RouteMapPlaceholder()
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(Theme.Color.surface2)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Color.stroke, lineWidth: 1))
        .shadow(color: Theme.Color.elevatedShadow, radius: 22, x: 0, y: 8)
        .shadow(color: Theme.Color.elevatedShadowTight, radius: 2, x: 0, y: 1)
        .contentShape(shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Карта маршрута")
        .onAppear { loader.load(trip: runtime.trip) }
        .onChange(of: runtime.trip.id) { _ in loader.load(trip: runtime.trip) }
    }

    // MARK: Layers

    /// Раз в секунду карта пересобирает снимок и двигает точку поезда.
    private var mapLayer: some View {
        TimelineView(.periodic(from: runtime.now, by: 1)) { _ in
            RouteMapSurface(
                snapshot: RouteMapComposer.snapshot(runtime: runtime, path: loader.path),
                interactive: interactive,
                follow: false,
                focusTick: 0,
                fitTick: 0,
                insets: insets,
                onSelectStation: onSelectStation,
                onUserInteraction: nil
            )
        }
    }

    /// Тап по карточке — открыть карту целиком. Кладётся под кнопки.
    private var tapCatcher: some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture {
                Haptics.selection()
                onOpen?()
            }
            .accessibilityHidden(true)
    }

    // MARK: Chrome

    private func chrome(_ snapshot: RouteMapSnapshot) -> some View {
        ZStack {
            labelChip(Text("КАРТА"))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(10)
                .allowsHitTesting(false)

            if loader.path?.isSimplified == true {
                Text("упрощённо")
                    .font(.system(size: 11, weight: .regular))
                    .foregroundStyle(Theme.Color.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Theme.Color.surface.opacity(0.7)))
                    .fixedSize()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(10)
                    .allowsHitTesting(false)
            }

            if let name = snapshot.currentStationName {
                legendChip(name)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(10)
                    .allowsHitTesting(false)
            }

            if onOpen != nil {
                expandButton
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(10)
            }
        }
    }

    private func labelChip(_ text: Text) -> some View {
        text
            .font(.system(size: 11, weight: .semibold))
            .tracking(Theme.Metric.captionTracking)
            .foregroundStyle(Theme.Color.textSecondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(Theme.Color.surface.opacity(0.8)))
            .fixedSize()
    }

    private func legendChip(_ name: String) -> some View {
        HStack(spacing: Theme.Space.inline) {
            Circle()
                .fill(Theme.Color.accent)
                .frame(width: 6, height: 6)

            Text(name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(Theme.Color.surface.opacity(0.8)))
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    private var expandButton: some View {
        Button {
            Haptics.selection()
            onOpen?()
        } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.Color.textPrimary)
                .frame(width: 30, height: 30)
                .glassSurface(in: Circle(), interactive: true)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Открыть карту на весь экран")
    }
}

// MARK: - Placeholder

struct RouteMapPlaceholder: View {
    var body: some View {
        VStack(spacing: Theme.Space.s) {
            Image(systemName: "tram.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.Color.textTertiary)
                .accessibilityHidden(true)

            Text("Маршрут на карте недоступен")
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(Theme.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Color.surface2)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Surface

/// Обёртка MapKit: линия, станции и поезд. Карточка и полный экран
/// отличаются только интерактивностью, отступами камеры и колбэками.
struct RouteMapSurface: UIViewRepresentable {
    let snapshot: RouteMapSnapshot?
    let interactive: Bool
    let follow: Bool
    let focusTick: Int
    let fitTick: Int
    let insets: UIEdgeInsets
    let onSelectStation: ((UUID) -> Void)?
    let onUserInteraction: (() -> Void)?

    init(
        snapshot: RouteMapSnapshot?,
        interactive: Bool,
        follow: Bool,
        focusTick: Int,
        fitTick: Int,
        insets: UIEdgeInsets,
        onSelectStation: ((UUID) -> Void)?,
        onUserInteraction: (() -> Void)? = nil
    ) {
        self.snapshot = snapshot
        self.interactive = interactive
        self.follow = follow
        self.focusTick = focusTick
        self.fitTick = fitTick
        self.insets = insets
        self.onSelectStation = onSelectStation
        self.onUserInteraction = onUserInteraction
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = RouteMapView(frame: .zero)
        map.delegate = context.coordinator
        map.overrideUserInterfaceStyle = .dark

        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = .excludingAll
        configuration.showsTraffic = false
        map.preferredConfiguration = configuration

        map.pointOfInterestFilter = .excludingAll
        map.showsCompass = false
        map.showsScale = false
        map.showsUserLocation = false
        map.showsBuildings = false
        map.showsTraffic = false
        map.isRotateEnabled = false
        map.isPitchEnabled = false

        context.coordinator.map = map
        context.coordinator.attach(to: map)
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.map = map
        coordinator.interactive = interactive
        coordinator.onSelectStation = onSelectStation
        coordinator.onUserInteraction = onUserInteraction

        map.isZoomEnabled = interactive
        map.isScrollEnabled = interactive
        map.isRotateEnabled = false
        map.isPitchEnabled = false

        coordinator.sync(
            map: map,
            snapshot: snapshot,
            follow: follow,
            focusTick: focusTick,
            fitTick: fitTick,
            insets: insets
        )
    }

    static func dismantleUIView(_ map: MKMapView, coordinator: Coordinator) {
        map.delegate = nil
        map.removeAnnotations(map.annotations)
        map.removeOverlays(map.overlays)
        coordinator.map = nil
        coordinator.onSelectStation = nil
        coordinator.onUserInteraction = nil
    }
}

/// Нам нужен момент, когда у карты появились размеры: только тогда можно
/// честно вписать маршрут в кадр.
final class RouteMapView: MKMapView {
    var onLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

// MARK: - Coordinator

extension RouteMapSurface {

    final class Coordinator: NSObject, MKMapViewDelegate {
        weak var map: MKMapView?
        var onSelectStation: ((UUID) -> Void)?
        var onUserInteraction: (() -> Void)?
        var interactive = false

        private var appliedPath: [Coordinate]?
        private var appliedPassedCount = -1
        private var appliedPins: [RouteMapPin] = []
        private var revealed: Set<UUID> = []
        private var trainAnnotation: TrainAnnotation?
        private var fittedPath: [Coordinate]?
        private var pendingRect: MKMapRect?
        private var pendingInsets: UIEdgeInsets = .zero
        private var lastPath: [Coordinate]?
        private var lastFocusTick: Int?
        private var lastFitTick: Int?
        private var expectedRegion: MKCoordinateRegion?
        private var hasAppliedCamera = false
        /// true, пока не придёт колбэк от нашей же смены камеры.
        private var ignoreNextRegionChange = false

        func attach(to map: MKMapView) {
            (map as? RouteMapView)?.onLayout = { [weak self, weak map] in
                guard let self, let map, self.pendingRect != nil else { return }
                // Вписываем маршрут после раскладки, вне её собственного прохода.
                DispatchQueue.main.async {
                    self.applyPendingCamera(map: map)
                }
            }
        }

        // MARK: Sync

        func sync(
            map: MKMapView,
            snapshot: RouteMapSnapshot?,
            follow: Bool,
            focusTick: Int,
            fitTick: Int,
            insets: UIEdgeInsets
        ) {
            guard let snapshot else {
                clear(map)
                return
            }

            lastPath = snapshot.path

            let pathChanged = appliedPath != snapshot.path
            if pathChanged || appliedPassedCount != snapshot.passed.count {
                appliedPath = snapshot.path
                appliedPassedCount = snapshot.passed.count
                rebuildOverlays(map: map, snapshot: snapshot)
            }

            if pathChanged || appliedPins != snapshot.pins {
                appliedPins = snapshot.pins
                rebuildStations(map: map, pins: snapshot.pins)
            }

            moveTrain(map: map, to: snapshot.train)

            let focusChanged = lastFocusTick.map { $0 != focusTick } ?? false
            let fitChanged = lastFitTick.map { $0 != fitTick } ?? false
            lastFocusTick = focusTick
            lastFitTick = fitTick

            guard let rect = snapshot.mapRect else { return }

            if fittedPath != snapshot.path {
                guard canFit(map) else {
                    pendingRect = rect
                    pendingInsets = insets
                    return
                }
                let animated = fittedPath != nil
                fittedPath = snapshot.path
                applyCamera(map: map, rect: rect, insets: insets, animated: animated)
            } else if focusChanged {
                focusTrain(map: map, snapshot: snapshot, animated: true)
            } else if fitChanged {
                applyCamera(map: map, rect: rect, insets: insets, animated: true)
            } else if follow {
                keepTrainVisible(map: map, snapshot: snapshot, animated: true)
            }
        }

        private func clear(_ map: MKMapView) {
            if !map.overlays.isEmpty { map.removeOverlays(map.overlays) }
            if !map.annotations.isEmpty { map.removeAnnotations(map.annotations) }
            trainAnnotation = nil
            appliedPath = nil
            appliedPassedCount = -1
            appliedPins = []
            fittedPath = nil
            expectedRegion = nil
            hasAppliedCamera = false
        }

        // MARK: Camera

        private func canFit(_ map: MKMapView) -> Bool {
            map.bounds.width >= 1 && map.bounds.height >= 1
        }

        private func applyPendingCamera(map: MKMapView) {
            guard let rect = pendingRect, canFit(map) else { return }
            pendingRect = nil
            fittedPath = lastPath
            applyCamera(map: map, rect: rect, insets: pendingInsets, animated: false)
        }

        private func applyCamera(map: MKMapView, rect: MKMapRect, insets: UIEdgeInsets, animated: Bool) {
            ignoreNextRegionChange = true
            map.setVisibleMapRect(rect, edgePadding: insets, animated: animated)
            expectedRegion = map.region
            hasAppliedCamera = true
        }

        private func focusTrain(map: MKMapView, snapshot: RouteMapSnapshot, animated: Bool) {
            guard let train = snapshot.train else {
                if let rect = snapshot.mapRect {
                    applyCamera(map: map, rect: rect, insets: .zero, animated: animated)
                }
                return
            }

            let coordinate = CLLocationCoordinate2D(latitude: train.latitude, longitude: train.longitude)
            let current = map.region.span
            let span = MKCoordinateSpan(
                latitudeDelta: min(max(current.latitudeDelta, 0.02), 0.18),
                longitudeDelta: min(max(current.longitudeDelta, 0.02), 0.18)
            )
            map.setRegion(MKCoordinateRegion(center: coordinate, span: span), animated: animated)
            expectedRegion = map.region
            ignoreNextRegionChange = true
            hasAppliedCamera = true
        }

        /// Режим слежения: камера сдвигается, только когда поезд ушёл из центральной зоны.
        private func keepTrainVisible(map: MKMapView, snapshot: RouteMapSnapshot, animated: Bool) {
            guard let train = snapshot.train else { return }

            let point = MKMapPoint(
                CLLocationCoordinate2D(latitude: train.latitude, longitude: train.longitude)
            )
            let visible = map.visibleMapRect
            guard visible.width > 0, visible.height > 0 else { return }

            let inner = visible.insetBy(dx: visible.width * 0.25, dy: visible.height * 0.25)
            guard !inner.contains(point) else { return }

            var target = visible
            target.origin.x = point.x - visible.width / 2
            target.origin.y = point.y - visible.height / 2
            map.setVisibleMapRect(target, animated: animated)
            expectedRegion = map.region
            ignoreNextRegionChange = true
            hasAppliedCamera = true
        }

        // MARK: Overlays

        private func rebuildOverlays(map: MKMapView, snapshot: RouteMapSnapshot) {
            if !map.overlays.isEmpty { map.removeOverlays(map.overlays) }

            addPolyline(map: map, coordinates: snapshot.path, title: Line.casing)
            addPolyline(map: map, coordinates: snapshot.passed, title: Line.passed)
            addPolyline(map: map, coordinates: snapshot.remaining, title: Line.remaining)
        }

        private func addPolyline(map: MKMapView, coordinates: [Coordinate], title: String) {
            guard coordinates.count >= 2 else { return }
            let points = coordinates.map {
                CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
            }
            var mutable = points
            let polyline = MKPolyline(coordinates: &mutable, count: mutable.count)
            polyline.title = title
            map.addOverlay(polyline)
        }

        // MARK: Annotations

        private func rebuildStations(map: MKMapView, pins: [RouteMapPin]) {
            let stale: [MKAnnotation] = map.annotations.compactMap { $0 as? StationAnnotation }
            if !stale.isEmpty { map.removeAnnotations(stale) }

            let fresh: [MKAnnotation] = pins.map { pin in
                StationAnnotation(pin: pin)
            }
            if !fresh.isEmpty { map.addAnnotations(fresh) }
        }

        private func moveTrain(map: MKMapView, to coordinate: Coordinate?) {
            guard let coordinate else {
                if let annotation = trainAnnotation {
                    map.removeAnnotation(annotation)
                    trainAnnotation = nil
                }
                return
            }

            let target = CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)

            guard let annotation = trainAnnotation else {
                let annotation = TrainAnnotation(coordinate: target)
                trainAnnotation = annotation
                map.addAnnotation(annotation)
                return
            }

            let old = annotation.coordinate
            guard old.latitude != target.latitude || old.longitude != target.longitude else { return }

            annotation.coordinate = target
            guard let view = map.view(for: annotation) else { return }

            let from = map.convert(old, toPointTo: map)
            let to = map.convert(target, toPointTo: map)
            view.layer.removeAllAnimations()
            view.center = from
            UIView.animate(
                withDuration: 0.9,
                delay: 0,
                options: .curveLinear
            ) {
                view.center = to
            }
        }

        // MARK: Delegate

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            let palette = RouteMapPalette()

            if let train = annotation as? TrainAnnotation {
                let view = (mapView.dequeueReusableAnnotationView(withIdentifier: TrainMarkerView.reuseID) as? TrainMarkerView)
                    ?? TrainMarkerView(annotation: train, reuseIdentifier: TrainMarkerView.reuseID)
                view.annotation = train
                view.apply(palette: palette)
                return view
            }

            guard let station = annotation as? StationAnnotation else { return nil }

            let view = (mapView.dequeueReusableAnnotationView(withIdentifier: StationMarkerView.reuseID) as? StationMarkerView)
                ?? StationMarkerView(annotation: station, reuseIdentifier: StationMarkerView.reuseID)
            view.annotation = station
            view.isEnabled = interactive
            view.configure(
                pin: station.pin,
                revealed: revealed.contains(station.pin.id),
                palette: palette
            )
            return view
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else {
                return MKOverlayRenderer(overlay: overlay)
            }

            let palette = RouteMapPalette()
            let renderer = RoutePolylineRenderer(polyline: line).rounded()

            switch line.title {
            case Line.passed:
                renderer.strokeColor = palette.passed
                renderer.lineWidth = 4
            case Line.remaining:
                renderer.strokeColor = palette.accent
                renderer.lineWidth = 4
            default:
                renderer.strokeColor = palette.casing
                renderer.lineWidth = 9
            }
            return renderer
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            guard let station = view.annotation as? StationAnnotation else { return }
            mapView.deselectAnnotation(view.annotation, animated: false)

            if !station.pin.showsTitle, !revealed.contains(station.pin.id) {
                revealed.insert(station.pin.id)
                (view as? StationMarkerView)?.reveal(palette: RouteMapPalette())
            }

            guard interactive, let onSelectStation else { return }
            Haptics.selection()
            onSelectStation(station.pin.id)
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            if ignoreNextRegionChange {
                ignoreNextRegionChange = false
                expectedRegion = mapView.region
                return
            }
            guard hasAppliedCamera else { return }
            if let expectedRegion, regionsMatch(mapView.region, expectedRegion) { return }
            onUserInteraction?()
        }

        private func regionsMatch(_ lhs: MKCoordinateRegion, _ rhs: MKCoordinateRegion) -> Bool {
            let latitudeTolerance = max(rhs.span.latitudeDelta * 0.02, 0.0005)
            let longitudeTolerance = max(rhs.span.longitudeDelta * 0.02, 0.0005)
            guard abs(lhs.center.latitude - rhs.center.latitude) <= latitudeTolerance,
                  abs(lhs.center.longitude - rhs.center.longitude) <= longitudeTolerance else {
                return false
            }

            guard rhs.span.latitudeDelta > 0, rhs.span.longitudeDelta > 0 else { return false }
            let latitudeRatio = lhs.span.latitudeDelta / rhs.span.latitudeDelta
            let longitudeRatio = lhs.span.longitudeDelta / rhs.span.longitudeDelta
            return (0.97...1.03).contains(latitudeRatio) && (0.97...1.03).contains(longitudeRatio)
        }
    }
}

// MARK: - Line titles

enum RouteMapLine {
    static let casing = "route.casing"
    static let passed = "route.passed"
    static let remaining = "route.remaining"
}

private typealias Line = RouteMapLine

// MARK: - Renderer

final class RoutePolylineRenderer: MKPolylineRenderer {
    /// Круглые концы и стыки вместо срезанных: линия читается как путь, а не как отрезок.
    func rounded() -> RoutePolylineRenderer {
        lineCap = .round
        lineJoin = .round
        return self
    }
}

// MARK: - Annotations

final class StationAnnotation: NSObject, MKAnnotation {
    let pin: RouteMapPin

    var title: String? { pin.name }
    var coordinate: CLLocationCoordinate2D { pin.coordinate }

    init(pin: RouteMapPin) {
        self.pin = pin
        super.init()
    }
}

final class TrainAnnotation: NSObject, MKAnnotation {
    @objc dynamic var coordinate: CLLocationCoordinate2D
    var title: String? = "Поезд"

    init(coordinate: CLLocationCoordinate2D) {
        self.coordinate = coordinate
        super.init()
    }
}

// MARK: - Station marker

final class StationMarkerView: MKAnnotationView {
    static let reuseID = "route.station"

    private static let side: CGFloat = 34
    private static let labelWidth: CGFloat = 120

    private let halo = UIView()
    private let ring = UIView()
    private let dot = UIView()
    private let label = UILabel()
    private var pin: RouteMapPin?

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)

        frame = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        centerOffset = .zero
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        collisionMode = .none
        displayPriority = .required

        halo.frame = CGRect(x: 2, y: 2, width: 30, height: 30)
        halo.layer.cornerRadius = 15
        halo.isHidden = true

        ring.frame = CGRect(x: 8, y: 8, width: 18, height: 18)
        ring.layer.cornerRadius = 9
        ring.layer.borderWidth = 3
        ring.isHidden = true

        dot.frame = CGRect(x: 12, y: 12, width: 10, height: 10)
        dot.layer.cornerRadius = 5

        label.frame = CGRect(x: Self.side / 2 - Self.labelWidth / 2, y: 28, width: Self.labelWidth, height: 15)
        label.font = .systemFont(ofSize: 11, weight: .medium)
        label.textColor = .white
        label.textAlignment = .center
        label.clipsToBounds = false
        label.layer.shadowColor = UIColor.black.cgColor
        label.layer.shadowOpacity = 0.9
        label.layer.shadowRadius = 1
        label.layer.shadowOffset = CGSize(width: 0, height: 1)
        label.isHidden = true

        addSubview(halo)
        addSubview(ring)
        addSubview(dot)
        addSubview(label)
    }

    required init?(coder: NSCoder) {
        nil
    }

    func configure(pin: RouteMapPin, revealed: Bool, palette: RouteMapPalette) {
        self.pin = pin

        halo.isHidden = true
        ring.isHidden = true
        dot.isHidden = false
        dot.transform = .identity
        dot.layer.borderWidth = 0
        dot.layer.borderColor = UIColor.clear.cgColor
        ring.layer.borderColor = palette.accent.cgColor

        switch pin.kind {
        case .passed:
            layoutDot(size: 10, radius: 5)
            dot.backgroundColor = palette.passed

        case .current:
            layoutDot(size: 8, radius: 4)
            dot.backgroundColor = palette.accent
            ring.isHidden = false
            halo.isHidden = false
            halo.backgroundColor = palette.accent.withAlphaComponent(0.2)

        case .upcoming:
            layoutDot(size: 10, radius: 5)
            dot.backgroundColor = .clear
            dot.layer.borderWidth = 1.5
            dot.layer.borderColor = palette.hollow.cgColor

        case .technical:
            layoutDot(size: 8, radius: 1.5)
            dot.backgroundColor = palette.passed
            dot.transform = CGAffineTransform(rotationAngle: .pi / 4)
        }

        label.text = pin.name
        label.textColor = palette.label
        label.isHidden = !(pin.showsTitle || revealed)

        isAccessibilityElement = true
        accessibilityLabel = pin.name
        accessibilityHint = "Открыть станцию"
        accessibilityTraits = .button
    }

    func reveal(palette: RouteMapPalette) {
        guard let pin, !pin.showsTitle else { return }
        label.textColor = palette.label
        label.isHidden = false
    }

    private func layoutDot(size: CGFloat, radius: CGFloat) {
        dot.layer.cornerRadius = radius
        dot.frame = CGRect(
            x: (Self.side - size) / 2,
            y: (Self.side - size) / 2,
            width: size,
            height: size
        )
    }
}

// MARK: - Train marker

final class TrainMarkerView: MKAnnotationView {
    static let reuseID = "route.train"

    private static let side: CGFloat = 40
    private static let circleSize: CGFloat = 18

    private let circle = UIView()
    private let icon = UIImageView()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)

        frame = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        centerOffset = .zero
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        collisionMode = .circle
        displayPriority = .required
        zPriority = .max
        // Точка поезда не кликается: тапы проходят к карте.
        isEnabled = false

        circle.frame = CGRect(
            x: (Self.side - Self.circleSize) / 2,
            y: (Self.side - Self.circleSize) / 2,
            width: Self.circleSize,
            height: Self.circleSize
        )
        circle.layer.cornerRadius = Self.circleSize / 2
        circle.layer.borderWidth = 2
        circle.layer.borderColor = UIColor.white.cgColor
        addSubview(circle)

        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
        icon.image = UIImage(systemName: "tram.fill")
        icon.frame = CGRect(x: 0, y: 0, width: Self.circleSize, height: Self.circleSize)
        icon.isUserInteractionEnabled = false
        circle.addSubview(icon)
    }

    required init?(coder: NSCoder) {
        nil
    }

    func apply(palette: RouteMapPalette) {
        circle.backgroundColor = palette.accent
        icon.tintColor = palette.onAccent

        circle.layer.shadowColor = palette.accent.withAlphaComponent(0.4).cgColor
        circle.layer.shadowOpacity = 1
        circle.layer.shadowRadius = 6
        circle.layer.shadowOffset = .zero
        circle.layer.shadowPath = UIBezierPath(
            roundedRect: circle.bounds,
            cornerRadius: Self.circleSize / 2
        ).cgPath
    }
}
