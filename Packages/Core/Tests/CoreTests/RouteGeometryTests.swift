import XCTest
@testable import Core
import Foundation

final class RouteGeometryTests: XCTestCase {

    // MARK: Helpers

    private func station(_ name: String) -> Station {
        Station(name: name, timeZoneID: "Europe/Moscow")
    }

    private func trip(_ names: [String]) -> Trip {
        Trip(
            trainNumber: "016А",
            startDate: Date(timeIntervalSince1970: 1_796_277_600),
            stations: names.map(station)
        )
    }

    // MARK: Lookup

    func testMoscowPaveletskayaCoordinate() throws {
        let point = try XCTUnwrap(RouteGeometry.point(forStation: "Москва-Павелецкая"))
        XCTAssertEqual(point.latitude, 55.73, accuracy: 0.2)
        XCTAssertEqual(point.longitude, 37.64, accuracy: 0.2)
    }

    func testSaratovCoordinate() throws {
        let point = try XCTUnwrap(RouteGeometry.point(forStation: "Саратов-1"))
        XCTAssertEqual(point.latitude, 51.53, accuracy: 0.2)
        XCTAssertEqual(point.longitude, 46.03, accuracy: 0.2)
    }

    func testLookupIsFoldedAndToleratesStationSuffixes() {
        let lower = RouteGeometry.point(forStation: "москва-павелецкая")
        XCTAssertEqual(lower, RouteGeometry.point(forStation: "Москва-Павелецкая"))

        // «Саратов» is not a key; «Саратов-1» is, and the head match must find it.
        let head = RouteGeometry.point(forStation: "Саратов")
        XCTAssertNotNil(head)
        XCTAssertEqual(head?.latitude ?? 0, 51.53, accuracy: 0.2)

        // Trailing «-Главный» qualifier falls back to the city entry.
        let novgorod = RouteGeometry.point(forStation: "Новосибирск")
        XCTAssertEqual(novgorod?.latitude ?? 0, 55.03, accuracy: 0.3)
    }

    func testUnknownStationIsNil() {
        XCTAssertNil(RouteGeometry.point(forStation: "Станция-Которой-Нет"))
        XCTAssertNil(RouteGeometry.point(forStation: ""))
    }

    // MARK: Trip coordinates

    func testCoordinatesSkipUnknownAndPreserveOrder() {
        let points = RouteGeometry.coordinates(
            for: trip(["Москва-Павелецкая", "Станция-Которой-Нет", "Саратов-1"])
        )
        XCTAssertEqual(points.count, 2)
        XCTAssertEqual(points.first?.latitude ?? 0, 55.73, accuracy: 0.2)
        XCTAssertEqual(points.last?.latitude ?? 0, 51.53, accuracy: 0.2)
    }

    func testPolylineHasIntermediatesAndMonotonicDistance() {
        let route = trip(["Москва-Павелецкая", "Рязань-1", "Саратов-1"])
        let points = RouteGeometry.polyline(for: route)
        XCTAssertGreaterThanOrEqual(points.count, 3)

        var previous = 0.0
        var cumulative = 0.0
        for index in 1..<points.count {
            let step = RouteGeometry.distanceKilometres(points[index - 1], points[index])
            XCTAssertGreaterThan(step, 0)
            cumulative += step
            XCTAssertGreaterThanOrEqual(cumulative, previous)
            previous = cumulative
        }

        // Vertices are inserted, not dropped: the ends stay where they were.
        XCTAssertEqual(points.first, RouteGeometry.point(forStation: "Москва-Павелецкая") as GeoPoint?)
        XCTAssertEqual(points.last, RouteGeometry.point(forStation: "Саратов-1") as GeoPoint?)
    }

    func testPolylineKeepsSingleStationRoute() {
        let points = RouteGeometry.polyline(for: trip(["Тверь"]))
        XCTAssertEqual(points.count, 1)
        XCTAssertEqual(points.first, RouteGeometry.point(forStation: "Тверь") as GeoPoint?)
    }

