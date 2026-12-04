import Foundation

// MARK: - Coordinate

/// A WGS-84 coordinate pair.
public struct GeoPoint: Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

// MARK: - Geometry

/// Map geometry for a `Trip`.
///
/// Station coordinates come from `Resources/station_coords.json`
/// (`{ "Саратов-1": [lat, lon], … }`), decoded once per process.
/// Lookup is case- and diacritic-insensitive; a station whose name carries a
/// trailing qualifier («-Пассажирская», «-Главный», «-1») still resolves by its
/// head («Саратов-1» → «Саратов», «Новосибирск-Главный» → «Новосибирск»).
///
/// Distances use the haversine formula on a spherical Earth (R = 6 371 008.8 m),
/// which is accurate to a few tenths of a percent for domestic routes — plenty
/// for a map line and a "kilometres left" hint.
public enum RouteGeometry {

    /// Mean Earth radius, metres.
    private static let earthRadiusMetres: Double = 6_371_008.8

    /// Target vertex spacing of `polyline(for:)`, kilometres.
    public static let polylineStepKilometres: Double = 25

    // MARK: Station lookup

    /// Coordinate for a station name: exact folded match first, then a relaxed
    /// match on the name without its last «-» component, then on its first one.
    public static func point(forStation name: String) -> GeoPoint? {
        let needle = folded(name)
        guard !needle.isEmpty else { return nil }
        if let exact = index[needle] { return exact }
        if let loose = looseIndex[needle] { return loose }
        for candidate in looseCandidates(for: needle) {
            if let point = looseIndex[candidate] { return point }
        }
        return nil
    }

    // MARK: Trip geometry

    /// One point per station in itinerary order, skipping stations without
    /// coordinates. Repeated stations (a technical stop that echoes the
    /// previous one) are kept, so the result lines up with station indices when
    /// no lookup failed.
    public static func coordinates(for trip: Trip) -> [GeoPoint] {
        trip.stations.compactMap { point(forStation: $0.name) }
    }

    /// Map line for a trip: `coordinates(for:)` with intermediate vertices
    /// inserted every ~`polylineStepKilometres` along each segment, so a long
    /// hop (Москва → Саратов) does not render as a single straight chord.
    public static func polyline(for trip: Trip) -> [GeoPoint] {
        let points = coordinates(for: trip)
        guard points.count > 1 else { return points }

        var result: [GeoPoint] = [points[0]]
        result.reserveCapacity(points.count * 8)

        for position in 1..<points.count {
            let from = points[position - 1]
            let to = points[position]
            let kilometres = distanceKilometres(from, to)
            guard kilometres > 0.001 else { continue }

            let steps = max(1, Int((kilometres / polylineStepKilometres).rounded(.up)))
            if steps == 1 {
                result.append(to)
                continue
            }
            for step in 1...steps {
                result.append(interpolate(from, to, fraction: Double(step) / Double(steps)))
            }
        }

        return result
    }

    // MARK: Measurements

    /// Great-circle distance in kilometres (haversine).
    public static func distanceKilometres(_ a: GeoPoint, _ b: GeoPoint) -> Double {
        let latitude1 = a.latitude * .pi / 180
        let latitude2 = b.latitude * .pi / 180
        let deltaLatitude = latitude2 - latitude1
        let deltaLongitude = (b.longitude - a.longitude) * .pi / 180

        let sinLat = sin(deltaLatitude / 2)
        let sinLon = sin(deltaLongitude / 2)
        let h = sinLat * sinLat + cos(latitude1) * cos(latitude2) * sinLon * sinLon
        let clamped = min(1, max(0, h))
        return 2 * earthRadiusMetres * asin(sqrt(clamped)) / 1000
    }

    /// Convenience overloads for the `Coordinate` model used by map snapshots.
    public static func distanceKilometres(_ a: Coordinate, _ b: Coordinate) -> Double {
        distanceKilometres(
            GeoPoint(latitude: a.latitude, longitude: a.longitude),
            GeoPoint(latitude: b.latitude, longitude: b.longitude)
        )
    }

    public static func totalKilometres(_ points: [Coordinate]) -> Double {
        guard points.count > 1 else { return 0 }
        var total = 0.0
        for index in 1..<points.count {
            total += distanceKilometres(points[index - 1], points[index])
        }
        return total
    }

