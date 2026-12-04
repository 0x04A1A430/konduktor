import XCTest
@testable import Core

final class RailLegStoreTests: XCTestCase {

    // MARK: Helpers

    private func coord(_ latitude: Double, _ longitude: Double) -> Coordinate {
        Coordinate(latitude: latitude, longitude: longitude)
    }

    private func stations(_ names: String...) -> [Station] {
        names.map { Station(name: $0, timeZoneID: "Europe/Moscow") }
    }

    /// Builds a store table exactly the way the bundler writes it.
    private func table(_ legs: [String: String]) throws -> RailLegStore.Payload {
        let object: [String: Any] = ["v": 1, "precision": 5, "legs": legs]
        let data = try JSONSerialization.data(withJSONObject: object)
        return try JSONDecoder().decode(RailLegStore.Payload.self, from: data)
    }

    private let balakovo = (latitude: 52.0278, longitude: 47.8007)

    // MARK: Tests

    func testSyntheticLegRoundTrips() throws {
        let leg = [
            coord(52.02780, 47.80070),
            coord(52.03810, 47.56020),
            coord(52.03800, 47.31000),
        ]
        let encoded = PolylineCodec.encode(leg, precision: 5)
        let store = try table(["Балаково|Вольск-2": encoded])

        let path = RailLegStore.path(for: stations("Балаково", "Вольск-2"), table: store)

        XCTAssertEqual(path, leg)
    }

    func testReversedStationOrderReversesTheLeg() throws {
        let leg = [
            coord(52.02780, 47.80070),
            coord(52.03810, 47.56020),
            coord(52.03800, 47.31000),
        ]
        let store = try table(["Балаково|Вольск-2": PolylineCodec.encode(leg)])

        let path = RailLegStore.path(for: stations("Вольск-2", "Балаково"), table: store)

        XCTAssertEqual(path, Array(leg.reversed()))
        XCTAssertEqual(path?.first, leg.last)
        XCTAssertEqual(path?.last, leg.first)
    }

    func testMissingLegReturnsNil() throws {
        let first = [coord(balakovo.latitude, balakovo.longitude), coord(52.04, 47.31)]
        let store = try table([
            "Балаково|Вольск-2": PolylineCodec.encode(first),
            // Вольск-2|Сенная is deliberately absent.
        ])

        let path = RailLegStore.path(
            for: stations("Балаково", "Вольск-2", "Сенная"),
            table: store
        )

        XCTAssertNil(path, "a run with a missing hop must not produce a half-real path")
    }

    func testConsecutiveLegsAreConcatenatedOnce() throws {
        let shared = coord(52.03800, 47.31000)
        let first = [coord(52.02780, 47.80070), shared]
        let second = [shared, coord(52.15000, 46.96000)]
        let store = try table([
            "Балаково|Вольск-2": PolylineCodec.encode(first),
            "Вольск-2|Сенная": PolylineCodec.encode(second),
        ])

        let path = RailLegStore.path(
            for: stations("Балаково", "Вольск-2", "Сенная"),
            table: store
        )

        XCTAssertEqual(path, [first[0], shared, second[1]])
        XCTAssertEqual(path?.filter { $0 == shared }.count, 1)
    }

    func testFewerThanTwoStationsHasNoPath() throws {
        let store = try table(["Балаково|Вольск-2": PolylineCodec.encode([coord(52.0, 47.8)])])

        XCTAssertNil(RailLegStore.path(for: [], table: store))
        XCTAssertNil(RailLegStore.path(for: stations("Балаково"), table: store))
    }

    func testRepeatedStationNameIsAZeroLengthHop() throws {
        let leg = [coord(52.02780, 47.80070), coord(52.03800, 47.31000)]
        let store = try table(["Балаково|Вольск-2": PolylineCodec.encode(leg)])

        // 085В/085С list Махачкала twice in a row; that hop needs no geometry.
        let path = RailLegStore.path(
            for: stations("Балаково", "Балаково", "Вольск-2"),
            table: store
        )

        XCTAssertEqual(path, leg)
    }

    func testCityLoopUnderNewCeilingIsKept() throws {
        // Саратов-1 → Саратов-2: the rail loop is ~2x the straight line, which
        // used to be flattened at 1.6.
        let head = coord(51.5422, 45.9982)
        let tail = coord(51.5267, 45.9913)
        let mid = coord(51.5520, 45.9975)
        let leg = [head, mid, tail]
        let direct = RouteGeometry.distanceKilometres(head, tail)
        let ratio = RouteGeometry.totalKilometres(leg) / direct
        XCTAssertGreaterThan(ratio, 1.6)
        XCTAssertLessThanOrEqual(ratio, RailLegStore.maxDetourRatio)
        XCTAssertEqual(RailLegStore.plausible(leg), leg)
    }

    func testDetourBeyondCeilingIsFlattened() throws {
        let head = coord(0.0, 0.0)
        let tail = coord(0.0, 1.0)
        let leg = [head, coord(1.3, 0.5), tail]
        let direct = RouteGeometry.distanceKilometres(head, tail)
        let ratio = RouteGeometry.totalKilometres(leg) / direct
        XCTAssertGreaterThan(ratio, RailLegStore.maxDetourRatio)
        XCTAssertEqual(RailLegStore.plausible(leg), [head, tail])
    }

    func testReversalAndForwardLookupAgree() throws {
        let leg = [coord(52.02780, 47.80070), coord(52.03800, 47.31000)]
        let store = try table(["Балаково|Вольск-2": PolylineCodec.encode(leg)])

        let forward = RailLegStore.path(for: stations("Балаково", "Вольск-2"), table: store)
        let reversed = RailLegStore.path(for: stations("Вольск-2", "Балаково"), table: store)

        XCTAssertEqual(forward, leg)
        XCTAssertEqual(reversed, Array(leg.reversed()))
    }
}