    // MARK: Measurements

    func testInterpolateMidpoint() throws {
        let a = try XCTUnwrap(RouteGeometry.point(forStation: "Москва-Павелецкая"))
        let b = try XCTUnwrap(RouteGeometry.point(forStation: "Саратов-1"))
        let middle = RouteGeometry.interpolate(a, b, fraction: 0.5)

        let toStart = RouteGeometry.distanceKilometres(a, middle)
        let toEnd = RouteGeometry.distanceKilometres(middle, b)
        XCTAssertEqual(toStart, toEnd, accuracy: 0.5)
        XCTAssertEqual(toStart, RouteGeometry.distanceKilometres(a, b) / 2, accuracy: 0.5)
    }

    func testTotalKilometresMoscowToSaratov() throws {
        let a = try XCTUnwrap(RouteGeometry.point(forStation: "Москва-Павелецкая"))
        let b = try XCTUnwrap(RouteGeometry.point(forStation: "Саратов-1"))
        let total = RouteGeometry.totalKilometres([a, b])
        XCTAssertGreaterThan(total, 700)
        XCTAssertLessThan(total, 900)
    }

    func testDistanceIsSymmetricAndZeroForSamePoint() throws {
        let a = try XCTUnwrap(RouteGeometry.point(forStation: "Казань-Пассажирская"))
        let b = try XCTUnwrap(RouteGeometry.point(forStation: "Екатеринбург-Пассажирский"))
        XCTAssertEqual(
            RouteGeometry.distanceKilometres(a, b),
            RouteGeometry.distanceKilometres(b, a),
            accuracy: 1e-9
        )
        XCTAssertEqual(RouteGeometry.distanceKilometres(a, a), 0, accuracy: 1e-9)
    }

    func testBoundingRegionContainsAllPoints() {
        let points = RouteGeometry.polyline(
            for: trip(["Москва-Павелецкая", "Рязань-1", "Саратов-1"])
        )
        let region = RouteGeometry.boundingRegion(for: points)
        guard let region else {
            return XCTFail("Expected a region for a non-empty route")
        }

        let halfLat = region.latSpan / 2
        let halfLon = region.lonSpan / 2
        for point in points {
            XCTAssertGreaterThanOrEqual(point.latitude, region.center.latitude - halfLat)
            XCTAssertLessThanOrEqual(point.latitude, region.center.latitude + halfLat)
            XCTAssertGreaterThanOrEqual(point.longitude, region.center.longitude - halfLon)
            XCTAssertLessThanOrEqual(point.longitude, region.center.longitude + halfLon)
        }

        XCTAssertNil(RouteGeometry.boundingRegion(for: []))
    }

    // MARK: - Coordinate paths

    private func coord(_ latitude: Double, _ longitude: Double) -> Coordinate {
        Coordinate(latitude: latitude, longitude: longitude)
    }

    private var fixedDate: Date {
        Date(timeIntervalSince1970: 1_796_277_600)
    }

    private func namedStations(_ names: [String]) -> [Station] {
        names.map { Station(name: $0, timeZoneID: "Europe/Moscow") }
    }

    // MARK: Polyline codec

    func testPolylineRoundTripIsExact() {
        let points = [coord(55.73, 37.64), coord(54.63, 39.74), coord(51.53, 46.03)]
        let encoded = PolylineCodec.encode(points)

        XCTAssertFalse(encoded.isEmpty)
        XCTAssertEqual(PolylineCodec.decode(encoded), points)
        XCTAssertEqual(PolylineCodec.encode(PolylineCodec.decode(encoded)), encoded)

        XCTAssertEqual(PolylineCodec.encode([]), "")
        XCTAssertEqual(PolylineCodec.decode(""), [])
    }

