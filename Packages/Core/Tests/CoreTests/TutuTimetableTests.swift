import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import Core

// MARK: - Mock transport

final class TutuMockProtocol: URLProtocol {

    typealias Handler = (URLRequest) throws -> (Int, [String: String], Data)

    private static let lock = NSLock()
    private static var storedHandler: Handler?
    private static var storedRequests: [URLRequest] = []

    static func setHandler(_ handler: @escaping Handler) {
        lock.lock()
        storedHandler = handler
        lock.unlock()
    }

    static var requestCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return storedRequests.count
    }

    static func reset() {
        lock.lock()
        storedHandler = nil
        storedRequests = []
        lock.unlock()
    }

    private static func currentHandler() -> Handler? {
        lock.lock()
        defer { lock.unlock() }
        return storedHandler
    }

    private static func record(_ request: URLRequest) {
        lock.lock()
        storedRequests.append(request)
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.record(request)
        guard let handler = Self.currentHandler() else {
            client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
            return
        }
        do {
            let (status, headers, data) = try handler(request)
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: headers
            )!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

// MARK: - Tests

final class TutuTimetableTests: XCTestCase {

    private var cacheDirectories: [URL] = []
    private let moscow = TimeZone(identifier: "Europe/Moscow")!

    override func setUp() {
        super.setUp()
        TutuMockProtocol.reset()
    }

    override func tearDown() {
        TutuMockProtocol.reset()
        for directory in cacheDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        cacheDirectories = []
        super.tearDown()
    }

    // MARK: Helpers

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [TutuMockProtocol.self]
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 5
        return URLSession(configuration: configuration)
    }

    private func makeClient() -> TutuTimetableClient {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("tutu-tests-\(UUID().uuidString)", isDirectory: true)
        cacheDirectories.append(directory)
        return TutuTimetableClient(
            session: makeSession(),
            cacheDirectory: directory,
            clock: { Fx.d(Fx.t0) },
            userAgent: "TutuTests/1.0"
        )
    }

    private func fixture(_ name: String) throws -> Data {
        let bundle = Bundle.module
        let url = bundle.url(forResource: name, withExtension: "html", subdirectory: "Fixtures")
            ?? bundle.url(forResource: name, withExtension: "html")
        guard let url else {
            throw XCTSkip("Fixture \(name).html is not in the test bundle")
        }
        return try Data(contentsOf: url)
    }

    private func serveFixtures() throws {
        let board = try fixture("board-atkarsk")
        let route = try fixture("route-047i")
        TutuMockProtocol.setHandler { request in
            let path = request.url?.absoluteString ?? ""
            if path.contains("view_d.php") {
                return (200, ["Content-Type": "text/html; charset=utf-8"], route)
            }
            return (200, ["Content-Type": "text/html; charset=utf-8"], board)
        }
    }

    // MARK: Board

    func testBoardParsesAtkarskFixture() async throws {
        try serveFixtures()
        let client = makeClient()

        let trains = try await client.board(for: "Аткарск")

        XCTAssertGreaterThanOrEqual(trains.count, 5)
        XCTAssertTrue(trains.allSatisfy { !$0.routeHash.isEmpty })

        let train = try XCTUnwrap(trains.first { $0.number == "047Й" })
        XCTAssertEqual(train.routeHash, "179ad181")
        XCTAssertEqual(train.route, "Москва Павелецкая → Аткарск → Балаково")
        XCTAssertEqual(train.departure, "05:01")
    }

    func testStationSlugTransliteration() {
        let client = makeClient()
        XCTAssertEqual(client.stationSlug(for: "Саратов"), "Saratov")
        XCTAssertEqual(client.stationSlug(for: "Аткарск"), "Atkarsk")
        XCTAssertEqual(client.stationSlug(for: "Балаково"), "Balakovo")
        XCTAssertEqual(client.stationSlug(for: "Москва"), "Moskva")
        XCTAssertEqual(client.stationSlug(for: "Павелецкая"), "Paveleckaya")
        XCTAssertEqual(client.stationSlug(for: "Саратов-1"), "Saratov-1")
    }

    // MARK: Stops

    func testStopsParsesRouteFixture() async throws {
        try serveFixtures()
        let client = makeClient()

        let stops = try await client.stops(hash: "179ad181")

        XCTAssertEqual(stops.count, 22)
        let first = try XCTUnwrap(stops.first)
        XCTAssertEqual(first.name, "Москва Павелецкая")
        XCTAssertNil(first.arrival)
        XCTAssertEqual(first.departure, "14:05")
        XCTAssertNil(first.kilometres)

        let atkarsk = try XCTUnwrap(stops.first { $0.name == "Аткарск" })
        XCTAssertEqual(atkarsk.arrival, "04:59")
        XCTAssertEqual(atkarsk.departure, "05:01")
        XCTAssertEqual(atkarsk.kilometres, 766)

        let last = try XCTUnwrap(stops.last)
        XCTAssertEqual(last.name, "Балаково")
        XCTAssertEqual(last.arrival, "11:24")
        XCTAssertNil(last.departure)
        XCTAssertEqual(last.kilometres, 1062)
    }

    // MARK: Search

    func testSearchFiltersByRouteDirection() async throws {
        try serveFixtures()
        let client = makeClient()

        let schedule = try await client.search(from: "Саратов-1", to: "Москва")

        XCTAssertFalse(schedule.offline)
        XCTAssertEqual(Set(schedule.trains.map(\.number)), ["135Ж", "009Ж"])
        for train in schedule.trains {
            let route = train.route
            let from = try XCTUnwrap(route.range(of: "Саратов-1"))
            let to = try XCTUnwrap(route.range(of: "Москва"))
            XCTAssertLessThan(from.lowerBound, to.lowerBound)
        }

        // The opposite direction is a different set: trains that run
        // Москва → Саратов-1 must not appear in the original search.
        let reverse = try await client.search(from: "Москва", to: "Саратов-1")
        XCTAssertFalse(reverse.trains.contains { $0.number == "135Ж" })
        XCTAssertFalse(reverse.trains.contains { $0.number == "009Ж" })
    }

    // MARK: Trip

    func testTripRollsOverMidnight() async throws {
        try serveFixtures()
        let client = makeClient()

        let trains = try await client.board(for: "Аткарск")
        let train = try XCTUnwrap(trains.first { $0.number == "047Й" })

        let trip = try await client.trip(
            train: train,
            from: "Москва Павелецкая",
            to: "Кирсанов",
            day: Fx.d(Fx.t0),
            timeZone: moscow
        )
        let unwrapped = try XCTUnwrap(trip)
        XCTAssertEqual(unwrapped.stations.first?.name, "Москва Павелецкая")
        XCTAssertEqual(unwrapped.stations.last?.name, "Кирсанов")

        let arrival = try XCTUnwrap(unwrapped.stations.last?.arrival)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = moscow
        let startDay = calendar.startOfDay(for: unwrapped.startDate)
        let endDay = calendar.startOfDay(for: arrival)
        XCTAssertEqual(calendar.dateComponents([.day], from: startDay, to: endDay).day, 1)

        let components = calendar.dateComponents([.hour, .minute], from: arrival)
        XCTAssertEqual(components.hour, 0)
        XCTAssertEqual(components.minute, 12)
    }

    // MARK: Cache

    func testCacheHitAvoidsSecondRequest() async throws {
        try serveFixtures()
        let client = makeClient()

        _ = try await client.board(for: "Аткарск")
        let afterFirst = TutuMockProtocol.requestCount
        XCTAssertGreaterThan(afterFirst, 0)

        _ = try await client.board(for: "Аткарск")
        XCTAssertEqual(TutuMockProtocol.requestCount, afterFirst)

        let first = try await client.search(from: "Саратов-1", to: "Москва")
        XCTAssertFalse(first.offline)
        let afterSearch = TutuMockProtocol.requestCount

        let second = try await client.search(from: "Саратов-1", to: "Москва")
        XCTAssertTrue(second.offline)
        XCTAssertEqual(second.trains, first.trains)
        XCTAssertEqual(TutuMockProtocol.requestCount, afterSearch)
    }

    // MARK: Errors

    func testBlockedOnTooManyRequests() async throws {
        TutuMockProtocol.setHandler { _ in (429, [:], Data()) }
        let client = makeClient()

        do {
            _ = try await client.board(for: "Аткарск")
            XCTFail("Expected .blocked")
        } catch let error as TutuError {
            XCTAssertEqual(error, .blocked(429))
        }
    }

    func testUnknownStationThrowsStationNotFound() async throws {
        let page = Data("<html><body>Станция не найдена</body></html>".utf8)
        TutuMockProtocol.setHandler { _ in (200, ["Content-Type": "text/html"], page) }
        let client = makeClient()

        do {
            _ = try await client.board(for: "Аткарск")
            XCTFail("Expected .stationNotFound")
        } catch let error as TutuError {
            XCTAssertEqual(error, .stationNotFound("Аткарск"))
        }
    }
}