    public static func interpolate(_ a: Coordinate, _ b: Coordinate, fraction: Double) -> Coordinate {
        let point = interpolate(
            GeoPoint(latitude: a.latitude, longitude: a.longitude),
            GeoPoint(latitude: b.latitude, longitude: b.longitude),
            fraction: fraction
        )
        return Coordinate(latitude: point.latitude, longitude: point.longitude)
    }

    /// Sum of the segment distances of a path, kilometres.
    public static func totalKilometres(_ points: [GeoPoint]) -> Double {
        guard points.count > 1 else { return 0 }
        var total = 0.0
        for index in 1..<points.count {
            total += distanceKilometres(points[index - 1], points[index])
        }
        return total
    }

    /// Great-circle interpolation between two points (slerp on the unit sphere);
    /// `fraction` is clamped to 0...1. Endpoints are returned exactly.
    public static func interpolate(_ a: GeoPoint, _ b: GeoPoint, fraction: Double) -> GeoPoint {
        let t = min(1, max(0, fraction))
        if t == 0 { return a }
        if t == 1 { return b }

        let latitude1 = a.latitude * .pi / 180
        let longitude1 = a.longitude * .pi / 180
        let latitude2 = b.latitude * .pi / 180
        let longitude2 = b.longitude * .pi / 180

        let x1 = cos(latitude1) * cos(longitude1)
        let y1 = cos(latitude1) * sin(longitude1)
        let z1 = sin(latitude1)
        let x2 = cos(latitude2) * cos(longitude2)
        let y2 = cos(latitude2) * sin(longitude2)
        let z2 = sin(latitude2)

        let dot = min(1, max(-1, x1 * x2 + y1 * y2 + z1 * z2))
        let omega = acos(dot)
        guard omega > 1e-9 else {
            // Coincident points: any blend is the same spot.
            return a
        }

        let sinOmega = sin(omega)
        let w1 = sin((1 - t) * omega) / sinOmega
        let w2 = sin(t * omega) / sinOmega
        let x = x1 * w1 + x2 * w2
        let y = y1 * w1 + y2 * w2
        let z = z1 * w1 + z2 * w2

        let latitude = atan2(z, (x * x + y * y).squareRoot())
        let longitude = atan2(y, x)
        return GeoPoint(
            latitude: latitude * 180 / .pi,
            longitude: longitude * 180 / .pi
        )
    }

    /// Axis-aligned region around a path, used to fit a map camera.
    ///
    /// The spans are multiplied by `padding` (at least 1) so the line does not
    /// touch the viewport edges. Returns `nil` for an empty path. Antimeridian
    /// crossings are not handled: every domestic station sits between 19° and
    /// 191° E, so a naive min/max window is correct.
    public static func boundingRegion(
        for points: [GeoPoint],
        padding: Double = 1.35
    ) -> (center: GeoPoint, latSpan: Double, lonSpan: Double)? {
        guard let first = points.first else { return nil }

        var minLatitude = first.latitude
        var maxLatitude = first.latitude
        var minLongitude = first.longitude
        var maxLongitude = first.longitude

        for point in points.dropFirst() {
            minLatitude = min(minLatitude, point.latitude)
            maxLatitude = max(maxLatitude, point.latitude)
            minLongitude = min(minLongitude, point.longitude)
            maxLongitude = max(maxLongitude, point.longitude)
        }

        let multiplier = max(1, padding)
        let center = GeoPoint(
            latitude: (minLatitude + maxLatitude) / 2,
            longitude: (minLongitude + maxLongitude) / 2
        )
        return (
            center: center,
            latSpan: (maxLatitude - minLatitude) * multiplier,
            lonSpan: (maxLongitude - minLongitude) * multiplier
        )
    }

    // MARK: Storage

    private static let index: [String: GeoPoint] = buildIndex()
    private static let looseIndex: [String: GeoPoint] = buildLooseIndex()
    private static let raw: [String: [Double]] = loadRaw()