    func testPolylineDecodesGoogleSample() {
        let sample = "_p~iF~ps|U_ulLnnqC_mqNvxq`@"
        let points = PolylineCodec.decode(sample)

        XCTAssertEqual(points.count, 3)
        XCTAssertEqual(points[0].latitude, 38.5, accuracy: 1e-5)
        XCTAssertEqual(points[0].longitude, -120.2, accuracy: 1e-5)
        XCTAssertEqual(points[1].latitude, 40.7, accuracy: 1e-5)
        XCTAssertEqual(points[1].longitude, -120.95, accuracy: 1e-5)
        XCTAssertEqual(points[2].latitude, 43.252, accuracy: 1e-5)
        XCTAssertEqual(points[2].longitude, -126.453, accuracy: 1e-5)

        XCTAssertEqual(PolylineCodec.encode(points), sample)
    }

    // MARK: Simplification

    func testSimplifyRemovesCollinearPointsAndKeepsEndpoints() {
        let collinear = [coord(55.0, 37.0), coord(55.1, 37.1), coord(55.2, 37.2), coord(55.3, 37.3)]
        let simplified = RouteGeometry.simplify(collinear, toleranceMeters: 20)
        XCTAssertEqual(simplified, [collinear[0], collinear[3]])

        // A significant detour stays.
        let detour = [coord(55.0, 37.0), coord(55.5, 37.5), coord(55.0, 38.0)]
        XCTAssertEqual(RouteGeometry.simplify(detour, toleranceMeters: 20).count, 3)

        // 0/1/2 points are returned unchanged.
        XCTAssertEqual(RouteGeometry.simplify([]), [])
        XCTAssertEqual(RouteGeometry.simplify([collinear[0]]), [collinear[0]])
        XCTAssertEqual(RouteGeometry.simplify([collinear[0], collinear[3]]), [collinear[0], collinear[3]])
    }

    // MARK: Smoothing

    func testChaikinKeepsEndpointsAndDoublesVertices() {
        let path = [coord(55.0, 37.0), coord(55.4, 37.2), coord(55.6, 38.0), coord(55.9, 38.4)]

        let once = RouteGeometry.chaikin(path, iterations: 1)
        XCTAssertEqual(once.count, path.count * 2)
        XCTAssertEqual(once.first, path.first)
        XCTAssertEqual(once.last, path.last)

        let twice = RouteGeometry.chaikin(path, iterations: 2)
        XCTAssertEqual(twice.count, path.count * 4)
        XCTAssertEqual(twice.first, path.first)
        XCTAssertEqual(twice.last, path.last)

        // 0–2 point paths and 0 passes are returned as they are.
        XCTAssertEqual(RouteGeometry.chaikin([]), [])
        XCTAssertEqual(RouteGeometry.chaikin([path[0]]), [path[0]])
        XCTAssertEqual(RouteGeometry.chaikin([path[0], path[3]]), [path[0], path[3]])
        XCTAssertEqual(RouteGeometry.chaikin(path, iterations: 0), path)
    }

    func testChaikinKeepsStraightLineCollinear() {
        let path = [coord(55.0, 37.0), coord(55.4, 37.4), coord(55.8, 37.8), coord(56.2, 38.2)]
        let smoothed = RouteGeometry.chaikin(path, iterations: 2)
        XCTAssertEqual(smoothed.count, path.count * 4)

        // Every vertex stays on the 45° chord: latitude - longitude is constant.
        for point in smoothed {
            XCTAssertEqual(point.latitude - point.longitude, path[0].latitude - path[0].longitude, accuracy: 1e-9)
        }
    }

