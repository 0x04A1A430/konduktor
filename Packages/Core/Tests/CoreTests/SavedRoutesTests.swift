import XCTest
@testable import Core

final class SavedRoutesTests: XCTestCase {

    // MARK: - Fixtures

    private func template(_ number: String, _ stops: [String]) -> ScheduleTemplate {
        ScheduleTemplate(
            trainNumber: number,
            routeName: stops.joined(separator: " — "),
            stops: stops.map { ScheduleStop(name: $0, timeZoneID: "Europe/Moscow") }
        )
    }

    /// 016А: Москва-Павелецкая → Рязань-1 → Саратов-1 → Балаково.
    private var moscowBalakovo: ScheduleTemplate {
        template("016А", ["Москва-Павелецкая", "Рязань-1", "Саратов-1", "Балаково"])
    }

    // MARK: - Codec

    func testCodecRoundtrip() throws {
        let created = Fx.d(Fx.t0).addingTimeInterval(0.25)
        let used = Fx.d(Fx.t0 + 3600)
        let routes = [
            SavedRoute(
                trainNumber: "016А",
                from: "Саратов-1",
                to: "Балаково",
                createdAt: created,
                lastUsedAt: used
            ),
            SavedRoute(
                trainNumber: nil,
                from: "Москва-Павелецкая",
                to: "Рязань-1",
                createdAt: Fx.d(Fx.t0 + 7200),
                lastUsedAt: Fx.d(Fx.t0 + 9000)
            ),
        ]

        let data = try SavedRoutesCodec.encode(routes)
        let decoded = try SavedRoutesCodec.decode(data)

        XCTAssertEqual(decoded.count, 2)
        XCTAssertEqual(decoded, routes)
        XCTAssertNil(decoded[1].trainNumber)
        XCTAssertEqual(decoded[0].createdAt, created) // sub-second precision survives
    }

    func testTitle() {
        let any = SavedRoute(
            from: "Саратов-1",
            to: "Балаково",
            createdAt: Fx.d(Fx.t0),
            lastUsedAt: Fx.d(Fx.t0)
        )
        XCTAssertEqual(any.title, "Саратов-1 → Балаково")

        let train = SavedRoute(
            trainNumber: "016А",
            from: "Саратов-1",
            to: "Балаково",
            createdAt: Fx.d(Fx.t0),
            lastUsedAt: Fx.d(Fx.t0)
        )
        XCTAssertEqual(train.title, "016А · Саратов-1 → Балаково")
    }

    // MARK: - Matcher

    func testMatchesFoldedStationNames() {
        let route = SavedRoute(
            from: "  саратов-1 ",
            to: "БАЛАКОВО",
            createdAt: Fx.d(Fx.t0),
            lastUsedAt: Fx.d(Fx.t0)
        )
        XCTAssertTrue(SavedRoutesMatcher.matches(moscowBalakovo, route: route))

        // «ё» folds to «е».
        let yolki = template("047Ж", ["Москва", "Ёлкино"])
        let yoRoute = SavedRoute(
            from: "москва",
            to: "елкино",
            createdAt: Fx.d(Fx.t0),
            lastUsedAt: Fx.d(Fx.t0)
        )
        XCTAssertTrue(SavedRoutesMatcher.matches(yolki, route: yoRoute))
    }

    func testMatchesRequiresStationOrder() {
        let backwards = SavedRoute(
            from: "Балаково",
            to: "Саратов-1",
            createdAt: Fx.d(Fx.t0),
            lastUsedAt: Fx.d(Fx.t0)
        )
        XCTAssertFalse(SavedRoutesMatcher.matches(moscowBalakovo, route: backwards))

        let missing = SavedRoute(
            from: "Саратов-1",
            to: "Тюмень",
            createdAt: Fx.d(Fx.t0),
            lastUsedAt: Fx.d(Fx.t0)
        )
        XCTAssertFalse(SavedRoutesMatcher.matches(moscowBalakovo, route: missing))

        let empty = SavedRoute(from: "", to: "Балаково", createdAt: Fx.d(Fx.t0), lastUsedAt: Fx.d(Fx.t0))
        XCTAssertFalse(SavedRoutesMatcher.matches(moscowBalakovo, route: empty))
    }

    func testMatchesTrainNumber() {
        let base = SavedRoute(
            trainNumber: "16а",
            from: "Саратов-1",
            to: "Балаково",
            createdAt: Fx.d(Fx.t0),
            lastUsedAt: Fx.d(Fx.t0)
        )
        XCTAssertTrue(SavedRoutesMatcher.matches(moscowBalakovo, route: base))

        var other = base
        other.trainNumber = "102"
        XCTAssertFalse(SavedRoutesMatcher.matches(moscowBalakovo, route: other))

        other.trainNumber = nil
        XCTAssertTrue(SavedRoutesMatcher.matches(moscowBalakovo, route: other))
    }

    func testPinFromTemplate() {
        let date = Fx.d(Fx.t0 + 42)
        let route = SavedRoutesMatcher.pin(from: moscowBalakovo, at: date)
        XCTAssertEqual(route.trainNumber, "016А")
        XCTAssertEqual(route.from, "Москва-Павелецкая")
        XCTAssertEqual(route.to, "Балаково")
        XCTAssertEqual(route.createdAt, date)
        XCTAssertEqual(route.lastUsedAt, date)
        XCTAssertTrue(SavedRoutesMatcher.matches(moscowBalakovo, route: route))
    }

    func testOrderPutsPinnedFirstByRecency() {
        let a = template("001", ["Москва", "Тверь"])
        let b = template("002", ["Москва", "Псков"])
        let c = template("003", ["Москва", "Орёл"])
        let templates = [a, b, c]

        let older = SavedRoute(
            trainNumber: "003",
            from: "Москва",
            to: "Орёл",
            createdAt: Fx.d(Fx.t0),
            lastUsedAt: Fx.d(Fx.t0 + 100)
        )
        let newer = SavedRoute(
            from: "Москва",
            to: "Псков",
            createdAt: Fx.d(Fx.t0),
            lastUsedAt: Fx.d(Fx.t0 + 500)
        )

        let ordered = SavedRoutesMatcher.order(templates, pinned: [older, newer])
        XCTAssertEqual(ordered.map(\.trainNumber), ["002", "003", "001"])
        // Non-pinned relative order is untouched.
        XCTAssertEqual(Array(ordered.dropFirst(2)).map(\.trainNumber), ["001"])
    }

    func testOrderDedupesAndToleratesEmptyPins() {
        let a = template("001", ["Москва", "Тверь"])
        let b = template("002", ["Москва", "Псков"])

        let viaPskov = SavedRoute(from: "Москва", to: "Псков", createdAt: Fx.d(Fx.t0), lastUsedAt: Fx.d(Fx.t0))
        let alsoPskov = SavedRoute(
            trainNumber: "002",
            from: "Москва",
            to: "Псков",
            createdAt: Fx.d(Fx.t0),
            lastUsedAt: Fx.d(Fx.t0 + 60)
        )

        let ordered = SavedRoutesMatcher.order([a, b], pinned: [viaPskov, alsoPskov])
        XCTAssertEqual(ordered.map(\.trainNumber), ["002", "001"])

        XCTAssertEqual(
            SavedRoutesMatcher.order([a, b], pinned: []).map(\.trainNumber),
            ["001", "002"]
        )
        XCTAssertTrue(SavedRoutesMatcher.order([], pinned: [viaPskov]).isEmpty)
    }
}
