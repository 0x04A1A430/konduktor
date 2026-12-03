import XCTest
@testable import Core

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
}
