import SwiftUI
import MapKit
import Core

// MARK: - Palette

/// MapKit не умеет динамические цвета SwiftUI: токены темы разворачиваются
/// один раз в ту схему, в которой сейчас живёт карта.
struct RouteMapPalette {
    let style: UIUserInterfaceStyle

    init(style: UIUserInterfaceStyle = .dark) {
        self.style = style
    }

    private var traits: UITraitCollection {
        UITraitCollection(userInterfaceStyle: style)
    }

    func resolve(_ color: Color) -> UIColor {
        UIColor(color).resolvedColor(with: traits)
    }

    var bg: UIColor { resolve(Theme.Color.bg) }
    var bgSecondary: UIColor { resolve(Theme.Color.bgSecondary) }
    var elevated: UIColor { resolve(Theme.Color.elevated) }
    var border: UIColor { resolve(Theme.Color.border) }
    var accent: UIColor { resolve(Theme.Color.accent) }
    var onAccent: UIColor { resolve(Theme.Color.onAccent) }
    var passed: UIColor { resolve(Theme.Color.textTertiary) }
    var hollow: UIColor { resolve(Theme.Color.textSecondary) }
    var label: UIColor { resolve(Theme.Color.textPrimary) }
    var tertiary: UIColor { resolve(Theme.Color.textTertiary) }
    var accentSubtle: UIColor { resolve(Theme.Color.accentSubtle) }
    var accentText: UIColor { resolve(Theme.Color.accentText) }
    var shadow: UIColor { resolve(Theme.Color.shadowSoft) }
    /// Подложка линии: тот же фон карточки, без свечения и полутонов.
    var casing: UIColor { bg }
    /// Ядро точки станции: «белое» из темы — textPrimary. Чистый белый выжигал
    /// бы тёмные тайлы, а это тот же тон, что у текста на карте.
    var markerFill: UIColor { label }
}

// MARK: - Pin

/// Станция на карте: точка, её роль в поездке, время и нужна ли подпись.
struct RouteMapPin: Equatable {
    enum Kind: Equatable { case passed, current, next, upcoming, technical }

    let id: UUID
    let name: String
    /// Время в каллауте: отправление у текущей, прибытие у остальных.
    let time: String?
    let coordinate: CLLocationCoordinate2D
    let kind: Kind
    /// Номер станции в маршруте: стабильный порядок, когда подписи схлопываются.
    let order: Int
    /// Текущая, следующая или конечная: их подпись не прячется при наложении
    /// и пишется основным тоном. У остальных подпись тише и уступает.
    let isAnchor: Bool
    let showsTitle: Bool

    static func == (lhs: RouteMapPin, rhs: RouteMapPin) -> Bool {
        lhs.id == rhs.id
            && lhs.kind == rhs.kind
            && lhs.showsTitle == rhs.showsTitle
            && lhs.isAnchor == rhs.isAnchor
            && lhs.order == rhs.order
            && lhs.name == rhs.name
            && lhs.time == rhs.time
            && lhs.coordinate.latitude == rhs.coordinate.latitude
            && lhs.coordinate.longitude == rhs.coordinate.longitude
    }
}

/// Выбранная станция в полноэкранном режиме: чип-подпись над точкой.
struct RouteMapSelection: Equatable {
    let id: UUID
    let name: String
    let time: String?
    let coordinate: CLLocationCoordinate2D

    static func == (lhs: RouteMapSelection, rhs: RouteMapSelection) -> Bool {
        lhs.id == rhs.id
            && lhs.name == rhs.name
            && lhs.time == rhs.time
            && lhs.coordinate.latitude == rhs.coordinate.latitude
            && lhs.coordinate.longitude == rhs.coordinate.longitude
    }
}

// MARK: - Snapshot

/// Сколько станций вообще рисовать: карточке хватает четырёх, полному экрану — всех.
enum RouteMapPinScope {
    case essential
    case all
}

/// Один непрерывный кусок линии: между разрывами рисуем отдельные полилинии.
struct RouteMapSegment: Equatable {
    /// Настоящий путь: по нему считаются камера, доли станций и точка поезда.
    let path: [Coordinate]
    let passed: [Coordinate]
    let remaining: [Coordinate]
    /// Те же куски для рисования: углы закруглены, концы оставлены на месте.
    let drawPath: [Coordinate]
    let drawPassed: [Coordinate]
    let drawRemaining: [Coordinate]
}

/// Всё, что карте нужно знать о поездке, одним снимком.
struct RouteMapSnapshot {
    let path: [Coordinate]
    let segments: [RouteMapSegment]
    let travelledFraction: Double
    let pins: [RouteMapPin]
    let train: Coordinate?
    let wholeRect: MKMapRect?
    let segmentRect: MKMapRect?
    let segmentKey: String
    let currentStationName: String?
    let nextStationName: String?
    let stationFractions: [Double?]
    let countdown: TimeInterval?
    let isSimplified: Bool
    /// Хотя бы одна станция стоит дальше `RouteMapComposer.maxOffRouteKilometres`
    /// от нарисованной линии: её точка и подпись не рисуются вовсе.
    let hasApproximateStations: Bool
    /// Сколько перегонов выкинуто из рисунка. Разрывов больше нет — поле
    /// осталось ради полноэкранной шапки и всегда 0.
    let gapCount: Int

    var isUsable: Bool { path.count >= 2 }

    /// Камера по умолчанию: текущий перегон, а не весь маршрут.
    var cameraRect: MKMapRect? { segmentRect ?? wholeRect }

    /// Линия приблизительная: прямые между станциями, переставленные точки или
    /// станции, ушедшие от линии на десятки километров.
    var isApproximate: Bool { isSimplified || gapCount > 0 || hasApproximateStations }
}

// MARK: - Accuracy

/// Насколько линия на карте честная. Обычный случай — рельсы из `RailLegStore`,
/// и он не носит обвязки: чип появляется только когда геометрия приблизительная.
enum MapAccuracy {
    /// Точная железнодорожная линия без починок и разрывов.
    case rails
    /// Линия из рельсов, но упрощённая или с переставленными точками.
    case schematic
    /// Прямая между станциями: точной геометрии не нашлось.
    case straight

    /// Подпись чипа. У `rails` она есть, но сам чип не показывается.
    var title: LocalizedStringKey {
        switch self {
        case .rails: return "рельсы"
        case .schematic: return "схема"
        case .straight: return "прямая"
        }
    }

    /// Чип виден только у приблизительной линии: точные рельсы молчат.
    var isVisible: Bool { self != .rails }

    /// `RoutePath.isSimplified` — это и есть фолбэк `StraightGeometryProvider`:
    /// рельсов не нашлось, линия идёт прямыми по станциям. `snapshot.isSimplified`
    /// для этого не годится — композер поднимает тот же флаг и после починки шипов.
    static func resolve(
        path: RoutePath?,
        isRailAccurate: Bool,
        snapshot: RouteMapSnapshot?
    ) -> MapAccuracy {
        guard let path, path.points.count >= 2 else { return .straight }
        // Прямая: ни рельсов, ни другой геометрии — только упрощённый фолбэк.
        if path.isSimplified, !isRailAccurate { return .straight }
        // Рельсы есть, но линия упрощена или композер починил шипы.
        if path.isSimplified { return .schematic }
        guard let snapshot else { return .schematic }
        if snapshot.isSimplified || snapshot.hasApproximateStations || snapshot.gapCount > 0 {
            return .schematic
        }
        return .rails
    }
}

/// Чип точности: 11 pt semibold, радиус 6, поля 6/3 — те же размеры, что у
/// обвязки карты. Радиуса 6 в `Theme.Radius` нет (ближайшие 3 и 8), поэтому
/// число живёт здесь, а не в вью.
private enum MapAccuracyChipMetrics {
    static let font = Font.system(size: 11, weight: .semibold)
    static let radius: CGFloat = 6
    static let horizontal: CGFloat = Theme.Space.inline
    static let vertical: CGFloat = 3
}

/// Маленький чип в углу карты. У `rails` его нет.
struct MapAccuracyChip: View {
    let accuracy: MapAccuracy

    var body: some View {
        if accuracy.isVisible {
            Text(accuracy.title)
                .font(MapAccuracyChipMetrics.font)
                .foregroundColor(Theme.Color.accentText)
                .lineLimit(1)
                .padding(.horizontal, MapAccuracyChipMetrics.horizontal)
                .padding(.vertical, MapAccuracyChipMetrics.vertical)
                .background(
                    RoundedRectangle(
                        cornerRadius: MapAccuracyChipMetrics.radius,
                        style: .continuous
                    )
                    .fill(Theme.Color.accentSoft)
                )
                .accessibilityElement(children: .combine)
        }
    }
}

// MARK: - Composer

/// Снимок строится одинаково для карточки и для полноэкранного режима.
enum RouteMapComposer {

    /// Перегон длиннее этого почти наверняка означает одноимённую станцию из
    /// другого региона, а не реальный путь. Такие точки не вырезаем, а
    /// переставляем между соседями — линия остаётся непрерывной.
    static let maxHopKilometres: Double = 200

    /// Станция дальше этого от нарисованной линии — координата битая (одноимённая
    /// станция из другого региона или плохая интерполяция). Её точку и подпись не
    /// рисуем: пин «уезжал» на край карты, в сторону от маршрута.
    static let maxOffRouteKilometres: Double = 25

    /// Какая доля хорды должна быть «пустой», чтобы станцию считать шипом.
    /// Настоящие изгибы так не выглядят: у Саратов-1 на Сухой Карабулак→Татищево
    /// 27 км — это 30 % от хорды в 88 км, то есть город, а не опечатка.
    static let spikeDeviationRatio: Double = 0.35

    /// Станция ближе этого к настоящей железнодорожной линии — не шип, а
    /// реальный заезд в город (Саратов-1 стоит в 29 км от хорды соседей, но в
    /// 353 м от рельсов). Такие станции не переставляем: доля, камера и поезд
    /// считаются от её собственной точки, иначе разрез и перегон обрываются
    /// за десяток километров до станции.
    /// Станция в радиусе 5 км от линии вставляется вершиной: сглаживание и
    /// обходные пути не должны отрывать линию от точек станций.
    static let stationOnPathKilometres: Double = 5

    /// Концы линии подклеиваются к станциям тем же правилом, что в `RailLegStore`.
    /// Концы пути приклеиваются к первой и последней станции, если расходятся
    /// больше чем на 5 м. Рельсовый путь часто оканчивается на подъездных
    /// путях в сотнях метров от вокзала, и линия визуально «не доходила» до
    /// точки станции.
    static let stationSnapMetres: Double = 5

    /// Ближе этого к точке станции уже есть вершина линии — вставлять нечего.
    static let stationVertexMetres: Double = 25