    func testChaikinCornerCutStaysInsideOriginalTriangle() {
        let a = coord(55.0, 37.0)
        let corner = coord(55.0, 38.0)
        let b = coord(56.0, 38.0)
        let smoothed = RouteGeometry.chaikin([a, corner, b], iterations: 2)

        XCTAssertEqual(smoothed.count, 12)
        XCTAssertEqual(smoothed.first, a)
        XCTAssertEqual(smoothed.last, b)

        // A cut corner has to stay inside the triangle the two legs span.
        for point in smoothed {
            XCTAssertGreaterThanOrEqual(insideTriangle(point, a, corner, b), -1e-9)
        }

        // And the corner itself is gone: nothing sits on the right-angle vertex.
        XCTAssertFalse(smoothed.contains(corner))
    }

    /// 1 inside the triangle, 0 on its edge, -1 outside (cross products of a
    /// consistently oriented triangle all share one sign).
    private func insideTriangle(
        _ point: Coordinate,
        _ a: Coordinate,
        _ b: Coordinate,
        _ c: Coordinate
    ) -> Double {
        let d1 = cross(point, a, b)
        let d2 = cross(point, b, c)
        let d3 = cross(point, c, a)
        let hasNegative = d1 < 0 || d2 < 0 || d3 < 0
        let hasPositive = d1 > 0 || d2 > 0 || d3 > 0
        return hasNegative && hasPositive ? -1 : 1
    }

    private func cross(_ point: Coordinate, _ a: Coordinate, _ b: Coordinate) -> Double {
        (point.latitude - b.latitude) * (a.longitude - b.longitude)
            - (a.latitude - b.latitude) * (point.longitude - b.longitude)
    }

    // MARK: Projection

    func testProjectMidpointSitsOnSegment() throws {
        let path = [coord(55.0, 37.0), coord(55.1, 37.1), coord(55.2, 37.2)]
        let projection = try XCTUnwrap(RouteGeometry.project(coord(55.05, 37.05), onto: path))

        XCTAssertEqual(projection.segmentIndex, 0)
        XCTAssertEqual(projection.fraction, 0.5, accuracy: 1e-6)
        XCTAssertEqual(projection.distanceMeters, 0, accuracy: 0.5)
        XCTAssertEqual(projection.coordinate.latitude, 55.05, accuracy: 1e-6)

        XCTAssertNil(RouteGeometry.project(coord(55.0, 37.0), onto: [coord(55.0, 37.0)]))
    }

    // MARK: Position & fractions

    func testPositionStartsAtFirstAndEndsAtLast() {
        let path = [coord(55.0, 37.0), coord(55.5, 37.5), coord(56.0, 38.0)]
        let fractions: [Double?] = [0, 0.5, 1]

        XCTAssertEqual(RouteGeometry.position(on: path, stationFractions: fractions, tripProgress: 0), path.first)
        XCTAssertEqual(RouteGeometry.position(on: path, stationFractions: fractions, tripProgress: 1), path.last)
        XCTAssertNil(RouteGeometry.position(on: [coord(0, 0)], stationFractions: fractions, tripProgress: 0.5))
    }

    func testPositionMapsProgressBetweenStationFractionsAndSkipsNil() throws {
        let path = [coord(55.0, 37.0), coord(55.0, 38.0)]

        // Trip-level progress over three stations: 0.25 is halfway through the
        // first leg, which ends at 80% of the path → 40% of the path.
        let uneven: [Double?] = [0, 0.8, 1]
        let halfway = try XCTUnwrap(RouteGeometry.position(on: path, stationFractions: uneven, tripProgress: 0.25))
        let halfwayProjection = try XCTUnwrap(RouteGeometry.project(halfway, onto: path))
        XCTAssertEqual(halfwayProjection.fraction, 0.4, accuracy: 1e-6)

        // Progress 0.5 lands exactly on the middle station (80% of the path).
        let middleStation = try XCTUnwrap(RouteGeometry.position(on: path, stationFractions: uneven, tripProgress: 0.5))
        let middleStationProjection = try XCTUnwrap(RouteGeometry.project(middleStation, onto: path))
        XCTAssertEqual(middleStationProjection.fraction, 0.8, accuracy: 1e-6)

        // A nil station fraction is skipped, leaving an even two-station mapping.
        let sparse: [Double?] = [0, nil, 1]
        let middle = try XCTUnwrap(RouteGeometry.position(on: path, stationFractions: sparse, tripProgress: 0.5))
        let middleProjection = try XCTUnwrap(RouteGeometry.project(middle, onto: path))
        XCTAssertEqual(middleProjection.fraction, 0.5, accuracy: 1e-6)
    }

