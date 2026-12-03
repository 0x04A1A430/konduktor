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
}