    static func snapshot(
        runtime: TripRuntime,
        path: RoutePath?,
        scope: RouteMapPinScope = .all
    ) -> RouteMapSnapshot? {
        guard let route = path, route.points.count >= 2 else { return nil }
        let geometry = repairedRoute(runtime: runtime, route: route)
        let points = geometry.points
        let fractions = geometry.fractions
        let offRoute = geometry.offRouteKilometres

        // Линия непрерывна: битые точки переставлены в `repairedRoute`,
        // поэтому весь путь рисуется одним куском и разрывов нет.
        let layout = Layout.whole

        // Позиция считается по нынешнему перегону, а не по прогрессу всего
        // маршрута: иначе задержка и перегоны разной длины уводят точку.
        // Одна доля на всё: маркер и граница «пройдено/осталось» берут её
        // отсюда, поэтому цвет полосы всегда ровно под поездом.
        let placement = trainPlacement(
            runtime: runtime,
            points: points,
            fractions: fractions,
            offRouteKilometres: offRoute
        )
        let travelled = placement.fraction
        let train = placement.coordinate

        let segments: [RouteMapSegment] = layout.spans.compactMap { span in
            let segmentPath = slice(points, from: span.lower, to: span.upper)
            guard segmentPath.count >= 2 else { return nil }

            let passedEnd = min(max(travelled, span.lower), span.upper)
            let passed = slice(points, from: span.lower, to: passedEnd)
            let remaining = slice(points, from: passedEnd, to: span.upper)
            let drawn = smoothed(passed: passed, remaining: remaining)

            return RouteMapSegment(
                path: segmentPath,
                passed: passed,
                remaining: remaining,
                drawPath: drawn.path,
                drawPassed: drawn.passed,
                drawRemaining: drawn.remaining
            )
        }

        let lastIndex = runtime.trip.stations.indices.last
        let essential: Set<Int> = Set(
            [runtime.currentIndex, runtime.nextIndex, runtime.previousIndex, lastIndex]
                .compactMap { $0 }
        )

        var pins: [RouteMapPin] = []
        var hasApproximateStations = false
        for index in runtime.trip.stations.indices {
            guard fractions.indices.contains(index), let fraction = fractions[index] else { continue }
            // Станция далеко от линии: её точка встала бы в стороне от маршрута.
            // Флаг ставим до фильтра по scope — он про поездку, а не про карточку.
            if isOffRoute(index, offRouteKilometres: offRoute) {
                hasApproximateStations = true
                continue
            }
            // Точка станции ставится по её собственным координатам, а не по
            // проекции на линию: иначе, если рельсы обходят город, маркер
            // сползает к ближайшей точке пути (так «Саратов-1» уезжал под
            // Шевыревку). Проекция остаётся только запасным вариантом.
            let station = runtime.trip.stations[index]
            let stationPoint = station.coordinate
                ?? RouteGeometry.point(forStation: station.name).map {
                    Coordinate(latitude: $0.latitude, longitude: $0.longitude)
                }
            let point = stationPoint ?? coordinate(at: fraction, on: points)
            guard let point else { continue }
            if scope == .essential, !essential.contains(index) { continue }
            let anchor = index == runtime.currentIndex
                || index == runtime.nextIndex
                || index == lastIndex
            pins.append(
                RouteMapPin(
                    id: station.id,
                    name: station.name,
                    time: timeLabel(runtime: runtime, index: index, isCurrent: index == runtime.currentIndex),
                    coordinate: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude),
                    kind: kind(index: index, runtime: runtime, isTechnical: station.isTechnical),
                    order: index,
                    isAnchor: anchor,
                    // Карточка подписывает только опорные станции, полный экран —
                    // все (густота подписей решается по зуму в координаторе).
                    showsTitle: scope == .all || anchor
                )
            )
        }

        let camera = cameraSegment(
            runtime: runtime,
            fractions: fractions,
            points: points,
            spans: layout.spans,
            train: train
        )
        let drawn = segments.flatMap { $0.path }