    func testFractionsSkipStationsWithoutCoordinates() {
        let path = [coord(55.73, 37.638), coord(51.5336, 46.0343)]
        let stations = [
            Station(name: "Москва-Павелецкая", timeZoneID: "Europe/Moscow"),
            Station(name: "Станция-Которой-Нет", timeZoneID: "Europe/Moscow"),
            Station(name: "Саратов-1", timeZoneID: "Europe/Saratov"),
        ]

        let fractions = RouteGeometry.fractions(of: stations, on: path)
        XCTAssertEqual(fractions.count, 3)
        XCTAssertEqual(fractions[0] ?? -1, 0, accuracy: 1e-3)
        XCTAssertNil(fractions[1])
        XCTAssertEqual(fractions[2] ?? -1, 1, accuracy: 1e-3)
    }

    // MARK: Splitting

    func testSplitAtHalfSharesSplitPoint() {
        let path = [coord(55.0, 37.0), coord(55.1, 37.1), coord(55.2, 37.2)]
        let halves = RouteGeometry.split(path, at: 0.5)

        XCTAssertEqual(halves.passed.last, halves.remaining.first)
        XCTAssertEqual(halves.passed.first, path.first)
        XCTAssertEqual(halves.remaining.last, path.last)
        XCTAssertGreaterThan(halves.passed.count, 1)
        XCTAssertGreaterThan(halves.remaining.count, 1)
    }

    // MARK: Providers

    func testStraightProviderUsesStationCoordinates() async throws {
        let trip = Trip(
            trainNumber: "016А",
            startDate: fixedDate,
            stations: [
                Station(name: "Москва-Павелецкая", timeZoneID: "Europe/Moscow"),
                Station(name: "Саратов-1", timeZoneID: "Europe/Saratov"),
            ]
        )

        let path = try await StraightGeometryProvider().geometry(for: trip)
        XCTAssertTrue(path.isSimplified)
        XCTAssertEqual(path.points.count, 2)
        XCTAssertEqual(path.points[0].latitude, 55.73, accuracy: 0.2)
        XCTAssertEqual(path.points[1].latitude, 51.53, accuracy: 0.2)
    }

    func testStraightProviderThrowsWhenPointsAreMissing() async {
        let trip = Trip(
            trainNumber: "016А",
            startDate: fixedDate,
            stations: [Station(name: "Станция-Которой-Нет", timeZoneID: "Europe/Moscow")]
        )

        do {
            _ = try await StraightGeometryProvider().geometry(for: trip)
            XCTFail("Expected notEnoughPoints")
        } catch {
            XCTAssertEqual(error as? RouteGeometryError, RouteGeometryError.notEnoughPoints)
        }
    }

    func testStraightProviderSkipsUnknownStation() async throws {
        let trip = Trip(
            trainNumber: "016А",
            startDate: fixedDate,
            stations: [
                Station(name: "Москва-Павелецкая", timeZoneID: "Europe/Moscow"),
                Station(name: "Станция-Которой-Нет", timeZoneID: "Europe/Moscow"),
                Station(name: "Саратов-1", timeZoneID: "Europe/Saratov"),
            ]
        )

        let path = try await StraightGeometryProvider().geometry(for: trip)
        XCTAssertEqual(path.points.count, 2)
        XCTAssertTrue(path.isSimplified)
    }