    private static func loadRaw() -> [String: [Double]] {
        guard
            let url = Bundle.module.url(forResource: "station_coords", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let decoded = try? JSONDecoder().decode([String: [Double]].self, from: data)
        else {
            return [:]
        }
        return decoded
    }

    private static func buildIndex() -> [String: GeoPoint] {
        var map: [String: GeoPoint] = [:]
        map.reserveCapacity(raw.count)
        for (name, pair) in raw {
            guard pair.count == 2 else { continue }
            let latitude = pair[0]
            let longitude = pair[1]
            guard (-90...90).contains(latitude), (-180...180).contains(longitude) else { continue }
            let key = folded(name)
            guard !key.isEmpty else { continue }
            map[key] = GeoPoint(latitude: latitude, longitude: longitude)
        }
        return map
    }

    /// Name reductions that map a qualified station onto a plain city entry.
    /// First writer wins, so iteration is sorted for determinism; all Москва
    /// termini collapse onto roughly the same point anyway.
    private static func buildLooseIndex() -> [String: GeoPoint] {
        var map: [String: GeoPoint] = [:]
        map.reserveCapacity(raw.count)
        for key in index.keys.sorted() {
            guard let point = index[key] else { continue }
            for candidate in looseCandidates(for: key) where map[candidate] == nil {
                map[candidate] = point
            }
        }
        return map
    }

    /// Candidates in the order they are tried: drop the trailing «-» component
    /// repeatedly, then the first component on its own.
    private static func looseCandidates(for key: String) -> [String] {
        var candidates: [String] = []
        var parts = key.split(separator: "-", omittingEmptySubsequences: true).map(String.init)
        while parts.count > 1 {
            parts.removeLast()
            let candidate = parts.joined(separator: "-")
            if candidate != key, !candidate.isEmpty, !candidates.contains(candidate) {
                candidates.append(candidate)
            }
        }
        let components = key.split(separator: "-", omittingEmptySubsequences: true)
        if let head = components.first.map(String.init), head != key, !candidates.contains(head) {
            candidates.append(head)
        }
        return candidates
    }

    // MARK: Text handling

    /// Case- and diacritic-insensitive (so «ё» folds to «е») trimmed name.
    private static func folded(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    // MARK: - Coordinate paths

    /// Sum of the segment lengths of a coordinate path, metres (haversine).
    private static func pathLengthMeters(_ points: [Coordinate]) -> Double {
        guard points.count > 1 else { return 0 }
        var total = 0.0
        for index in 1..<points.count {
            total += distanceMeters(points[index - 1], points[index])
        }
        return total
    }

    /// Haversine distance between two coordinates, metres.
    private static func distanceMeters(_ a: Coordinate, _ b: Coordinate) -> Double {
        distanceKilometres(
            GeoPoint(latitude: a.latitude, longitude: a.longitude),
            GeoPoint(latitude: b.latitude, longitude: b.longitude)
        ) * 1000
    }

    /// Linear interpolation between two polyline vertices.
    ///
    /// Polylines are drawn as straight lat/lon chords, so the same chord is
    /// used for every fraction; `fraction` is clamped to 0...1.
    private static func lerp(_ a: Coordinate, _ b: Coordinate, _ fraction: Double) -> Coordinate {
        let t = min(1, max(0, fraction))
        if t == 0 { return a }
        if t == 1 { return b }
        return Coordinate(
            latitude: a.latitude + (b.latitude - a.latitude) * t,
            longitude: a.longitude + (b.longitude - a.longitude) * t
        )
    }

    /// Point at a fraction of the total path length.
    private static func point(
        atFraction fraction: Double,
        on path: [Coordinate],
        totalMeters: Double
    ) -> Coordinate? {
        guard let first = path.first, let last = path.last else { return nil }
        let value = min(1, max(0, fraction))
        if value <= 0 { return first }
        if value >= 1 { return last }
        guard totalMeters > 0 else { return first }

        let target = totalMeters * value
        var travelled = 0.0
        for index in 0..<(path.count - 1) {
            let segment = distanceMeters(path[index], path[index + 1])
            if travelled + segment >= target {
                let local = segment > 0 ? (target - travelled) / segment : 0
                return lerp(path[index], path[index + 1], local)
            }
            travelled += segment
        }
        return last
    }

    /// Fraction of the total path length where a projection lands.
    private static func absoluteFraction(
        of projection: Projection,
        on path: [Coordinate],
        totalMeters: Double
    ) -> Double {
        guard totalMeters > 0, projection.segmentIndex >= 0,
              projection.segmentIndex + 1 < path.count else { return 0 }
        var travelled = 0.0
        if projection.segmentIndex > 0 {
            for index in 0..<projection.segmentIndex {
                travelled += distanceMeters(path[index], path[index + 1])
            }
        }
        let segment = distanceMeters(
            path[projection.segmentIndex],
            path[projection.segmentIndex + 1]
        )
        travelled += segment * min(1, max(0, projection.fraction))
        return min(1, max(0, travelled / totalMeters))
    }

    /// Parameter (0...1) of the closest point of segment `a…b` to `point`,
    /// computed on a local equirectangular plane centred at `point`.
    private static func fractionAlong(
        _ point: Coordinate,
        _ a: Coordinate,
        _ b: Coordinate
    ) -> Double {
        let latitudeScale = 111_320.0
        let longitudeScale = max(1e-6, 111_320.0 * cos(point.latitude * .pi / 180))

        let ax = (a.longitude - point.longitude) * longitudeScale
        let ay = (a.latitude - point.latitude) * latitudeScale
        let bx = (b.longitude - point.longitude) * longitudeScale
        let by = (b.latitude - point.latitude) * latitudeScale

        let dx = bx - ax
        let dy = by - ay
        let denominator = dx * dx + dy * dy
        guard denominator > 1e-9 else { return 0 }
        let t = -(ax * dx + ay * dy) / denominator
        return min(1, max(0, t))
    }

    /// Perpendicular distance from a point to a segment, metres.
    private static func perpendicularDistanceMeters(
        _ point: Coordinate,
        _ a: Coordinate,
        _ b: Coordinate
    ) -> Double {
        let t = fractionAlong(point, a, b)
        return distanceMeters(point, lerp(a, b, t))
    }

    // MARK: Simplification

    /// Douglas–Peucker simplification.
    ///
    /// Keeps the first and the last vertex, never reorders vertices, and drops
    /// every vertex that sits closer than `toleranceMeters` to the chord of the
    /// kept neighbours. Runs in `O(n log n)` for realistic tracks, `O(n²)` in
    /// the degenerate worst case. Paths of 0–2 points are returned unchanged.
    public static func simplify(
        _ points: [Coordinate],
        toleranceMeters: Double = 20
    ) -> [Coordinate] {
        guard points.count > 2 else { return points }
        let tolerance = max(0, toleranceMeters)

        var keep = [Bool](repeating: false, count: points.count)
        keep[0] = true
        keep[points.count - 1] = true

        var stack: [(Int, Int)] = [(0, points.count - 1)]
        while let (start, end) = stack.popLast() {
            guard end > start + 1 else { continue }

            var furthest = start
            var maximum = 0.0
            for index in (start + 1)..<end {
                let distance = perpendicularDistanceMeters(
                    points[index],
                    points[start],
                    points[end]
                )
                if distance > maximum {
                    maximum = distance
                    furthest = index
                }
            }

            if maximum > tolerance {
                keep[furthest] = true
                stack.append((start, furthest))
                stack.append((furthest, end))
            }
        }

        var result: [Coordinate] = []
        result.reserveCapacity(points.count)
        for index in points.indices where keep[index] {
            result.append(points[index])
        }
        return result
    }

    // MARK: Smoothing

    /// Chaikin corner cutting: a polyline comes back as a curve with the sharp
    /// angles sanded off.
    ///
    /// Every segment `A→B` is replaced by the points at 25 % and 75 % of it, so
    /// a corner turns into a short bend instead of a zigzag. The first and the
    /// last vertex are returned exactly, which is what lets a path be smoothed in
    /// halves without moving the split point. One pass doubles the vertex count
    /// of a path (two passes: 23 → 92), `iterations` is clamped to 0...4, and
    /// paths of 0–2 points come back unchanged.
    public static func chaikin(_ points: [Coordinate], iterations: Int = 2) -> [Coordinate] {
        guard points.count > 2 else { return points }
        let passes = min(4, max(0, iterations))
        guard passes > 0 else { return points }

        var current = points
        for _ in 0..<passes {
            var next: [Coordinate] = []
            next.reserveCapacity(current.count * 2)
            next.append(current[0])
            for index in 0..<(current.count - 1) {
                let from = current[index]
                let to = current[index + 1]
                next.append(blend(from, to, fraction: 0.25))
                next.append(blend(from, to, fraction: 0.75))
            }
            next.append(current[current.count - 1])
            current = next
        }
        return current
    }

    /// Straight-line blend of two vertices, no geodesy: the drawn line is a
    /// lat/lon chord too, so the curve stays on the same plane as the path.
    private static func blend(_ a: Coordinate, _ b: Coordinate, fraction: Double) -> Coordinate {
        Coordinate(
            latitude: a.latitude + (b.latitude - a.latitude) * fraction,
            longitude: a.longitude + (b.longitude - a.longitude) * fraction
        )
    }

    // MARK: Repair

    /// A path whose out-of-place stations were moved back between their
    /// neighbours, plus the indices that were touched.
    public struct SanitizedPath: Sendable {
        public let points: [Coordinate]
        public let repairedIndices: [Int]

        public init(points: [Coordinate], repairedIndices: [Int]) {
            self.points = points
            self.repairedIndices = repairedIndices
        }

        /// `true` when at least one station was moved.
        public var isRepaired: Bool { !repairedIndices.isEmpty }
    }

    /// Puts stations that landed in the wrong region back in place, so the
    /// drawn line stays one continuous path instead of jumping.
    ///
    /// A station is out of place when it is farther than `maxHopKilometres`
    /// from the station before it AND from the station after it: a real hop is
    /// never absurd on both sides. Every run of such stations is replaced by
    /// points spread between its nearest good neighbours — weighted by
    /// `weights` (schedule minutes) so the repaired line keeps the pace of the
    /// timetable. A run of three or more is spread straight from end to end
    /// rather than chained through already-repaired points, so the error cannot
    /// compound. The first and the last vertex have only one neighbour and are
    /// never repaired.
    ///
    /// Paths of 0–2 points come back unchanged.
    public static func sanitize(
        _ points: [Coordinate],
        weights: [Double]? = nil,
        maxHopKilometres: Double = 200
    ) -> SanitizedPath {
        guard points.count > 2 else {
            return SanitizedPath(points: points, repairedIndices: [])
        }
        let limit = max(1, maxHopKilometres)
        let schedule = weights?.count == points.count ? weights : nil

        var outOfPlace = [Bool](repeating: false, count: points.count)
        for index in 1..<(points.count - 1) {
            let toPrevious = distanceKilometres(points[index - 1], points[index])
            let toNext = distanceKilometres(points[index], points[index + 1])
            outOfPlace[index] = toPrevious > limit && toNext > limit
        }

        var result = points
        var repaired: [Int] = []
        var index = 1

        while index < points.count - 1 {
            guard outOfPlace[index] else {
                index += 1
                continue
            }

            let start = index
            while index < points.count - 1 && outOfPlace[index] {
                index += 1
            }
            let end = index - 1
            let left = start - 1
            let right = end + 1

            for position in start...end {
                let offset: Double
                let span: Double
                if let schedule, schedule[right] > schedule[left] {
                    offset = schedule[position] - schedule[left]
                    span = schedule[right] - schedule[left]
                } else {
                    offset = Double(position - left)
                    span = Double(right - left)
                }
                let fraction = span > 0 ? min(1, max(0, offset / span)) : 0.5
                result[position] = interpolate(result[left], result[right], fraction: fraction)
                repaired.append(position)
            }
        }

        #if DEBUG
        validate(result, maxHopKilometres: limit)
        #endif

        return SanitizedPath(points: result, repairedIndices: repaired)
    }

    #if DEBUG
    /// Debug-only guard: after the repair no two adjacent drawn points may be
    /// farther apart than `maxHopKilometres`. Survivors are logged (worst first)
    /// — an unrepaired endpoint or a run that could not be closed.
    public static func validate(
        _ points: [Coordinate],
        maxHopKilometres: Double = 200
    ) {
        guard points.count > 1 else { return }
        var count = 0
        var worst = 0.0
        var worstIndex = -1
        for index in 1..<points.count {
            let kilometres = distanceKilometres(points[index - 1], points[index])
            guard kilometres > maxHopKilometres else { continue }
            count += 1
            if kilometres > worst {
                worst = kilometres
                worstIndex = index
            }
        }
        guard count > 0 else { return }
        print(
            "[RouteGeometry] \(count) hop(s) over \(Int(maxHopKilometres)) km after repair, "
                + "worst \(Int(worst.rounded())) km before point \(worstIndex)"
        )
    }
    #endif

    // MARK: Projection

    /// Nearest point of `path` to `point`.
    ///
    /// `segmentIndex` is the segment `path[index]…path[index + 1]` that owns the
    /// projection and `fraction` is the position inside that segment. Returns
    /// `nil` for a path shorter than two points.
    public static func project(_ point: Coordinate, onto path: [Coordinate]) -> Projection? {
        guard path.count >= 2 else { return nil }

        var best: Projection?
        for index in 0..<(path.count - 1) {
            let a = path[index]
            let b = path[index + 1]
            let t = fractionAlong(point, a, b)
            let onSegment = lerp(a, b, t)
            let distance = distanceMeters(point, onSegment)
            if best == nil || distance < best!.distanceMeters {
                best = Projection(
                    segmentIndex: index,
                    fraction: t,
                    distanceMeters: distance,
                    coordinate: onSegment
                )
            }
        }
        return best
    }

    /// Fraction (0...1) of the total path length for every station.
    ///
    /// A station uses `station.coordinate` when present and otherwise resolves
    /// its name through ``CoordinateResolver``. Stations without a coordinate
    /// contribute `nil` and are skipped by ``position(on:stationFractions:tripProgress:)``.
    public static func fractions(
        of stations: [Station],
        on path: [Coordinate]
    ) -> [Double?] {
        guard path.count >= 2 else {
            return Array(repeating: nil, count: stations.count)
        }
        let total = pathLengthMeters(path)
        guard total > 0 else {
            return Array(repeating: nil, count: stations.count)
        }

        return stations.map { station in
            guard let coordinate = CoordinateResolver.coordinate(for: station),
                  let projection = project(coordinate, onto: path) else {
                return nil
            }
            return absoluteFraction(of: projection, on: path, totalMeters: total)
        }
    }

    /// Point on `path` for a trip-level progress value.
    ///
    /// `tripProgress` is 0 at the first resolved station fraction and 1 at the
    /// last; in between it walks the stations evenly (`progress * (count - 1)`)
    /// and interpolates inside the bracketing pair by cumulative distance.
    /// `nil` station fractions are skipped. Returns `nil` only for a path with
    /// fewer than two points.
    public static func position(
        on path: [Coordinate],
        stationFractions: [Double?],
        tripProgress: Double
    ) -> Coordinate? {
        guard path.count >= 2 else { return nil }
        let total = pathLengthMeters(path)
        guard let first = path.first else { return nil }
        guard total > 0 else { return first }

        let fractions = stationFractions
            .compactMap { $0 }
            .map { min(1, max(0, $0)) }
        guard let anchor = fractions.first else { return first }

        let progress = min(1, max(0, tripProgress))
        let target: Double
        if fractions.count == 1 {
            target = anchor
        } else {
            let scaled = progress * Double(fractions.count - 1)
            let index = min(fractions.count - 2, Int(scaled.rounded(.down)))
            let local = scaled - Double(index)
            let from = fractions[index]
            let to = fractions[index + 1]
            target = from + (to - from) * local
        }
        return point(atFraction: target, on: path, totalMeters: total)
    }

    // MARK: Splitting

    /// Splits a path at a fraction of its TOTAL length.
    ///
    /// Both halves contain the split point (an interpolated vertex when the cut
    /// falls inside a segment), so `passed.last == remaining.first`. `0` and `1`
    /// return the first/last point on both sides of the cut.
    public static func split(
        _ path: [Coordinate],
        at fraction: Double
    ) -> (passed: [Coordinate], remaining: [Coordinate]) {
        guard let first = path.first, let last = path.last else { return ([], []) }
        guard path.count > 1 else { return (path, path) }

        let value = min(1, max(0, fraction))
        if value <= 0 { return ([first], path) }
        if value >= 1 { return (path, [last]) }

        let total = pathLengthMeters(path)
        guard total > 0 else { return ([first], path) }

        let target = total * value
        var travelled = 0.0
        for index in 0..<(path.count - 1) {
            let segment = distanceMeters(path[index], path[index + 1])
            if travelled + segment >= target {
                let local = segment > 0 ? (target - travelled) / segment : 0
                if local <= 0 {
                    let passed = Array(path[0...index])
                    var remaining: [Coordinate] = []
                    remaining.append(contentsOf: path[index...])
                    return (passed, remaining)
                }
                if local >= 1 {
                    let passed = Array(path[0...index + 1])
                    var remaining: [Coordinate] = []
                    remaining.append(contentsOf: path[(index + 1)...])
                    return (passed, remaining)
                }
                let cut = lerp(path[index], path[index + 1], local)
                var passed = Array(path[0...index])
                passed.append(cut)
                var remaining: [Coordinate] = [cut]
                remaining.append(contentsOf: path[(index + 1)...])
                return (passed, remaining)
            }
            travelled += segment
        }
        return (path, [last])
    }

    // MARK: Bounding region

    /// Axis-aligned region around a coordinate path, padding 1.35 by default.
    ///
    /// Same contract as ``boundingRegion(for:padding:)`` but for the
    /// ``Coordinate`` paths used by ``RoutePath``.
    public static func boundingRegion(
        forPoints points: [Coordinate],
        padding: Double = 1.35
    ) -> (center: Coordinate, latSpan: Double, lonSpan: Double)? {
        guard let first = points.first else { return nil }

        var minLatitude = first.latitude
        var maxLatitude = first.latitude
        var minLongitude = first.longitude
        var maxLongitude = first.longitude

        for point in points.dropFirst() {
            minLatitude = min(minLatitude, point.latitude)
            maxLatitude = max(maxLatitude, point.latitude)
            minLongitude = min(minLongitude, point.longitude)
            maxLongitude = max(maxLongitude, point.longitude)
        }

        let multiplier = max(1, padding)
        let center = Coordinate(
            latitude: (minLatitude + maxLatitude) / 2,
            longitude: (minLongitude + maxLongitude) / 2
        )
        return (
            center: center,
            latSpan: (maxLatitude - minLatitude) * multiplier,
            lonSpan: (maxLongitude - minLongitude) * multiplier
        )
    }
}

// MARK: - Projection

/// A point projected onto a polyline.
public struct Projection: Hashable, Sendable {
    /// Index of the segment `path[index]…path[index + 1]`.
    public let segmentIndex: Int
    /// Position inside that segment, 0...1.
    public let fraction: Double
    /// Distance from the projected point to the queried point, metres.
    public let distanceMeters: Double
    /// The projected point itself.
    public let coordinate: Coordinate

    public init(
        segmentIndex: Int,
        fraction: Double,
        distanceMeters: Double,
        coordinate: Coordinate
    ) {
        self.segmentIndex = segmentIndex
        self.fraction = fraction
        self.distanceMeters = distanceMeters
        self.coordinate = coordinate
    }
}

// MARK: - Coordinate resolver

/// Station name → coordinate, backed by `Resources/station_coords.json`.
///
/// Uses the same folded and suffix-tolerant lookup as
/// ``RouteGeometry/point(forStation:)`` so `Station.coordinate` may stay `nil`
/// for older trips and still get a map position.
public enum CoordinateResolver {

    /// Coordinate for a station name, case/diacritic-insensitive.
    public static func coordinate(forStationName name: String) -> Coordinate? {
        guard let point = RouteGeometry.point(forStation: name) else { return nil }
        return Coordinate(latitude: point.latitude, longitude: point.longitude)
    }

    /// Coordinate for a station: the explicit one first, then the catalog.
    public static func coordinate(for station: Station) -> Coordinate? {
        if let coordinate = station.coordinate { return coordinate }
        return coordinate(forStationName: station.name)
    }
}

// MARK: - Loop cleanup

extension RouteGeometry {

    /// Убирает петли и «крюки» из склеенного пути: точки, вернувшиеся почти
    /// туда же, где были (<= 25 м), замыкают круг — такой участок выкидываем.
    /// Нужно после склейки перегонов: стык двух ног у одного узла даёт
    /// визуальный «крюк» на карте.
    public static func removeLoops(_ points: [Coordinate], toleranceMeters: Double = 25) -> [Coordinate] {
        guard points.count > 3 else { return points }

        var result: [Coordinate] = []
        result.reserveCapacity(points.count)

        for point in points {
            if let last = result.last, distanceMetres(last, point) < 1.5 { continue }
            result.append(point)
        }

        var index = 0
        while index + 3 < result.count {
            var closed = false
            var scan = index + 3
            while scan < result.count {
                if distanceMetres(result[index], result[scan]) <= toleranceMeters {
                    result.removeSubrange((index + 1)..<scan)
                    closed = true
                    break
                }
                scan += 1
            }
            if !closed { index += 1 }
        }
        return result
    }

    /// Расстояние в метрах между двумя координатами.
    public static func distanceMetres(_ a: Coordinate, _ b: Coordinate) -> Double {
        distanceKilometres(a, b) * 1000
    }
}