        return RouteMapSnapshot(
            path: points,
            segments: segments,
            travelledFraction: travelled,
            pins: pins,
            train: train,
            wholeRect: mapRect(for: drawn, minimumMeters: 400),
            segmentRect: camera?.rect,
            segmentKey: camera?.key ?? "whole",
            currentStationName: runtime.currentStation?.name ?? runtime.nextStation?.name,
            nextStationName: runtime.nextStation?.name,
            stationFractions: fractions,
            countdown: runtime.countdown,
            isSimplified: route.isSimplified || geometry.repairedCount > 0,
            hasApproximateStations: hasApproximateStations,
            gapCount: layout.gapCount
        )
    }

    // MARK: Repair

    /// Линия после починки: точки для рисования и доли станций.
    /// `repairedCount` — сколько станций пришлось переставить.
    private struct RepairedRoute {
        let points: [Coordinate]
        let fractions: [Double?]
        /// Насколько координата станции врёт относительно нарисованной линии, км.
        /// `nil` — координаты нет.
        let offRouteKilometres: [Double?]
        let repairedCount: Int
    }

    /// Одноимённая станция из другого региона даёт скачок на тысячи километров.
    /// Такую точку не выкидываем (линия разорвётся), а ставим между соседями
    /// по расписанию — `RouteGeometry.sanitize` делает это для пути и для
    /// станций, поэтому пины и линия говорят об одном и том же месте.
    private static func repairedRoute(runtime: TripRuntime, route: RoutePath) -> RepairedRoute {
        let stations = runtime.trip.stations
        let resolved: [Coordinate?] = stations.map { CoordinateResolver.coordinate(for: $0) }
        let weights = scheduleWeights(runtime: runtime)

        var resolvedWeights: [Double] = []
        resolvedWeights.reserveCapacity(resolved.count)
        for (index, coordinate) in resolved.enumerated() where coordinate != nil {
            resolvedWeights.append(weights.indices.contains(index) ? weights[index] : Double(index))
        }

        let compact = resolved.compactMap { $0 }
        let fixedStations = RouteGeometry.sanitize(
            compact,
            weights: resolvedWeights,
            maxHopKilometres: maxHopKilometres
        )

        var stationCoordinates = resolved
        var cursor = 0
        for index in stations.indices where resolved[index] != nil {
            if fixedStations.points.indices.contains(cursor) {
                stationCoordinates[index] = fixedStations.points[cursor]
            }
            cursor += 1
        }

        // Прямая по станциям: вершины пути — это и есть станции (уже без шипов),
        // второй проход не нужен. Готовая геометрия (бандл, сеть) чинится по
        // своим вершинам, станции к ней только проецируются.
        let straightFromStations = route.isSimplified && compact.count == route.points.count
        let fixedPath: RouteGeometry.SanitizedPath
        if straightFromStations {
            fixedPath = fixedStations
        } else {
            fixedPath = RouteGeometry.sanitize(
                route.points,
                maxHopKilometres: maxHopKilometres
            )
        }

        // Шипы: станция торчит вбок от хорды соседей. На данных без реальной
        // полилинии (линия идёт по станциям) именно она и даёт «следующая
        // остановка ушла на 150 км в сторону». Настоящую линию не чиним:
        // станция рядом с рельсами — это заезд в город, а не сбитая координата.
        let spikes = repairChordSpikes(
            coordinates: stationCoordinates,
            weights: weights,
            railPath: straightFromStations ? nil : fixedPath.points
        )
        let effective = spikes.coordinates

        // Линия обязана доходить до точек станций: концы подклеиваем к первой и
        // последней станции, станцию рядом с линией вставляем вершиной.
        let points = anchored(
            straightFromStations ? effective.compactMap { $0 } : fixedPath.points,
            stations: stations
        )
        let repairedCount = max(
            max(fixedStations.repairedIndices.count, fixedPath.repairedIndices.count),
            spikes.spikeIndices.count
        )

        let fractions: [Double?]
        if repairedCount > 0 {
            // Доли считаем по переставленным координатам: проекция битой точки
            // на путь увела бы пин в чужой конец маршрута.
            let total = RouteGeometry.totalKilometres(points)
            fractions = effective.map { coordinate -> Double? in
                guard let coordinate else { return nil }
                return fraction(of: coordinate, on: points, totalKilometres: total)
            }
        } else {
            fractions = RouteGeometry.fractions(of: stations, on: points)
        }

        // Страховка: станция, которую починить не удалось, но которая всё равно
        // далеко от линии, точкой не рисуется. Переставленные шипы не меряем:
        // они уже лежат на хорде, и их подпись терять незачем.
        var offRouteKilometres = [Double?](repeating: nil, count: effective.count)
        for index in effective.indices where !spikes.spikeIndices.contains(index) {
            guard let coordinate = effective[index],
                  let projection = RouteGeometry.project(coordinate, onto: points) else { continue }
            offRouteKilometres[index] = projection.distanceMeters / 1000
        }

        return RepairedRoute(
            points: points,
            fractions: fractions,
            offRouteKilometres: offRouteKilometres,
            repairedCount: repairedCount
        )
    }

    // MARK: Chord spikes

    /// Точки станций после выправления шипов.
    private struct ChordSpikes {
        let coordinates: [Coordinate?]
        /// Станции, которые пришлось положить на хорду соседей.
        let spikeIndices: [Int]
    }

    /// Станция, торчащая вбок от хорды соседей, ломает линию сильнее, чем даёт
    /// настоящая география: пин уезжает в сторону, и следующая остановка
    /// кажется ушедшей на сотню километров. Такую точку кладём на хорду между
    /// соседями — по времени расписания, чтобы темп совпал с таймингом.
    ///
    /// Тест относительный: `deviation > spikeDeviationRatio * chordLength`
    /// оставляет настоящие изгибы. Первую и последнюю станции не двигаем (у них
    /// один сосед), станции без координат у соседей пропускаем.
    private static func repairChordSpikes(
        coordinates: [Coordinate?],
        weights: [Double],
        railPath: [Coordinate]? = nil
    ) -> ChordSpikes {
        guard coordinates.count >= 3 else {
            return ChordSpikes(coordinates: coordinates, spikeIndices: [])
        }

        // Станция, до которой от настоящих рельсов ближе `stationOnPathKilometres`,
        // не шип: это реальный заезд в город, и двигать её нельзя.
        let onRailPath: [Bool]
        if let railPath, railPath.count >= 2 {
            onRailPath = coordinates.map { coordinate in
                guard let coordinate,
                      let projection = RouteGeometry.project(coordinate, onto: railPath) else {
                    return false
                }
                return projection.distanceMeters <= stationOnPathKilometres * 1000
            }
        } else {
            onRailPath = [Bool](repeating: false, count: coordinates.count)
        }

        var result = coordinates
        var spikeIndices: [Int] = []

        // Два прохода: сдвинутая точка меняет хорды соседей, поэтому следующий
        // шип меряется уже по подправленной линии.
        for _ in 0..<2 {
            for index in 1..<(result.count - 1) {
                guard !onRailPath[index] else { continue }
                guard let point = result[index],
                      let previous = result[index - 1],
                      let next = result[index + 1] else { continue }

                let chord = RouteGeometry.distanceKilometres(previous, next)
                guard chord > 0 else { continue }

                let deviation = deviationKilometres(point, from: previous, to: next)
                guard deviation > maxOffRouteKilometres,
                      deviation > chord * spikeDeviationRatio else { continue }

                result[index] = RouteGeometry.interpolate(
                    previous,
                    next,
                    fraction: scheduleFraction(index: index, weights: weights)
                )
                spikeIndices.append(index)
            }
        }

        return ChordSpikes(coordinates: result, spikeIndices: spikeIndices)
    }

    /// Расстояние от точки до хорды соседей, км.
    private static func deviationKilometres(
        _ point: Coordinate,
        from previous: Coordinate,
        to next: Coordinate
    ) -> Double {
        guard let projection = RouteGeometry.project(point, onto: [previous, next]) else {
            return 0
        }
        return projection.distanceMeters / 1000
    }

    /// Доля по времени расписания между соседями: длинные стоянки не должны
    /// притягивать точку к одной из станций. Без времён — середина хорды.
    private static func scheduleFraction(index: Int, weights: [Double]) -> Double {
        guard weights.indices.contains(index - 1),
              weights.indices.contains(index),
              weights.indices.contains(index + 1) else { return 0.5 }

        let from = weights[index - 1]
        let to = weights[index + 1]
        guard to > from else { return 0.5 }
        return min(1, max(0, (weights[index] - from) / (to - from)))
    }

    /// Минуты от начала поездки — вес точки при починке. Без времени шагаем на
    /// минуту вперёд, чтобы порядок остался монотонным.
    private static func scheduleWeights(runtime: TripRuntime) -> [Double] {
        var weights: [Double] = []
        weights.reserveCapacity(runtime.trip.stations.count)
        var previous = 0.0

        for index in runtime.trip.stations.indices {
            let runtimeDate = runtime.stations.indices.contains(index)
                ? (runtime.stations[index].arrival ?? runtime.stations[index].departure)
                : nil
            let tripDate = runtime.trip.stations[index].arrival
                ?? runtime.trip.stations[index].departure
            let value = (runtimeDate ?? tripDate).map { $0.timeIntervalSince1970 / 60 }
                ?? (previous + 1)
            previous = max(previous, value)
            weights.append(previous)
        }
        return weights
    }

    // MARK: Station anchors

    /// Линия обязана доходить до точек станций.
    ///
    /// Концы подклеиваются к первой и последней станции тем же правилом, что в
    /// `RailLegStore` (60 м): снап на обходную линию оставлял станцию в стороне
    /// от нарисованного пути. Станция, которая лежит рядом с линией, но не
    /// является её вершиной, вставляется вершиной — иначе точка стоит на месте,
    /// а линия проходит мимо неё на сотни метров.
    private static func anchored(_ points: [Coordinate], stations: [Station]) -> [Coordinate] {
        guard points.count >= 2, !stations.isEmpty else { return points }

        var result = points
        if let first = stations.first.flatMap({ CoordinateResolver.coordinate(for: $0) }),
           let head = result.first,
           RouteGeometry.distanceMetres(head, first) > stationSnapMetres {
            result.insert(first, at: 0)
        }
        if let last = stations.last.flatMap({ CoordinateResolver.coordinate(for: $0) }),
           let tail = result.last,
           RouteGeometry.distanceMetres(tail, last) > stationSnapMetres {
            result.append(last)
        }
        return insertingStationVertices(result, stations: stations)
    }

    /// Вершина линии, поставленная ровно в точку станции.
    private struct StationVertex {
        let segment: Int
        let fraction: Double
        let coordinate: Coordinate
    }

    /// Станция, которая лежит рядом с линией, но не совпадает ни с одной её
    /// вершиной, вставляется вершиной на своё место по проекции. Доли станций
    /// считаются уже по новому пути, поэтому разрез и поезд остаются на месте.
    private static func insertingStationVertices(
        _ points: [Coordinate],
        stations: [Station]
    ) -> [Coordinate] {
        guard points.count >= 2 else { return points }
        let limit = stationOnPathKilometres * 1000

        var vertices: [StationVertex] = []
        for station in stations {
            guard let coordinate = CoordinateResolver.coordinate(for: station),
                  let projection = RouteGeometry.project(coordinate, onto: points),
                  projection.segmentIndex >= 0,
                  projection.segmentIndex + 1 < points.count else { continue }
            guard projection.distanceMeters <= limit else { continue }

            // Станция уже стоит вершиной: дубль только сломает линию.
            let toStart = RouteGeometry.distanceMetres(
                coordinate,
                points[projection.segmentIndex]
            )
            let toEnd = RouteGeometry.distanceMetres(
                coordinate,
                points[projection.segmentIndex + 1]
            )
            guard min(toStart, toEnd) > stationVertexMetres else { continue }

            vertices.append(
                StationVertex(
                    segment: projection.segmentIndex,
                    fraction: min(max(projection.fraction, 0), 1),
                    coordinate: coordinate
                )
            )
        }
        guard !vertices.isEmpty else { return points }

        vertices.sort { lhs, rhs in
            lhs.segment == rhs.segment ? lhs.fraction < rhs.fraction : lhs.segment < rhs.segment
        }

        var result: [Coordinate] = []
        result.reserveCapacity(points.count + vertices.count)
        var cursor = 0
        for segment in 0..<(points.count - 1) {
            result.append(points[segment])
            while cursor < vertices.count, vertices[cursor].segment == segment {
                result.append(vertices[cursor].coordinate)
                cursor += 1
            }
        }
        result.append(points[points.count - 1])
        return result
    }

    // MARK: Helpers

    /// Где поезд стоит сейчас. Единственный честный источник — расписание
    /// текущего перегона: время от отправления текущей станции до прибытия
    /// следующей, разложенное по долям этих двух станций на полилинии.
    /// Прогресс по всему маршруту для этого не годится: он не знает ни про
    /// перегоны разной длины, ни про сдвиг из-за задержки.
    ///
    /// Разрывов в линии больше нет: битые точки переставлены на место, поэтому
    /// перегон всегда есть по чему провести — честное время работает везде.
    static func trainFraction(
        runtime: TripRuntime,
        fractions: [Double?],
        offRouteKilometres: [Double?] = []
    ) -> Double {
        let stations = runtime.trip.stations

        if case .finished = runtime.phase {
            return fractions.compactMap { $0 }.last ?? 1
        }

        guard let current = runtime.currentIndex,
              stations.indices.contains(current),
              fractions.indices.contains(current),
              let from = fractions[current] else {
            return 0
        }

        // Стоянка: nextIndex указывает на ту же станцию, поезд у её точки.
        guard let next = runtime.nextIndex,
              next != current,
              stations.indices.contains(next),
              fractions.indices.contains(next),
              let nextFraction = fractions[next] else {
            return from
        }

        // Доля следующей станции — всегда проекция на линию (её считает
        // `repairedRoute`), даже если координата ушла на сотню километров:
        // поезд идёт по нарисованному пути, а не к сырой точке. Битая станция
        // могла спроецироваться позади поезда — тогда он ждёт её на месте,
        // а не пятится назад.
        let nextIsOffRoute = isOffRoute(next, offRouteKilometres: offRouteKilometres)
        let to = nextIsOffRoute ? max(nextFraction, from) : nextFraction

        guard let departedAt = departureTime(runtime, at: current),
              let arrivesAt = arrivalTime(runtime, at: next),
              arrivesAt > departedAt else {
            return from
        }

        let elapsed = runtime.now.timeIntervalSince(departedAt)
        let duration = arrivesAt.timeIntervalSince(departedAt)
        let time = min(max(elapsed / duration, 0), 1)
        return from + (to - from) * time
    }

    /// Положение поезда на пути: доля и координата из одного расчёта.
    private struct TrainPlacement {
        let fraction: Double
        let coordinate: Coordinate?
        /// Доля уточнена проекцией на полилинию. `false` — проекции нет,
        /// работает расписание.
        let isProjected: Bool
    }

    /// Единственный источник доли поезда: и маркер, и разрез линии берут её
    /// отсюда. Доля по расписанию даёт грубую точку, проекция этой точки на
    /// полилинию переводит её в километры пути — по ним же режется линия,
    /// поэтому цветная граница ложится ровно под маркер, а не рядом.
    private static func trainPlacement(
        runtime: TripRuntime,
        points: [Coordinate],
        fractions: [Double?],
        offRouteKilometres: [Double?]
    ) -> TrainPlacement {
        let scheduled = trainFraction(
            runtime: runtime,
            fractions: fractions,
            offRouteKilometres: offRouteKilometres
        )
        let fallback = TrainPlacement(
            fraction: scheduled,
            coordinate: coordinate(at: scheduled, on: points),
            isProjected: false
        )

        guard points.count >= 2, let point = fallback.coordinate else { return fallback }

        let total = RouteGeometry.totalKilometres(points)
        guard let projected = fraction(of: point, on: points, totalKilometres: total) else {
            return fallback
        }
        // Проекция может ускакать только на самопересечении линии: такая
        // доля врёт, и расписание надёжнее.
        guard abs(projected - scheduled) < 0.2 else { return fallback }

        return TrainPlacement(
            fraction: projected,
            coordinate: coordinate(at: projected, on: points) ?? point,
            isProjected: true
        )
    }

    /// Станция стоит дальше `maxOffRouteKilometres` от линии — координата битая.
    private static func isOffRoute(_ index: Int, offRouteKilometres: [Double?]) -> Bool {
        guard offRouteKilometres.indices.contains(index),
              let offset = offRouteKilometres[index] else { return false }
        return offset > maxOffRouteKilometres
    }

    /// Времена уже со сдвигом задержки — берём их из runtime, не из расписания.
    /// Если отправления нет (редкий случай в расписании), годится прибытие:
    /// иначе поезд застрял бы на станции на весь перегон.
    private static func departureTime(_ runtime: TripRuntime, at index: Int) -> Date? {
        if runtime.stations.indices.contains(index) {
            return runtime.stations[index].departure ?? runtime.stations[index].arrival
        }
        guard runtime.trip.stations.indices.contains(index) else { return nil }
        let station = runtime.trip.stations[index]
        return station.departure ?? station.arrival
    }

    private static func arrivalTime(_ runtime: TripRuntime, at index: Int) -> Date? {
        if runtime.stations.indices.contains(index) {
            return runtime.stations[index].arrival ?? runtime.stations[index].departure
        }
        guard runtime.trip.stations.indices.contains(index) else { return nil }
        let station = runtime.trip.stations[index]
        return station.arrival ?? station.departure
    }

    static func travelledFraction(runtime: TripRuntime, fractions: [Double?]) -> Double {
        trainFraction(runtime: runtime, fractions: fractions)
    }

    private static func kind(index: Int, runtime: TripRuntime, isTechnical: Bool) -> RouteMapPin.Kind {
        if isTechnical { return .technical }
        if index == runtime.currentIndex { return .current }
        if index == runtime.nextIndex { return .next }
        if runtime.stations.indices.contains(index), runtime.stations[index].status == .passed {
            return .passed
        }
        return .upcoming
    }

    /// Часы станции для подписи и каллаута: у текущей важно отправление
    /// (поезд ещё стоит), у остальных — прибытие. Времена берём из runtime,
    /// чтобы задержка была уже учтена.
    private static func timeLabel(runtime: TripRuntime, index: Int, isCurrent: Bool) -> String? {
        guard runtime.trip.stations.indices.contains(index) else { return nil }
        let station = runtime.trip.stations[index]

        let date: Date?
        if runtime.stations.indices.contains(index) {
            let live = runtime.stations[index]
            date = isCurrent
                ? (live.departure ?? live.arrival)
                : (live.arrival ?? live.departure)
        } else {
            date = isCurrent
                ? (station.departure ?? station.arrival)
                : (station.arrival ?? station.departure)
        }
        return date.map { TripFormat.clock($0, in: station.timeZone) }
    }

    // MARK: Drawn geometry

    /// Линия целиком, одним куском. Разрывов нет: битые станции переставлены
    /// `RouteGeometry.sanitize`, поэтому `gapCount` всегда 0, а поле осталось
    /// ради полноэкранной шапки и старого API.
    private struct Layout {
        let spans: [(lower: Double, upper: Double)]
        let gapCount: Int

        static let whole = Layout(spans: [(0, 1)], gapCount: 0)
    }

    /// Кусок пути между двумя долями: сохраняет реальные вершины полилинии.
    private static func slice(_ path: [Coordinate], from: Double, to: Double) -> [Coordinate] {
        let lower = min(max(from, 0), 1)
        let upper = min(max(to, 0), 1)
        guard path.count >= 2, upper - lower > 1e-9 else { return [] }

        let total = RouteGeometry.totalKilometres(path)
        guard total > 0 else { return [] }

        let startTarget = total * lower
        let endTarget = total * upper
        var travelled = 0.0
        var result: [Coordinate] = []

        for index in 0..<(path.count - 1) {
            let a = path[index]
            let b = path[index + 1]
            let segment = RouteGeometry.distanceKilometres(a, b)
            let segmentEnd = travelled + segment

            if segmentEnd > startTarget && travelled < endTarget {
                let localStart = segment > 0 ? min(max((startTarget - travelled) / segment, 0), 1) : 0
                let localEnd = segment > 0 ? min(max((endTarget - travelled) / segment, 0), 1) : 0
                let first = RouteGeometry.interpolate(a, b, fraction: localStart)
                if result.last.map({ !same($0, first) }) ?? true {
                    result.append(first)
                }
                if localEnd > localStart + 1e-9 {
                    result.append(RouteGeometry.interpolate(a, b, fraction: localEnd))
                }
            }
            travelled = segmentEnd
        }
        return result
    }

    private static func same(_ lhs: Coordinate, _ rhs: Coordinate) -> Bool {
        abs(lhs.latitude - rhs.latitude) < 1e-9 && abs(lhs.longitude - rhs.longitude) < 1e-9
    }

    // MARK: Smoothing

    /// Сколько проходов закругления получает нарисованная линия. Острые углы
    /// между станциями читались как зигзаг; два прохода превращают их в
    /// спокойные изгибы, но не «срезают» маршрут.
    /// Один проход Чаикина: линия перестаёт быть «рубленой», но не уезжает
    /// от реального пути. Концы участков возвращаются на место в `smoothed`.
    private static let smoothingPasses = 1

    /// Каким шагом уплотняем путь перед сглаживанием, км. Chaikin срезает угол
    /// пропорционально длине соседних звеньев: на стокилометровом перегоне
    /// сглаживание увело бы линию от точек станций на десяток километров.
    /// После уплотнения закругление выходит радиусом в несколько километров —
    /// угол мягкий, а точки станций остаются на линии.
    private static let smoothingStepKilometres: Double = 15

    /// Потолок числа вершин перед сглаживанием: очень длинный маршрут не должен
    /// раздувать полилинию, поэтому шаг на нём растёт.
    private static let maxSmoothingVertices = 300

    /// Куски для рисования со сглаженными углами и целая линия для подложки.
    ///
    /// Половины режутся по настоящему пути и сглаживаются по отдельности:
    /// Chaikin не трогает концы, поэтому стык остаётся ровно под точкой поезда,
    /// а доли станций и интерполяция поезда считаются по несглаженному пути.
    /// Подложка собирается из тех же половин — иначе на изгибе кайма разошлась
    /// бы с цветной линией.
    private static func smoothed(
        passed: [Coordinate],
        remaining: [Coordinate]
    ) -> (path: [Coordinate], passed: [Coordinate], remaining: [Coordinate]) {
        var drawPassed = RouteGeometry.chaikin(densified(passed), iterations: smoothingPasses)
        var drawRemaining = RouteGeometry.chaikin(densified(remaining), iterations: smoothingPasses)

        // Чаикин срезает углы и подтягивает крайние точки внутрь: линия
        // переставала доходить до станции. Возвращаем концы на место —
        // сглаживание не должно отрывать путь от точек станций.
        if let first = passed.first, !drawPassed.isEmpty { drawPassed[0] = first }
        if let last = passed.last, !drawPassed.isEmpty { drawPassed[drawPassed.count - 1] = last }
        if let first = remaining.first, !drawRemaining.isEmpty { drawRemaining[0] = first }
        if let last = remaining.last, !drawRemaining.isEmpty {
            drawRemaining[drawRemaining.count - 1] = last
        }

        var path = drawPassed
        var overlap = 0
        if let last = path.last, let first = drawRemaining.first, same(last, first) {
            overlap = 1
        }
        path.append(contentsOf: drawRemaining.dropFirst(overlap))

        return (path: path, passed: drawPassed, remaining: drawRemaining)
    }

    /// Путь с промежуточными вершинами не реже чем через `smoothingStepKilometres`.
    /// Исходные вершины остаются на месте, добавляются только точки между ними.
    private static func densified(_ path: [Coordinate]) -> [Coordinate] {
        guard path.count > 1 else { return path }
        let total = RouteGeometry.totalKilometres(path)
        guard total > 0 else { return path }

        let step = max(smoothingStepKilometres, total / Double(maxSmoothingVertices))
        var result: [Coordinate] = []
        result.reserveCapacity(maxSmoothingVertices * 2)
        result.append(path[0])

        for index in 1..<path.count {
            let from = path[index - 1]
            let to = path[index]
            let segment = RouteGeometry.distanceKilometres(from, to)
            let pieces = max(1, Int((segment / step).rounded(.up)))
            for piece in 1..<pieces {
                result.append(
                    RouteGeometry.interpolate(
                        from,
                        to,
                        fraction: Double(piece) / Double(pieces)
                    )
                )
            }
            result.append(to)
        }
        return result
    }

    /// Доля пути, на которой лежит точка (по проекции на полилинию).
    private static func fraction(
        of point: Coordinate,
        on path: [Coordinate],
        totalKilometres: Double
    ) -> Double? {
        guard path.count >= 2, totalKilometres > 0 else { return nil }
        guard let projection = RouteGeometry.project(point, onto: path),
              projection.segmentIndex >= 0,
              projection.segmentIndex + 1 < path.count else { return nil }

        var travelled = 0.0
        if projection.segmentIndex > 0 {
            for index in 0..<projection.segmentIndex {
                travelled += RouteGeometry.distanceKilometres(path[index], path[index + 1])
            }
        }
        let segment = RouteGeometry.distanceKilometres(
            path[projection.segmentIndex],
            path[projection.segmentIndex + 1]
        )
        travelled += segment * min(max(projection.fraction, 0), 1)
        return min(1, max(0, travelled / totalKilometres))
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

    /// Перегон «текущая → следующая», но только по нарисованным кускам.
    /// `nil`, если перегона нет, станций меньше трёх или перегон выкинут.
    private static func cameraSegment(
        runtime: TripRuntime,
        fractions: [Double?],
        points: [Coordinate],
        spans: [(lower: Double, upper: Double)],
        train: Coordinate?
    ) -> (rect: MKMapRect, key: String)? {
        guard runtime.trip.stations.count >= 3 else { return nil }
        guard let current = runtime.currentIndex,
              let next = runtime.nextIndex,
              current != next,
              fractions.indices.contains(current),
              fractions.indices.contains(next),
              let from = fractions[current],
              let to = fractions[next] else { return nil }

        let lower = min(from, to)
        let upper = max(from, to)

        var coordinates: [Coordinate] = []
        for span in spans where span.upper > lower && span.lower < upper {
            coordinates.append(contentsOf: slice(
                points,
                from: max(lower, span.lower),
                to: min(upper, span.upper)
            ))
        }
        guard coordinates.count >= 2 else { return nil }
        if let train { coordinates.append(train) }

        guard let rect = mapRect(for: coordinates, minimumMeters: 6_000) else { return nil }
        return (rect, "segment:\(current)-\(next)")
    }

    /// Прямоугольник точек; короткие отрезки принудительно расширяем.
    static func mapRect(for points: [Coordinate], minimumMeters: Double) -> MKMapRect? {
        guard let first = points.first else { return nil }

        var rect = MKMapRect.null
        for point in points {
            let mapPoint = MKMapPoint(
                CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
            )
            rect = rect.union(MKMapRect(x: mapPoint.x, y: mapPoint.y, width: 0, height: 0))
        }
        guard !rect.isNull else { return nil }

        let minimum = minimumMeters * MKMapPointsPerMeterAtLatitude(first.latitude)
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

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var loader = RouteGeometryLoader.shared
    /// Обозначения карты Apple: значки POI и дома. Тумблер в настройках,
    /// на наши точки и подписи не влияет.
    @AppStorage(StorageKey.mapLabels) private var showsMapAnnotations = false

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

    private var palette: RouteMapPalette {
        RouteMapPalette(style: colorScheme == .dark ? .dark : .light)
    }

    /// Отступы камеры: воздух сверху под подписи станций, снизу — кнопка
    /// «на весь экран», по бокам — подписи не должны липнуть к краю.
    private var insets: UIEdgeInsets {
        UIEdgeInsets(top: 56, left: 40, bottom: 40, right: 40)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)

        ZStack {
            if let snapshot = RouteMapComposer.snapshot(
                runtime: runtime,
                path: loader.path,
                scope: .essential
            ) {
                mapLayer
                if !interactive, onOpen != nil {
                    tapCatcher
                }
                chrome(snapshot)
            } else if loader.isLoading {
                RouteMapLoading()
            } else {
                RouteMapPlaceholder()
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(Theme.Color.bgSecondary)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Color.borderSubtle, lineWidth: 1))
        .contentShape(shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Карта маршрута")
        .onAppear { loader.load(trip: runtime.trip) }
        .onChangeCompat(of: runtime.trip.id) { _ in loader.load(trip: runtime.trip) }
    }

    // MARK: Layers

    /// Раз в секунду карта пересобирает снимок и двигает точку поезда.
    private var mapLayer: some View {
        TimelineView(.periodic(from: runtime.now, by: 1)) { _ in
            RouteMapSurface(
                snapshot: RouteMapComposer.snapshot(
                    runtime: runtime,
                    path: loader.path,
                    scope: .essential
                ),
                interactive: interactive,
                followsSegment: true,
                focusTick: 0,
                fitTick: 0,
                insets: insets,
                colorScheme: colorScheme,
                reduceMotion: reduceMotion,
                showsMapAnnotations: showsMapAnnotations,
                // Карточка небольшая: больше двенадцати подписей в ней не бывает.
                maxLabels: 12,
                onSelectStation: onSelectStation
            )
            // Линия живёт только внутри карты: за скруглением и под кнопкой
            // её не видно, а не «наезжает» на обвязку карточки.
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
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

    /// На карточке сверху только чип точности (когда линия приблизительная):
    /// подписи станций убраны — карта говорит сама за себя.
    private func chrome(_ snapshot: RouteMapSnapshot) -> some View {
        ZStack(alignment: .topLeading) {
            MapAccuracyChip(accuracy: accuracy(snapshot))
                .padding(Theme.Space.m)
                // Чип не перехватывает тап: по карточке он по-прежнему открывает карту.
                .allowsHitTesting(false)

            if onOpen != nil {
                expandButton
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                    .padding(Theme.Space.m)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Точность считаем от загруженного пути и от того, что композер починил.
    private func accuracy(_ snapshot: RouteMapSnapshot) -> MapAccuracy {
        MapAccuracy.resolve(
            path: loader.path,
            isRailAccurate: loader.isRailAccurate,
            snapshot: snapshot
        )
    }

    private var expandButton: some View {
        Button {
            Haptics.selection()
            onOpen?()
        } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(uiColor: palette.label))
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color(uiColor: palette.bgSecondary)))
                .overlay(Circle().strokeBorder(Color(uiColor: palette.border), lineWidth: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Открыть карту на весь экран")
    }
}

// MARK: - Loading

/// Пока геометрия грузится — ровная плашка вместо пугающей пустоты.
struct RouteMapLoading: View {
    var body: some View {
        ZStack {
            Theme.Color.bgSecondary
            Text("Загружаем маршрут…")
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Загружаем маршрут…")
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

            Text("Маршрут недоступен")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.Color.textSecondary)

            Text("Нет координат станций")
                .font(Theme.Typo.micro)
                .foregroundStyle(Theme.Color.textTertiary)
                .multilineTextAlignment(.center)
        }
        .padding(Theme.Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Color.bgSecondary)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Surface

/// Обёртка MapKit: линия, станции и поезд. Карточка и полный экран
/// отличаются только интерактивностью, отступами камеры и колбэками.
struct RouteMapSurface: UIViewRepresentable {
    let snapshot: RouteMapSnapshot?
    let interactive: Bool
    let followsSegment: Bool
    let focusTick: Int
    let fitTick: Int
    let insets: UIEdgeInsets
    /// Оставлен для вызовов и обвязки: сама карта всегда тёмная (см. makeUIView).
    let colorScheme: ColorScheme
    let reduceMotion: Bool
    /// Обозначения карты Apple: значки POI, дома. Пробки, компас и масштаб
    /// выключены всегда — это обвязка, а не данные.
    let showsMapAnnotations: Bool
    /// Максимум подписей на карте: у карточки 12, у полного экрана — без лимита.
    let maxLabels: Int
    let selection: RouteMapSelection?
    let onSelectStation: ((UUID) -> Void)?
    let onOpenStation: ((UUID) -> Void)?
    let onClearSelection: (() -> Void)?
    let onUserInteraction: (() -> Void)?

    init(
        snapshot: RouteMapSnapshot?,
        interactive: Bool,
        followsSegment: Bool,
        focusTick: Int,
        fitTick: Int,
        insets: UIEdgeInsets,
        colorScheme: ColorScheme,
        reduceMotion: Bool = false,
        showsMapAnnotations: Bool = true,
        maxLabels: Int = .max,
        selection: RouteMapSelection? = nil,
        onSelectStation: ((UUID) -> Void)? = nil,
        onOpenStation: ((UUID) -> Void)? = nil,
        onClearSelection: (() -> Void)? = nil,
        onUserInteraction: (() -> Void)? = nil
    ) {
        self.snapshot = snapshot
        self.interactive = interactive
        self.followsSegment = followsSegment
        self.focusTick = focusTick
        self.fitTick = fitTick
        self.insets = insets
        self.colorScheme = colorScheme
        self.reduceMotion = reduceMotion
        self.showsMapAnnotations = showsMapAnnotations
        self.maxLabels = maxLabels
        self.selection = selection
        self.onSelectStation = onSelectStation
        self.onOpenStation = onOpenStation
        self.onClearSelection = onClearSelection
        self.onUserInteraction = onUserInteraction
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> MKMapView {
        let map = RouteMapView(frame: .zero)
        map.delegate = context.coordinator

        // Карта тёмная всегда: подложка своя, и светлая схема тут просто врёт.
        // UI-обвязка вокруг остаётся тем, что выбрал пользователь.
        map.overrideUserInterfaceStyle = .dark

        // Подложка карты — тёмные тайлы поверх карты Apple: пока тайлов нет,
        // видна тёмная карта Apple, а не белая пустота.
        map.backgroundColor = RouteMapPalette(style: .dark).bgSecondary

        // Базовая карта Apple в тёмном оформлении: без сторонних тайлов.
        map.mapType = .standard
        map.showsUserLocation = false
        applyMapAnnotations(showsMapAnnotations, to: map)

        context.coordinator.map = map
        context.coordinator.attach(to: map)
        context.coordinator.appliedMapAnnotations = showsMapAnnotations
        return map
    }

    func updateUIView(_ map: MKMapView, context: Context) {
        let coordinator = context.coordinator
        coordinator.map = map
        coordinator.interactive = interactive
        coordinator.followsSegment = followsSegment
        coordinator.reduceMotion = reduceMotion
        coordinator.maxLabels = maxLabels
        coordinator.onSelectStation = onSelectStation
        coordinator.onOpenStation = onOpenStation
        coordinator.onClearSelection = onClearSelection
        coordinator.onUserInteraction = onUserInteraction

        // Тёмная всегда — см. makeUIView: подложка задана тайлами.
        map.overrideUserInterfaceStyle = .dark
        map.isZoomEnabled = interactive
        map.isScrollEnabled = interactive
        map.isRotateEnabled = false
        map.isPitchEnabled = false

        // Тумблер «Обозначения карты» меняется на живую, без пересборки вью.
        if coordinator.appliedMapAnnotations != showsMapAnnotations {
            coordinator.appliedMapAnnotations = showsMapAnnotations
            applyMapAnnotations(showsMapAnnotations, to: map)
        }

        coordinator.sync(
            map: map,
            snapshot: snapshot,
            followsSegment: followsSegment,
            focusTick: focusTick,
            fitTick: fitTick,
            insets: insets,
            selection: selection
        )
    }

    /// Обозначения карты Apple: значки POI и дома. Пробки, компас, масштаб и
    /// наклон не включаются никогда — это обвязка, а не данные. Конфигурацию
    /// собираем заново: так фильтр гарантированно доезжает до карты.
    private func applyMapAnnotations(_ shows: Bool, to map: MKMapView) {
        let configuration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        configuration.pointOfInterestFilter = shows ? .includingAll : .excludingAll
        configuration.showsTraffic = false
        map.preferredConfiguration = configuration

        map.pointOfInterestFilter = shows ? .includingAll : .excludingAll
        map.showsBuildings = shows
        map.showsTraffic = false
        map.showsCompass = false
        map.showsScale = false
        map.isRotateEnabled = false
        map.isPitchEnabled = false
    }

    static func dismantleUIView(_ map: MKMapView, coordinator: Coordinator) {
        map.delegate = nil
        map.removeAnnotations(map.annotations)
        map.removeOverlays(map.overlays)
        coordinator.map = nil
        coordinator.cancelLabelWork()
        coordinator.onSelectStation = nil
        coordinator.onOpenStation = nil
        coordinator.onClearSelection = nil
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

    final class Coordinator: NSObject, MKMapViewDelegate, UIGestureRecognizerDelegate {
        weak var map: MKMapView?
        /// Тёмные тайлы подложки: живут весь срок карты, не пересоздаются.
        var onSelectStation: ((UUID) -> Void)?
        var onOpenStation: ((UUID) -> Void)?
        var onClearSelection: (() -> Void)?
        var onUserInteraction: (() -> Void)?
        var interactive = false
        var followsSegment = false
        var reduceMotion = false
        /// Потолок подписей: карточка не подписывает больше 12 станций,
        /// полный экран — сколько влезет без наложений.
        var maxLabels = Int.max
        /// Последнее применённое значение «Обозначения карты»: пересобираем
        /// конфигурацию только когда тумблер реально поменялся.
        var appliedMapAnnotations: Bool?

        private var appliedPath: [Coordinate]?
        private var appliedSegmentPaths: [[Coordinate]] = []
        private var appliedSplit: Double = -1
        private var appliedPins: [RouteMapPin] = []
        /// Был ли в прошлом кадре поезд: смена «есть/нет» пересобирает линию,
        /// чтобы разрез и маркер всегда появлялись и исчезали вместе.
        private var appliedHasTrain: Bool?
        private var revealed: Set<UUID> = []
        private var appliedSelection: RouteMapSelection?
        private var calloutAnnotation: StationCalloutAnnotation?
        private var trainAnnotation: TrainAnnotation?
        private var fittedKey: String?
        private var pendingRect: MKMapRect?
        private var pendingKey: String?
        private var pendingInsets: UIEdgeInsets = .zero
        private var lastPath: [Coordinate]?
        private var lastFocusTick: Int?
        private var lastFitTick: Int?
        private var expectedRegion: MKCoordinateRegion?
        private var hasAppliedCamera = false
        /// true, пока не придёт колбэк от нашей же смены камеры.
        private var ignoreNextRegionChange = false
        /// Прямоугольник всего маршрута: по нему считается зум для подписей.
        private var routeRect: MKMapRect?
        /// Отложенный пересчёт подписей: при пинче он идёт не чаще 0.15 с.
        private var labelWork: DispatchWorkItem?

        // MARK: Label density

        /// Маршрут занимает меньше 40 % кадра — подписываем только текущую,
        /// следующую и конечную: с высоты остальные слились бы в кашу.
        private static let anchorsSpanRatio: CGFloat = 2.5
        /// Кадр показывает не больше 1.2 маршрута по большей оси — это близкий
        /// зум, подписываем всё видимое.
        private static let denseSpanRatio: CGFloat = 1.2
        /// Сдвиг границы «пройдено/осталось» на экране, pt: меньше этого
        /// линию не пересобираем, больше — цветная полоса догоняет поезд.
        private static let splitTolerancePoints: CGFloat = 0.5
        /// Задержка пересчёта подписей во время смены кадра, с.
        private static let labelDebounce: TimeInterval = 0.2
        /// Минимальный отступ камеры от края карты, pt.
        private static let minCameraInset: CGFloat = 12

        private enum LabelDensity {
            /// Далеко: только опорные станции.
            case anchors
            /// Средний зум: каждая вторая видимая станция по порядку маршрута.
            case spaced
            /// Близкий зум: подписано всё видимое, прячем только настоящие наложения.
            case dense
        }

        // MARK: Attach

        func attach(to map: MKMapView) {
            (map as? RouteMapView)?.onLayout = { [weak self, weak map] in
                guard let self, let map, self.pendingRect != nil else { return }
                // Вписываем кадр после раскладки, вне её собственного прохода.
                DispatchQueue.main.async {
                    self.applyPendingCamera(map: map)
                }
            }

            let tap = UITapGestureRecognizer(target: self, action: #selector(handleMapTap(_:)))
            tap.cancelsTouchesInView = false
            tap.delegate = self
            map.addGestureRecognizer(tap)
        }

        // MARK: Sync

        func sync(
            map: MKMapView,
            snapshot: RouteMapSnapshot?,
            followsSegment: Bool,
            focusTick: Int,
            fitTick: Int,
            insets: UIEdgeInsets,
            selection: RouteMapSelection?
        ) {
            guard let snapshot else {
                clear(map)
                return
            }

            lastPath = snapshot.path
            routeRect = snapshot.wholeRect

            let pathChanged = appliedPath != snapshot.path
            let geometryChanged = pathChanged || segmentPathsChanged(snapshot.segments)
            // Разрез и маркер — одно целое: появление/исчезновение поезда тоже
            // пересобирает линию.
            let hasTrain = snapshot.train != nil
            // Граница «пройдено/осталось» двигается вместе с поездом: решаем
            // не по доле пути, а по её сдвигу на экране в точках.
            let splitMoved = geometryChanged
                || appliedHasTrain != hasTrain
                || splitMovedOnScreen(map: map, snapshot: snapshot)

            if pathChanged {
                appliedPath = snapshot.path
                appliedPins = []
                revealed.removeAll()
                removeCallout(map: map)
                appliedSelection = nil
                // Новая геометрия (в том числе другая поездка) — вписываем заново,
                // даже если перегон остался тем же по счёту.
                fittedKey = nil
            }

            // Линия пропала с карты (оверлеи сняты снаружи — например, после
            // смены конфигурации тайлов или в первом кадре до раскладки):
            // возвращаем её, не дожидаясь сдвига разреза. Карточка
            // неинтерактивна, но линию она обязана рисовать всегда.
            // Композер может не нарезать ни одного сегмента (вырожденный
            // путь), а оверлеи — потеряться после пересоздания вью. В обоих
            // случаях линию надо вернуть: путь у нас есть.
            let lostLines = !snapshot.path.isEmpty
                && (snapshot.segments.isEmpty || !map.overlays.contains { $0 is MKPolyline })

            if splitMoved || lostLines {
                appliedSegmentPaths = snapshot.segments.map { $0.path }
                appliedSplit = snapshot.travelledFraction
                appliedHasTrain = hasTrain
                rebuildOverlays(map: map, snapshot: snapshot)
            }

            if pathChanged || appliedPins != snapshot.pins {
                appliedPins = snapshot.pins
                rebuildStations(map: map, pins: snapshot.pins)
            }

            moveTrain(map: map, to: snapshot.train)
            applySelection(map, selection)
            applyLabelVisibility(map)

            let focusChanged = lastFocusTick.map { $0 != focusTick } ?? false
            let fitChanged = lastFitTick.map { $0 != fitTick } ?? false
            lastFocusTick = focusTick
            lastFitTick = fitTick

            guard let rect = snapshot.cameraRect else { return }

            if fitChanged {
                apply(
                    camera: snapshot.wholeRect ?? rect,
                    key: "whole",
                    map: map,
                    insets: insets
                )
            } else if focusChanged {
                // Держим ключ перегона, чтобы следующий тик не отъехал обратно.
                fittedKey = snapshot.segmentKey
                focusTrain(map: map, snapshot: snapshot, animated: !reduceMotion)
            } else if followsSegment, fittedKey != snapshot.segmentKey {
                apply(camera: rect, key: snapshot.segmentKey, map: map, insets: insets)
            }
        }

        private func clear(_ map: MKMapView) {
            labelWork?.cancel()
            labelWork = nil
            routeRect = nil
            removeRouteLines(map)
            if !map.annotations.isEmpty { map.removeAnnotations(map.annotations) }
            trainAnnotation = nil
            calloutAnnotation = nil
            appliedSelection = nil
            appliedPath = nil
            appliedSegmentPaths = []
            appliedSplit = -1
            appliedHasTrain = nil
            appliedPins = []
            revealed.removeAll()
            fittedKey = nil
            pendingRect = nil
            pendingKey = nil
            expectedRegion = nil
            hasAppliedCamera = false
        }

        // MARK: Camera

        private func canFit(_ map: MKMapView) -> Bool {
            map.bounds.width >= 1 && map.bounds.height >= 1
        }

        private func apply(camera rect: MKMapRect, key: String, map: MKMapView, insets: UIEdgeInsets) {
            guard canFit(map) else {
                pendingRect = rect
                pendingKey = key
                pendingInsets = insets
                return
            }
            let animated = fittedKey != nil && !reduceMotion
            fittedKey = key
            applyCamera(map: map, rect: rect, insets: insets, animated: animated)
        }

        private func applyPendingCamera(map: MKMapView) {
            guard let rect = pendingRect, canFit(map) else { return }
            let key = pendingKey ?? fittedKey ?? "whole"
            pendingRect = nil
            pendingKey = nil
            fittedKey = key
            applyCamera(map: map, rect: rect, insets: pendingInsets, animated: false)
        }

        private func applyCamera(map: MKMapView, rect: MKMapRect, insets: UIEdgeInsets, animated: Bool) {
            ignoreNextRegionChange = true
            // Минимум 12 pt от края: линия и подписи не прилипают к обвязке,
            // карта обрезает всё, что ушло за кадр.
            let padding = UIEdgeInsets(
                top: max(insets.top, Self.minCameraInset),
                left: max(insets.left, Self.minCameraInset),
                bottom: max(insets.bottom, Self.minCameraInset),
                right: max(insets.right, Self.minCameraInset)
            )
            map.setVisibleMapRect(rect, edgePadding: padding, animated: animated)
            expectedRegion = map.region
            hasAppliedCamera = true
            // Подписи зависят от зума: после вписывания кадра пересчитываем сразу.
            applyLabelVisibility(map)
        }

        private func focusTrain(map: MKMapView, snapshot: RouteMapSnapshot, animated: Bool) {
            guard let train = snapshot.train else {
                if let rect = snapshot.cameraRect {
                    applyCamera(map: map, rect: rect, insets: .zero, animated: animated)
                }
                return
            }

            let coordinate = CLLocationCoordinate2D(latitude: train.latitude, longitude: train.longitude)
            let span = MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
            map.setRegion(MKCoordinateRegion(center: coordinate, span: span), animated: animated)
            expectedRegion = map.region
            ignoreNextRegionChange = true
            hasAppliedCamera = true
        }

        // MARK: Overlays

        private func rebuildOverlays(map: MKMapView, snapshot: RouteMapSnapshot) {
            // Тайлы не трогаем: они живут весь срок карты, а не один тик.
            removeRouteLines(map)
            // Разрез и маркер — от одной позиции. Нет позиции поезда — нет и
            // цветной границы: линия рисуется целиком «впереди», чтобы не
            // оставалась половина без поезда.
            let hasSplit = snapshot.train != nil
            var addedLines = 0
            for segment in snapshot.segments {
                if addPolyline(map: map, coordinates: segment.drawPath, title: Line.casing) {
                    addedLines += 1
                }
                if hasSplit {
                    if addPolyline(map: map, coordinates: segment.drawPassed, title: Line.passed) {
                        addedLines += 1
                    }
                    if addPolyline(map: map, coordinates: segment.drawRemaining, title: Line.remaining) {
                        addedLines += 1
                    }
                } else if addPolyline(map: map, coordinates: segment.drawPath, title: Line.remaining) {
                    addedLines += 1
                }
            }

            // Ничего не нарисовалось (композер не смог нарезать путь) — линия
            // всё равно обязана быть: иначе на карте остаются только точки
            // станций и пустой фон.
            if addedLines == 0, snapshot.path.count >= 2 {
                addPolyline(map: map, coordinates: snapshot.path, title: Line.casing)
                addPolyline(map: map, coordinates: snapshot.path, title: Line.remaining)
            }
        }

        private func removeRouteLines(_ map: MKMapView) {
            let lines = map.overlays.compactMap { $0 as? MKPolyline }
            if !lines.isEmpty { map.removeOverlays(lines) }
        }

        private func segmentPathsChanged(_ segments: [RouteMapSegment]) -> Bool {
            guard appliedSegmentPaths.count == segments.count else { return true }
            for index in segments.indices where appliedSegmentPaths[index] != segments[index].path {
                return true
            }
            return false
        }

        /// Сдвинулась ли граница «пройдено/осталось» заметно для глаза: меряем
        /// в точках экрана, а не в долях пути. Доля — плохая мера: на длинном
        /// маршруте 0.2 % это десятки километров, и полоса отставала от поезда.
        private func splitMovedOnScreen(map: MKMapView, snapshot: RouteMapSnapshot) -> Bool {
            guard appliedSplit >= 0 else { return true }
            let next = snapshot.travelledFraction
            if abs(appliedSplit - next) < 1e-9 { return false }
            guard canFit(map),
                  let old = RouteMapComposer.coordinate(at: appliedSplit, on: snapshot.path),
                  let new = snapshot.train
                    ?? RouteMapComposer.coordinate(at: next, on: snapshot.path) else {
                return true
            }

            let from = map.convert(
                CLLocationCoordinate2D(latitude: old.latitude, longitude: old.longitude),
                toPointTo: map
            )
            let to = map.convert(
                CLLocationCoordinate2D(latitude: new.latitude, longitude: new.longitude),
                toPointTo: map
            )
            let dx = to.x - from.x
            let dy = to.y - from.y
            return (dx * dx + dy * dy).squareRoot() >= Self.splitTolerancePoints
        }

        @discardableResult
        private func addPolyline(map: MKMapView, coordinates: [Coordinate], title: String) -> Bool {
            guard coordinates.count >= 2 else { return false }
            let points = coordinates.map {
                CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
            }
            var mutable = points
            let polyline = MKPolyline(coordinates: &mutable, count: mutable.count)
            polyline.title = title
            // Линия поверх тайлов и их подписей, но под нашими маркерами.
            map.addOverlay(polyline, level: .aboveLabels)
            return true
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

            // Страховка: маркер должен быть на карте в любом кадре. Если его
            // annotations вычистили снаружи — возвращаем, иначе линия цветёт
            // без поезда.
            if !map.annotations.contains(where: { $0 === annotation }) {
                map.addAnnotation(annotation)
            }

            let old = annotation.coordinate
            guard old.latitude != target.latitude || old.longitude != target.longitude else { return }

            annotation.coordinate = target
            guard !reduceMotion, let view = map.view(for: annotation) else { return }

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

        // MARK: Selection

        private func applySelection(_ map: MKMapView, _ selection: RouteMapSelection?) {
            guard appliedSelection != selection else { return }
            appliedSelection = selection
            removeCallout(map: map)

            guard let selection else { return }
            let annotation = StationCalloutAnnotation(selection: selection)
            calloutAnnotation = annotation
            map.addAnnotation(annotation)
        }

        private func removeCallout(map: MKMapView) {
            guard let calloutAnnotation else {
                self.calloutAnnotation = nil
                return
            }
            map.removeAnnotation(calloutAnnotation)
            self.calloutAnnotation = nil
        }

        // MARK: Labels

        /// Густота подписей решается по зуму, а не по списку станций: вблизи
        /// видно каждую, издалека — только опорные.
        private func density(_ map: MKMapView) -> LabelDensity {
            guard let routeRect, routeRect.width > 0, routeRect.height > 0 else {
                return .anchors
            }
            let visible = map.visibleMapRect
            // Насколько кадр шире маршрута по большей оси: 1 — маршрут во весь
            // экран, 10 — маршрут занимает десятую часть, 0.1 — мы внутри перегона.
            let spanRatio = max(
                visible.width / routeRect.width,
                visible.height / routeRect.height
            )

            if spanRatio >= Self.anchorsSpanRatio { return .anchors }
            if spanRatio < Self.denseSpanRatio { return .dense }
            return .spaced
        }
        /// Пересчёт подписей после пинча: 0.15 с хватает, чтобы не дёргать
        /// раскладку на каждом кадре, а подписи появлялись прямо во время жеста.
        private func scheduleLabelVisibility(_ map: MKMapView) {
            labelWork?.cancel()
            let work = DispatchWorkItem { [weak self, weak map] in
                guard let self, let map else { return }
                self.applyLabelVisibility(map)
            }
            labelWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.labelDebounce, execute: work)
        }

        /// Один проход по видимым станциям: спроецировать точки, отсортировать
        /// по важности и оставить подписи, которые никого не перекрывают.
        private func applyLabelVisibility(_ map: MKMapView) {
            let bounds = map.bounds
            guard bounds.width >= 1, bounds.height >= 1 else { return }

            // Плашка целиком живёт в кадре: по 16 pt от левого и правого края.
            let limit = min(
                RouteMapStationImage.labelMaxWidth,
                bounds.width - RouteMapStationImage.labelEdgeInset * 2
            )

            var candidates: [(pin: RouteMapPin, view: StationMarkerView, textWidth: CGFloat)] = []
            for annotation in map.annotations {
                guard let station = annotation as? StationAnnotation,
                      let view = map.view(for: station) as? StationMarkerView else { continue }
                // Текст ещё не измерен — раскладку решит следующий проход.
                guard view.allowsLabel, view.naturalLabelWidth > 0 else {
                    view.setLabelHidden(true)
                    continue
                }
                candidates.append((station.pin, view, view.naturalLabelWidth))
            }
            guard !candidates.isEmpty else { return }

            // Меньше 44 pt на плашку — это уже не текст: подписи не рисуем.
            guard limit >= RouteMapStationImage.labelMinPlateWidth else {
                for candidate in candidates { candidate.view.setLabelHidden(true) }
                return
            }

            let lastOrder = candidates.map { $0.pin.order }.max() ?? Int.max
            // Важные первыми: выбранная, затем текущая/следующая/конечная,
            // затем по порядку в маршруте. Остальные уступают им место.
            candidates.sort { lhs, rhs in
                let lhsPinned = isPinned(lhs.pin)
                let rhsPinned = isPinned(rhs.pin)
                if lhsPinned != rhsPinned { return lhsPinned }
                let lhsRank = priority(lhs.pin, lastOrder: lastOrder)
                let rhsRank = priority(rhs.pin, lastOrder: lastOrder)
                if lhsRank != rhsRank { return lhsRank < rhsRank }
                return lhs.pin.order < rhs.pin.order
            }

            let mode = density(map)
            let visible = map.visibleMapRect

            // Средний зум: каждая вторая видимая станция по порядку маршрута.
            // Опорные и раскрытые тапом не редеют никогда.
            var thinned: Set<UUID> = []
            if mode == .spaced {
                var ordinal = 0
                for candidate in candidates.sorted(by: { $0.pin.order < $1.pin.order })
                where visible.contains(MKMapPoint(candidate.pin.coordinate)) {
                    guard !candidate.pin.isAnchor, !isPinned(candidate.pin) else { continue }
                    if ordinal % 2 == 1 { thinned.insert(candidate.pin.id) }
                    ordinal += 1
                }
            }

            var kept: [CGRect] = []
            kept.reserveCapacity(candidates.count)

            for candidate in candidates {
                let pin = candidate.pin
                guard mode != .anchors || pin.isAnchor || isPinned(pin) else {
                    candidate.view.setLabelHidden(true)
                    continue
                }
                // Лишние подписи в среднем зуме и потолок на карточке.
                guard !thinned.contains(pin.id), kept.count < maxLabels else {
                    candidate.view.setLabelHidden(true)
                    continue
                }
                guard visible.contains(MKMapPoint(pin.coordinate)) else {
                    candidate.view.setLabelHidden(true)
                    continue
                }
                // Сжимаем до 0.8, длинный хвост режем многоточием; места под
                // плашку меньше 44 pt — подпись не рисуем вовсе.
                guard let plate = labelPlate(forTextWidth: candidate.textWidth, limit: limit) else {
                    candidate.view.setLabelHidden(true)
                    continue
                }

                let point = map.convert(pin.coordinate, toPointTo: map)
                let half = plate.size.width / 2
                let minCentre = RouteMapStationImage.labelEdgeInset + half
                let maxCentre = bounds.width - RouteMapStationImage.labelEdgeInset - half
                // Плашка шире кадра с отступами — не влезает даже по центру.
                guard minCentre <= maxCentre else {
                    candidate.view.setLabelHidden(true)
                    continue
                }

                // Край кадра: подпись целиком прижимается внутрь, а если она
                // шире кадра с отступами — не рисуем (проверено выше).
                let centreX = min(max(point.x, minCentre), maxCentre)
                let offsetX = centreX - point.x

                let radius = RouteMapStationImage.radius(for: pin.kind)
                let layout = RouteMapStationImage.labelLayout(
                    for: plate.size,
                    centre: point,
                    dotRadius: radius
                )
                let box = layout.bounds.offsetBy(dx: offsetX, dy: 0)
                // Инвариант: низ плашки выше кольца точки (экран, y растёт вниз).
                assert(box.maxY <= point.y - (radius + 1))

                // Один критерий для всех режимов: прячем только настоящее
                // наложение, поля по 2 pt в стороны и 1 pt сверху-снизу.
                let probe = box.insetBy(
                    dx: RouteMapStationImage.labelCollisionInsetX,
                    dy: RouteMapStationImage.labelCollisionInsetY
                )
                if kept.contains(where: { $0.intersects(probe) }) {
                    candidate.view.setLabelHidden(true)
                } else {
                    candidate.view.layoutLabel(
                        plateSize: plate.size,
                        scale: plate.scale,
                        offsetX: offsetX
                    )
                    kept.append(probe)
                    candidate.view.setLabelHidden(false)
                }
            }
        }

        /// Плашка по измеренным буквам: полный кегль, сжатие 0.8 или обрезка
        /// хвоста многоточием в пределах лимита. `nil` — подпись не влезает.
        private struct LabelPlate {
            let size: CGSize
            let scale: CGFloat
        }

        private func labelPlate(forTextWidth textWidth: CGFloat, limit: CGFloat) -> LabelPlate? {
            guard limit >= RouteMapStationImage.labelMinPlateWidth else { return nil }
            let padX = RouteMapStationImage.labelBackingPaddingX

            let full = textWidth + padX * 2
            if full <= limit {
                return LabelPlate(
                    size: CGSize(width: ceil(full), height: RouteMapStationImage.labelPlateHeight(scale: 1)),
                    scale: 1
                )
            }

            let scale = RouteMapStationImage.labelMinimumScaleFactor
            let scaled = textWidth * scale + padX * 2
            if scaled <= limit {
                return LabelPlate(
                    size: CGSize(
                        width: ceil(scaled),
                        height: RouteMapStationImage.labelPlateHeight(scale: scale)
                    ),
                    scale: scale
                )
            }

            // Хвост режем многоточием: 128 pt — предел и для полного кадра.
            return LabelPlate(
                size: CGSize(width: limit, height: RouteMapStationImage.labelPlateHeight(scale: scale)),
                scale: scale
            )
        }

        /// Приоритет подписи: текущая, следующая, конечная, затем порядок в пути.
        private func priority(_ pin: RouteMapPin, lastOrder: Int) -> Int {
            if pin.kind == .current { return 0 }
            if pin.kind == .next { return 1 }
            if pin.order == lastOrder { return 2 }
            return 3
        }

        private func isPinned(_ pin: RouteMapPin) -> Bool {
            revealed.contains(pin.id) || appliedSelection?.id == pin.id
        }

        func cancelLabelWork() {
            labelWork?.cancel()
            labelWork = nil
        }

        // MARK: Gestures

        @objc private func handleMapTap(_ recognizer: UITapGestureRecognizer) {
            guard interactive, recognizer.state == .ended else { return }
            onClearSelection?()
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldReceive touch: UITouch
        ) -> Bool {
            var candidate: UIView? = touch.view
            while let current = candidate {
                if current is MKAnnotationView { return false }
                candidate = current.superview
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            true
        }

        // MARK: Delegate

        private func palette(for map: MKMapView) -> RouteMapPalette {
            RouteMapPalette(style: map.overrideUserInterfaceStyle == .light ? .light : .dark)
        }

        func mapView(_ mapView: MKMapView, viewFor annotation: MKAnnotation) -> MKAnnotationView? {
            let palette = palette(for: mapView)

            if let train = annotation as? TrainAnnotation {
                let view = (mapView.dequeueReusableAnnotationView(withIdentifier: TrainMarkerView.reuseID) as? TrainMarkerView)
                    ?? TrainMarkerView(annotation: train, reuseIdentifier: TrainMarkerView.reuseID)
                view.annotation = train
                view.apply(palette: palette)
                return view
            }

            if let callout = annotation as? StationCalloutAnnotation {
                let view = (mapView.dequeueReusableAnnotationView(withIdentifier: StationCalloutView.reuseID) as? StationCalloutView)
                    ?? StationCalloutView(annotation: callout, reuseIdentifier: StationCalloutView.reuseID)
                view.annotation = callout
                view.configure(selection: callout.selection, palette: palette)
                return view
            }

            guard let station = annotation as? StationAnnotation else { return nil }

            let view = (mapView.dequeueReusableAnnotationView(withIdentifier: StationMarkerView.reuseID) as? StationMarkerView)
                ?? StationMarkerView(annotation: station, reuseIdentifier: StationMarkerView.reuseID)
            view.annotation = station
            view.isEnabled = interactive
            view.configure(
                pin: station.pin,
                showsLabel: station.pin.showsTitle
                    || revealed.contains(station.pin.id)
                    || appliedSelection?.id == station.pin.id,
                palette: palette
            )
            return view
        }

        func mapView(_ mapView: MKMapView, rendererFor overlay: MKOverlay) -> MKOverlayRenderer {
            guard let line = overlay as? MKPolyline else {
                return MKOverlayRenderer(overlay: overlay)
            }

            let palette = palette(for: mapView)
            let renderer = RoutePolylineRenderer(polyline: line).rounded()

            switch line.title {
            case Line.passed:
                renderer.strokeColor = palette.passed
                renderer.lineWidth = 3
            case Line.remaining:
                renderer.strokeColor = palette.accent
                renderer.lineWidth = 3
            default:
                renderer.strokeColor = palette.casing
                // Подложка тоньше линии: 3 pt каймы — уже не подложка, а жир.
                renderer.lineWidth = 1.5
            }
            return renderer
        }

        func mapView(_ mapView: MKMapView, didSelect view: MKAnnotationView) {
            if let callout = view.annotation as? StationCalloutAnnotation {
                mapView.deselectAnnotation(callout, animated: false)
                Haptics.selection()
                onOpenStation?(callout.selection.id)
                return
            }

            guard let station = view.annotation as? StationAnnotation else { return }
            mapView.deselectAnnotation(station, animated: false)

            revealed.insert(station.pin.id)
            (view as? StationMarkerView)?.reveal()
            applyLabelVisibility(mapView)

            guard interactive else { return }
            Haptics.selection()
            onSelectStation?(station.pin.id)
        }

        func mapView(_ mapView: MKMapView, didAdd views: [MKAnnotationView]) {
            guard views.contains(where: { $0 is StationMarkerView }) else { return }
            // Раскладка ещё идёт: точки проецируем на следующем проходе.
            DispatchQueue.main.async { [weak self, weak mapView] in
                guard let self, let mapView else { return }
                self.applyLabelVisibility(mapView)
            }
        }

        func mapViewDidChangeVisibleRegion(_ mapView: MKMapView) {
            scheduleLabelVisibility(mapView)
        }

        func mapView(_ mapView: MKMapView, regionDidChangeAnimated animated: Bool) {
            // Камера встала — подписи пересчитываем с той же задержкой, что и
            // во время жеста: один проход на кадр, без рывка в конце.
            scheduleLabelVisibility(mapView)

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
    /// `miterLimit = 1` — страховка: со сглаженной геометрией острых «шипов» на
    /// стыках быть не должно, а если появятся, они не вылезут за линию.
    func rounded() -> RoutePolylineRenderer {
        lineCap = .round
        lineJoin = .round
        miterLimit = 1
        return self
    }
}

// MARK: - Annotations

final class StationAnnotation: NSObject, MKAnnotation {
    let pin: RouteMapPin

    /// «Ртищево-1 · 22:28»: в заголовке аннотации время, а не только имя.
    var title: String? {
        pin.time.map { "\(pin.name) · \($0)" } ?? pin.name
    }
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

final class StationCalloutAnnotation: NSObject, MKAnnotation {
    let selection: RouteMapSelection

    var title: String? {
        selection.time.map { "\(selection.name) · \($0)" } ?? selection.name
    }
    var coordinate: CLLocationCoordinate2D { selection.coordinate }

    init(selection: RouteMapSelection) {
        self.selection = selection
        super.init()
    }
}

// MARK: - Station marker

/// Точка станции — единственное, что рисуется картинкой: круг 11 pt с кольцом
/// 1.5 pt или ромб 6 pt у технической стоянки. Подпись живёт отдельной вьюхой,
/// поэтому её можно прятать и показывать без перерисовки точки.
enum RouteMapStationImage {

    /// Обычная станция: круг 11 pt с кольцом 1.5 pt.
    static let dotDiameter: CGFloat = 11
    static let dotRing: CGFloat = 1.5
    /// Текущая и следующая: 14 pt с кольцом 2 pt.
    static let focusDiameter: CGFloat = 14
    static let focusRing: CGFloat = 2
    /// Техническая стоянка: квадрат 6 pt, повёрнутый на 45°.
    static let diamondSide: CGFloat = 6

    /// Волос фона вокруг ромба: акцентный ромб на акцентной линии сливался бы.
    private static let diamondCasing: CGFloat = 1.5

    /// Подпись станции: 10 pt semibold капсом, на плашке фона.
    static let labelFontSize: CGFloat = 10
    static let labelFontWeight: UIFont.Weight = .semibold
    static let labelTracking: CGFloat = 0.4
    /// Предел плашки: 128 pt. Длинный хвост режется многоточием, а не на полубукве.
    static let labelMaxWidth: CGFloat = 128
    /// Ниже 44 pt плашка не читается: такую подпись не рисуем вовсе.
    static let labelMinPlateWidth: CGFloat = 44
    /// Сжатие кегля, прежде чем резать хвост: 0.8 — предел.
    static let labelMinimumScaleFactor: CGFloat = 0.8
    /// Минимальный отступ плашки от края карты по горизонтали, pt.
    static let labelEdgeInset: CGFloat = 16
    /// Поля проверки наложения вокруг плашки, pt.
    static let labelCollisionInsetX: CGFloat = 2
    static let labelCollisionInsetY: CGFloat = 1
    /// Плашка подписи: 2 pt по бокам и 1 pt сверху и снизу от глифов.
    static let labelBackingPaddingX: CGFloat = 2
    static let labelBackingPaddingY: CGFloat = 1
    static let labelBackingRadius: CGFloat = 2
    /// Просвет между краем точки и низом плашки, pt: низ подписи — на
    /// `dotRadius + 4` выше центра точки, плашка не заходит на кольцо.
    static let labelDotClearance: CGFloat = 4
    /// Плашка полупрозрачная: линия под ней читается, а буквы не тонут.
    static let labelBackingOpacity: CGFloat = 0.45
    /// Сторона вьюхи аннотации: сама точка меньше, нужен запас под палец.
    static let hitSide: CGFloat = 30

    /// Кегль подписи: полный или сжатый до `labelMinimumScaleFactor`.
    static func labelFont(scale: CGFloat) -> UIFont {
        UIFont.systemFont(ofSize: labelFontSize * scale, weight: labelFontWeight)
    }

    /// Высота плашки под буквы заданного кегля, pt.
    static func labelPlateHeight(scale: CGFloat) -> CGFloat {
        ceil(labelFont(scale: scale).lineHeight) + labelBackingPaddingY * 2
    }

    /// Геометрия подписи: середина нижней кромки, размер плашки и её габарит.
    /// Подпись всегда стоит горизонтально — никаких поворотов.
    struct LabelLayout {
        let anchor: CGPoint
        let size: CGSize
        let bounds: CGRect
    }

    /// Радиус точки станции: от него зависит, насколько подпись поднимается.
    static func radius(for kind: RouteMapPin.Kind) -> CGFloat {
        box(for: kind) / 2
    }

    /// Плашка стоит над точкой горизонтально: её низ — на `dotRadius + просвет`
    /// выше центра, по горизонтали — ровно над точкой.
    static func labelLayout(
        for size: CGSize,
        centre: CGPoint,
        dotRadius: CGFloat
    ) -> LabelLayout {
        // Инвариант: низ плашки всегда выше верхней кромки точки с запасом ≥ 3 pt.
        let anchor = CGPoint(x: centre.x, y: centre.y - (dotRadius + labelDotClearance))
        assert(anchor.y <= centre.y - (dotRadius + 1))

        return LabelLayout(
            anchor: anchor,
            size: size,
            bounds: CGRect(
                x: anchor.x - size.width / 2,
                y: anchor.y - size.height,
                width: size.width,
                height: size.height
            )
        )
    }
    static func box(for kind: RouteMapPin.Kind) -> CGFloat {
        switch kind {
        case .current, .next:
            return focusDiameter
        case .technical:
            return diamondSide * CGFloat(2).squareRoot() + diamondCasing
        case .passed, .upcoming:
            return dotDiameter
        }
    }

    static func render(kind: RouteMapPin.Kind, palette: RouteMapPalette) -> UIImage {
        let box = box(for: kind)
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        return UIGraphicsImageRenderer(size: CGSize(width: box, height: box), format: format)
            .image { _ in
                drawMarker(kind: kind, centre: CGPoint(x: box / 2, y: box / 2), palette: palette)
            }
    }

    private static func drawMarker(
        kind: RouteMapPin.Kind,
        centre: CGPoint,
        palette: RouteMapPalette
    ) {
        guard kind != .technical else {
            let half = diamondSide / CGFloat(2).squareRoot()
            let path = UIBezierPath()
            path.move(to: CGPoint(x: centre.x, y: centre.y - half))
            path.addLine(to: CGPoint(x: centre.x + half, y: centre.y))
            path.addLine(to: CGPoint(x: centre.x, y: centre.y + half))
            path.addLine(to: CGPoint(x: centre.x - half, y: centre.y))
            path.close()

            palette.accent.setFill()
            path.fill()
            path.lineWidth = diamondCasing
            palette.bg.setStroke()
            path.stroke()
            return
        }

        let focus = kind == .current || kind == .next
        let diameter = focus ? focusDiameter : dotDiameter
        let ring = focus ? focusRing : dotRing
        // Кольцо рисуется по краю ядра: внешний диаметр выходит ровно 14 / 18 pt.
        let core = diameter - ring
        let path = UIBezierPath(
            ovalIn: CGRect(
                x: centre.x - core / 2,
                y: centre.y - core / 2,
                width: core,
                height: core
            )
        )
        path.lineWidth = ring

        if kind == .passed {
            // Пройденная станция — тихое кольцо, без ядра.
            palette.tertiary.setStroke()
            path.stroke()
        } else {
            palette.markerFill.setFill()
            path.fill()
            palette.accent.setStroke()
            path.stroke()
        }
    }
}

final class StationMarkerView: MKAnnotationView {
    static let reuseID = "route.station"

    private let dotView = UIImageView()
    private let nameLabel = UILabel()
    /// Плашка фона только под глифами: линия проходит под ней, а не через буквы.
    private let labelBacking = UIView()
    /// Плашка и буквы живут в блоке, низ которого прибит над точкой: блок
    /// может сдвинуться только по горизонтали, чтобы не выйти за край карты.
    private let labelBlock = UIView()

    private var pin: RouteMapPin?
    /// Подпись разрешена этой станции: карточка разрешает только опорным.
    private(set) var allowsLabel = false
    /// Ширина букв при полном кегле, без полей плашки: по ней координатор
    /// решает, подпись влезает целиком или её надо сжать.
    private(set) var naturalLabelWidth: CGFloat = 0
    /// Цвет букв — из палитры, нужен при пересборке текста под сжатие.
    private var labelColor: UIColor = .white

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)

        frame = CGRect(
            x: 0,
            y: 0,
            width: RouteMapStationImage.hitSide,
            height: RouteMapStationImage.hitSide
        )
        centerOffset = .zero
        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        collisionMode = .none
        displayPriority = .required
        // Системный балун не нужен: своя подпись и свой чип.
        canShowCallout = false

        // Снизу вверх: блок подписи (плашка + буквы), точка. Подпись стоит над
        // узлом, поэтому сама точка остаётся целой и читается поверх плашки.
        labelBlock.backgroundColor = .clear
        labelBlock.clipsToBounds = false
        labelBlock.isUserInteractionEnabled = false
        labelBlock.isHidden = true
        addSubview(labelBlock)

        labelBacking.isUserInteractionEnabled = false
        labelBacking.layer.cornerRadius = RouteMapStationImage.labelBackingRadius
        labelBacking.layer.cornerCurve = .continuous
        labelBacking.isHidden = true
        labelBlock.addSubview(labelBacking)

        nameLabel.font = RouteMapStationImage.labelFont(scale: 1)
        nameLabel.textAlignment = .center
        nameLabel.numberOfLines = 1
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.backgroundColor = .clear
        nameLabel.isUserInteractionEnabled = false
        nameLabel.isHidden = true
        // Тонкая плашка: мягкая тень фоном держит буквы над линией.
        nameLabel.layer.shadowOpacity = 1
        nameLabel.layer.shadowRadius = 1
        nameLabel.layer.shadowOffset = .zero
        nameLabel.layer.masksToBounds = false
        labelBlock.addSubview(nameLabel)

        dotView.isUserInteractionEnabled = false
        addSubview(dotView)
    }

    required init?(coder: NSCoder) {
        nil
    }

    func configure(pin: RouteMapPin, showsLabel: Bool, palette: RouteMapPalette) {
        self.pin = pin
        allowsLabel = showsLabel
        apply(palette: palette)
    }

    /// Тап по станции раскрывает подпись, если она уступила соседям. Показ —
    /// на следующем проходе координатора: плашка сначала получает ширину.
    func reveal() {
        guard !allowsLabel else { return }
        allowsLabel = true
    }

    /// Решение о густоте принимает координатор: тут только исполнение.
    func setLabelHidden(_ hidden: Bool) {
        let hiding = hidden || !allowsLabel
        labelBlock.isHidden = hiding
        labelBacking.isHidden = hiding
        nameLabel.isHidden = hiding
    }

    private func apply(palette: RouteMapPalette) {
        guard let pin else { return }

        let box = RouteMapStationImage.box(for: pin.kind)
        dotView.image = RouteMapStationImage.render(kind: pin.kind, palette: palette)
        dotView.frame = CGRect(
            x: (RouteMapStationImage.hitSide - box) / 2,
            y: (RouteMapStationImage.hitSide - box) / 2,
            width: box,
            height: box
        )

        // Один стиль чипа для всех станций: та же плашка, те же скругления.
        // Опорные отличаются только цветом букв, а не весом или подложкой.
        let tint = pin.isAnchor ? palette.label : palette.hollow
        labelColor = tint
        let text = NSAttributedString(
            string: pin.name.uppercased(with: Locale(identifier: "ru_RU")),
            attributes: [
                .font: RouteMapStationImage.labelFont(scale: 1),
                .kern: RouteMapStationImage.labelTracking,
                .foregroundColor: tint
            ]
        )
        nameLabel.attributedText = text
        // Меряем по буквам без ограничения ширины: обрезку и сжатие решает
        // координатор, зная ширину кадра.
        naturalLabelWidth = ceil(text.size().width)
        // Буквы — полной непрозрачности, плашка — тема bg на 45 %: линия под
        // ней читается, а тень фоном той же прозрачности держит контур.
        labelBacking.backgroundColor = palette.bg.withAlphaComponent(
            RouteMapStationImage.labelBackingOpacity
        )
        labelBacking.isOpaque = false
        nameLabel.layer.shadowColor = palette.bg
            .withAlphaComponent(RouteMapStationImage.labelBackingOpacity)
            .cgColor

        // Стартовая раскладка — полный кегль, без сдвига; следующий проход
        // координатора подгонит ширину и отступ от края.
        let natural = CGSize(
            width: min(
                RouteMapStationImage.labelMaxWidth,
                naturalLabelWidth + RouteMapStationImage.labelBackingPaddingX * 2
            ),
            height: RouteMapStationImage.labelPlateHeight(scale: 1)
        )
        layoutLabel(plateSize: natural, scale: 1, offsetX: 0)

        labelBlock.isHidden = !allowsLabel
        labelBacking.isHidden = !allowsLabel
        nameLabel.isHidden = !allowsLabel

        isAccessibilityElement = true
        accessibilityLabel = pin.time.map { "\(pin.name), \($0)" } ?? pin.name
        accessibilityTraits = .button
        accessibilityHint = pin.kind == .technical ? "Техническая стоянка" : nil
    }

    /// Плашка над точкой: размер, кегль и горизонтальный сдвиг уже посчитаны
    /// координатором. Подпись всегда горизонтальная, низ — на `dotRadius + 4`
    /// выше центра точки.
    func layoutLabel(plateSize: CGSize, scale: CGFloat, offsetX: CGFloat) {
        guard let pin else { return }

        let font = RouteMapStationImage.labelFont(scale: scale)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byTruncatingTail
        nameLabel.attributedText = NSAttributedString(
            string: pin.name.uppercased(with: Locale(identifier: "ru_RU")),
            attributes: [
                .font: font,
                .kern: RouteMapStationImage.labelTracking * scale,
                .foregroundColor: labelColor,
                .paragraphStyle: paragraph
            ]
        )
        nameLabel.adjustsFontSizeToFitWidth = false
        nameLabel.numberOfLines = 1
        nameLabel.lineBreakMode = .byTruncatingTail

        let centre = CGPoint(
            x: RouteMapStationImage.hitSide / 2,
            y: RouteMapStationImage.hitSide / 2
        )
        let dotRadius = RouteMapStationImage.radius(for: pin.kind)
        let anchor = CGPoint(
            x: centre.x + offsetX,
            y: centre.y - (dotRadius + RouteMapStationImage.labelDotClearance)
        )
        // Инвариант: плашка никогда не заходит на точку.
        assert(anchor.y <= centre.y - (dotRadius + 1))

        labelBlock.layer.anchorPoint = CGPoint(x: 0.5, y: 1)
        labelBlock.bounds = CGRect(origin: .zero, size: plateSize)
        labelBlock.layer.position = anchor
        labelBlock.transform = .identity
        labelBacking.frame = labelBlock.bounds
        nameLabel.frame = labelBlock.bounds.insetBy(
            dx: RouteMapStationImage.labelBackingPaddingX,
            dy: RouteMapStationImage.labelBackingPaddingY
        )
    }
}

// MARK: - Callout

/// Тихий чип над выбранной станцией: имя и время прибытия.
final class StationCalloutView: MKAnnotationView {
    static let reuseID = "route.callout"

    private static let height: CGFloat = 28
    private static let maxWidth: CGFloat = 220

    private let container = UIView()
    private let titleLabel = UILabel()

    override init(annotation: MKAnnotation?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)

        backgroundColor = .clear
        isOpaque = false
        clipsToBounds = false
        collisionMode = .none
        displayPriority = .required
        zPriority = .max
        isEnabled = true

        container.layer.cornerRadius = 10
        container.layer.borderWidth = 1
        container.clipsToBounds = false
        container.layer.shadowRadius = 6
        container.layer.shadowOpacity = 1
        container.layer.shadowOffset = CGSize(width: 0, height: 2)
        addSubview(container)

        titleLabel.lineBreakMode = .byTruncatingTail
        container.addSubview(titleLabel)

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityHint = "Открыть станцию"
    }

    required init?(coder: NSCoder) {
        nil
    }

    /// Одна строка «Ртищево-1 · 22:28»: имя и часы, без второго столбца.
    func configure(selection: RouteMapSelection, palette: RouteMapPalette) {
        let name = UIFont.systemFont(ofSize: 12, weight: .semibold)
        let clock = UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)

        let text = NSMutableAttributedString(
            string: selection.name,
            attributes: [.font: name, .foregroundColor: palette.label]
        )

        if let time = selection.time {
            text.append(NSAttributedString(
                string: "  ·  ",
                attributes: [.font: name, .foregroundColor: palette.tertiary]
            ))
            text.append(NSAttributedString(
                string: time,
                attributes: [.font: clock, .foregroundColor: palette.hollow]
            ))
        }

        titleLabel.attributedText = text
        container.backgroundColor = palette.elevated
        container.layer.borderColor = palette.border.cgColor
        container.layer.shadowColor = palette.shadow.cgColor

        let height = Self.height
        let width = min(Self.maxWidth, ceil(text.size().width) + 20)

        frame = CGRect(x: 0, y: 0, width: width, height: height)
        container.frame = CGRect(x: 0, y: 0, width: width, height: height)
        titleLabel.frame = CGRect(x: 10, y: 0, width: max(0, width - 20), height: height)
        // Чип висит над подписью станции, а не поверх неё.
        centerOffset = CGPoint(x: 0, y: -(height / 2 + 24))

        accessibilityLabel = selection.time.map { "\(selection.name), \($0)" } ?? selection.name
    }
}

// MARK: - Train marker

final class TrainMarkerView: MKAnnotationView {
    static let reuseID = "route.train"

    private static let side: CGFloat = 30
    private static let circleSize: CGFloat = 22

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
        addSubview(circle)

        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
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
        circle.layer.borderColor = palette.bg.cgColor
        icon.tintColor = palette.onAccent
    }
}