    func testBundledProviderDecodesCorridorKey() async throws {
        let names = [
            "Москва-Павелецкая", "Рязань-1", "Ряжск-1", "Мичуринск-Воронежский",
            "Ртищево-1", "Аткарск", "Саратов-1",
        ]
        let trip = Trip(trainNumber: "016А", startDate: fixedDate, stations: namedStations(names))

        let path = try await BundledGeometryProvider().geometry(for: trip)
        XCTAssertFalse(path.isSimplified)
        XCTAssertEqual(path.points.count, 7)

        let first = try XCTUnwrap(path.points.first)
        XCTAssertEqual(first.latitude, 55.73, accuracy: 0.01)
        XCTAssertEqual(first.longitude, 37.64, accuracy: 0.01)

        let last = try XCTUnwrap(path.points.last)
        XCTAssertEqual(last.latitude, 51.53, accuracy: 0.01)
        XCTAssertEqual(last.longitude, 46.03, accuracy: 0.01)
    }

    func testBundledProviderFallsBackForUnknownTrain() async throws {
        let trip = Trip(
            trainNumber: "777",
            startDate: fixedDate,
            stations: [
                Station(name: "Москва-Павелецкая", timeZoneID: "Europe/Moscow"),
                Station(name: "Саратов-1", timeZoneID: "Europe/Saratov"),
            ]
        )

        let path = try await BundledGeometryProvider().geometry(for: trip)
        XCTAssertTrue(path.isSimplified)
        XCTAssertEqual(path.points.count, 2)
    }

    // MARK: Coordinates on stations

    func testStationDecodesLegacyJSONWithoutCoordinate() throws {
        let json = """
        {"id":"A6B0F4C2-1D3E-4F50-8A9B-0C1D2E3F4A5B","name":"Тестовая","timeZoneID":"Europe/Moscow","platform":"unknown","isTechnical":false}
        """
        let station = try JSONDecoder().decode(Station.self, from: Data(json.utf8))
        XCTAssertNil(station.coordinate)
        XCTAssertEqual(station.name, "Тестовая")
        XCTAssertEqual(station.platform, .unknown)

        let withCoordinate = Station(
            name: "Саратов-1",
            timeZoneID: "Europe/Saratov",
            coordinate: Coordinate(latitude: 51.53, longitude: 46.03)
        )
        let data = try JSONEncoder().encode(withCoordinate)
        let decoded = try JSONDecoder().decode(Station.self, from: data)
        XCTAssertEqual(decoded.coordinate, withCoordinate.coordinate)
    }

    func testCoordinateResolverFindsFoldedNames() throws {
        let coordinate = try XCTUnwrap(CoordinateResolver.coordinate(forStationName: "саратов-1"))
        XCTAssertEqual(coordinate.latitude, 51.53, accuracy: 0.2)

        XCTAssertNil(CoordinateResolver.coordinate(forStationName: "Станция-Которой-Нет"))
        XCTAssertNil(CoordinateResolver.coordinate(forStationName: ""))

        let explicit = Coordinate(latitude: 10, longitude: 20)
        let station = Station(
            name: "Станция-Которой-Нет",
            timeZoneID: "Europe/Moscow",
            coordinate: explicit
        )
        XCTAssertEqual(CoordinateResolver.coordinate(for: station), explicit)
    }

    func testBoundingRegionForCoordinatePoints() throws {
        let region = try XCTUnwrap(
            RouteGeometry.boundingRegion(forPoints: [coord(55, 37), coord(56, 38)])
        )
        XCTAssertEqual(region.center.latitude, 55.5, accuracy: 1e-9)
        XCTAssertEqual(region.center.longitude, 37.5, accuracy: 1e-9)
        XCTAssertEqual(region.latSpan, 1.35, accuracy: 1e-9)
        XCTAssertEqual(region.lonSpan, 1.35, accuracy: 1e-9)

        XCTAssertNil(RouteGeometry.boundingRegion(forPoints: []))
    }
}
