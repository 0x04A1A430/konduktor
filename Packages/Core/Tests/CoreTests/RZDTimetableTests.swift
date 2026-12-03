import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import Core

// MARK: - Mock transport

final class RZDMockProtocol: URLProtocol {

    enum Failure: Error {
        case noHandler
    }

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

    static var requests: [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return storedRequests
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
            client?.urlProtocol(self, didFailWithError: Failure.noHandler)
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

final class RZDTimetableTests: XCTestCase {

    private var cacheDirectories: [URL] = []

    private let moscow = TimeZone(identifier: "Europe/Moscow")!
    private let samara = TimeZone(identifier: "Europe/Samara")!

    override func setUp() {
        super.setUp()
        RZDMockProtocol.reset()
    }

    override func tearDown() {
        RZDMockProtocol.reset()
        for directory in cacheDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        cacheDirectories = []
        super.tearDown()
    }

    // MARK: Helpers

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RZDMockProtocol.self]
        configuration.httpCookieStorage = nil
        configuration.timeoutIntervalForRequest = 5
        return URLSession(configuration: configuration)
    }

    private func makeCacheDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("RZDTest-\(UUID().uuidString)", isDirectory: true)
        cacheDirectories.append(url)
        return url
    }

    /// 2026-12-03 12:00 Europe/Moscow.
    private var searchDate: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = moscow
        var components = DateComponents()
        components.year = 2026
        components.month = 12
        components.day = 3
        components.hour = 12
        return calendar.date(from: components)!
    }

    private func makeClient(
        clock: TripClock? = nil,
        cacheDirectory: URL? = nil
    ) -> RZDTimetableClient {
        RZDTimetableClient(
            session: makeSession(),
            cacheDirectory: cacheDirectory ?? makeCacheDirectory(),
            clock: clock ?? FixedClock(now: searchDate),
            calendarTimeZone: moscow
        )
    }

    private func makeResolver(
        clock: TripClock? = nil,
        cacheDirectory: URL? = nil
    ) -> RZDStationResolver {
        RZDStationResolver(
            session: makeSession(),
            cacheDirectory: cacheDirectory ?? makeCacheDirectory(),
            clock: clock ?? FixedClock(now: searchDate)
        )
    }

    private func respond(
        _ request: URLRequest,
        status: Int = 200,
        body: String,
        headers: [String: String] = ["Content-Type": "application/json"]
    ) throws -> (Int, [String: String], Data) {
        (status, headers, Data(body.utf8))
    }

    private func stub(status: Int = 200, body: String, headers: [String: String] = ["Content-Type": "application/json"]) {
        RZDMockProtocol.setHandler { request in
            try self.respond(request, status: status, body: body, headers: headers)
        }
    }

    // MARK: Fixtures

    private let suggesterJSON = """
    [
      {"n":"БАЛАКОВО","c":"6200080"},
      {"n":"БАЛАКОВО-ПАССАЖИРСКОЕ","c":"6200100"}
    ]
    """

    private let ridJSON = """
    {"result":"RID","rid":"RID-1","sessionId":"SESS1"}
    """

    private let trainsJSON = """
    {
      "result": "OK",
      "tp": [
        {
          "list": [
            {
              "number": "016А",
              "number2": "016",
              "station0": "САРАТОВ-1",
              "station1": "МОСКВА-ПАВЕЛЕЦКАЯ",
              "time0": "11:40",
              "time1": "08:05",
              "date0": "03.12.2026",
              "date1": "04.12.2026"
            }
          ]
        }
      ]
    }
    """

    private func stubRIDFlow() {
        RZDMockProtocol.setHandler { [weak self] request in
            guard let self else { throw RZDMockProtocol.Failure.noHandler }
            let query = request.url?.query ?? ""
            if query.contains("rid=") {
                return try self.respond(request, body: self.trainsJSON)
            }
            return try self.respond(request, body: self.ridJSON)
        }
    }

    // MARK: Station resolution

    func testSuggesterDecodesAndPrefersExactMatch() async throws {
        stub(body: suggesterJSON)
        let resolver = makeResolver()

        let exact = try await resolver.resolve("балаково")
        XCTAssertEqual(exact.c, "6200080")
        XCTAssertEqual(exact.n, "БАЛАКОВО")

        // Prefix query folds to "балак" and must pick the shortest prefix.
        let prefix = try await resolver.resolve("Балак")
        XCTAssertEqual(prefix.c, "6200080")
    }

    func testSuggesterSendsStationNameInQuery() async throws {
        stub(body: suggesterJSON)
        let resolver = makeResolver()
        _ = try await resolver.resolve("Балаково")

        let url = try XCTUnwrap(RZDMockProtocol.requests.first?.url?.absoluteString)
        XCTAssertTrue(url.contains("/suggester"), url)
        XCTAssertTrue(url.contains("compactMode=y"), url)
        XCTAssertTrue(url.contains("lang=ru"), url)
        XCTAssertTrue(url.contains("stationNamePart="), url)
        XCTAssertTrue(url.contains("6200080") == false, url)
    }

    func testSuggesterMemoryCacheAvoidsSecondRequest() async throws {
        stub(body: suggesterJSON)
        let resolver = makeResolver()

        _ = try await resolver.resolve("Балаково")
        _ = try await resolver.resolve("Балаково")

        XCTAssertEqual(RZDMockProtocol.requestCount, 1)
    }

    func testUnknownStationMapsToNoStationCode() async {
        stub(body: "[]")
        let resolver = makeResolver()

        do {
            _ = try await resolver.resolve("Несуществующая")
            XCTFail("Expected .noStationCode")
        } catch {
            XCTAssertEqual(error as? RZDTimetableError, .noStationCode("Несуществующая"))
        }
    }

    // MARK: Search

    func testTwoStepRIDFlowReturnsTrains() async throws {
        stubRIDFlow()
        let client = makeClient()

        let timetable = try await client.search(from: "6200080", to: "2000000", date: searchDate)

        XCTAssertEqual(timetable.trains.count, 1)
        XCTAssertEqual(timetable.trains[0].number, "016А")
        XCTAssertEqual(timetable.trains[0].number2, "016")
        XCTAssertEqual(timetable.trains[0].station0, "САРАТОВ-1")
        XCTAssertEqual(timetable.trains[0].time0, "11:40")
        XCTAssertEqual(timetable.trains[0].date1, "04.12.2026")
        XCTAssertEqual(timetable.rid, "RID-1")
        XCTAssertFalse(timetable.offline)

        XCTAssertEqual(RZDMockProtocol.requestCount, 2)
        let requests = RZDMockProtocol.requests
        XCTAssertEqual(requests.allSatisfy { $0.httpMethod == "POST" }, true)

        let second = try XCTUnwrap(requests.last?.url?.absoluteString)
        XCTAssertTrue(second.contains("rid=RID-1"), second)
        XCTAssertTrue(second.contains("SESSION_ID=SESS1"), second)
        XCTAssertTrue(second.contains("STRUCTURE_ID=735"), second)
        XCTAssertTrue(second.contains("layer_id=5371"), second)

        let first = try XCTUnwrap(requests.first?.url?.absoluteString)
        XCTAssertFalse(first.contains("rid="), first)
    }

    func testSingleShotResponseIsAcceptedWithoutRIDRetry() async throws {
        stub(body: trainsJSON)
        let client = makeClient()

        let timetable = try await client.search(from: "6200080", to: "2000000", date: searchDate)

        XCTAssertEqual(timetable.trains.count, 1)
        XCTAssertEqual(RZDMockProtocol.requestCount, 1)
    }

    func testRIDWithoutIdentifierMapsToBadResponse() async {
        stub(body: #"{"result":"RID"}"#)
        let client = makeClient()

        do {
            _ = try await client.search(from: "6200080", to: "2000000", date: searchDate)
            XCTFail("Expected .badResponse")
        } catch {
            XCTAssertEqual(error as? RZDTimetableError, .badResponse)
        }
        XCTAssertEqual(RZDMockProtocol.requestCount, 1)
    }

    func testCaptchaMarkerMapsToCaptcha() async {
        stub(
            body: "<html><body>Введите символы с картинки</body></html>",
            headers: ["Content-Type": "text/html; charset=utf-8"]
        )
        let client = makeClient()

        do {
            _ = try await client.search(from: "6200080", to: "2000000", date: searchDate)
            XCTFail("Expected .captcha")
        } catch {
            XCTAssertEqual(error as? RZDTimetableError, .captcha)
        }
    }

    func testTooManyRequestsMapsToBlocked() async {
        stub(status: 429, body: "{}")
        let client = makeClient()

        do {
            _ = try await client.search(from: "6200080", to: "2000000", date: searchDate)
            XCTFail("Expected .blocked(429)")
        } catch {
            XCTAssertEqual(error as? RZDTimetableError, .blocked(429))
        }
    }

    func testForbiddenMapsToBlocked() async {
        stub(status: 403, body: "{}")
        let client = makeClient()

        do {
            _ = try await client.search(from: "6200080", to: "2000000", date: searchDate)
            XCTFail("Expected .blocked(403)")
        } catch {
            XCTAssertEqual(error as? RZDTimetableError, .blocked(403))
        }
    }

    func testEmptyResultMapsToEmpty() async {
        stub(body: #"{"result":"OK","tp":[{"list":[]}]}"#)
        let client = makeClient()

        do {
            _ = try await client.search(from: "6200080", to: "2000000", date: searchDate)
            XCTFail("Expected .empty")
        } catch {
            XCTAssertEqual(error as? RZDTimetableError, .empty)
        }
    }

    func testGarbageBodyMapsToDecoding() async {
        stub(body: "not json at all")
        let client = makeClient()

        do {
            _ = try await client.search(from: "6200080", to: "2000000", date: searchDate)
            XCTFail("Expected .decoding")
        } catch {
            XCTAssertEqual(error as? RZDTimetableError, .decoding)
        }
    }

    func testSearchResolvesStationNamesWhenCodesAreMissing() async throws {
        RZDMockProtocol.setHandler { [weak self] request in
            guard let self else { throw RZDMockProtocol.Failure.noHandler }
            if request.url?.path.contains("suggester") == true {
                let components = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)
                let query = components?.queryItems?.first { $0.name == "stationNamePart" }?.value ?? ""
                if query.contains("Москва") {
                    return try self.respond(request, body: #"[{"n":"МОСКВА","c":"2000000"}]"#)
                }
                return try self.respond(request, body: #"[{"n":"БАЛАКОВО","c":"6200080"}]"#)
            }
            if request.url?.query?.contains("rid=") == true {
                return try self.respond(request, body: self.trainsJSON)
            }
            return try self.respond(request, body: self.ridJSON)
        }

        let client = makeClient()
        let timetable = try await client.search(from: "Балаково", to: "Москва", date: searchDate)

        XCTAssertEqual(timetable.trains.count, 1)
        XCTAssertEqual(RZDMockProtocol.requestCount, 4) // 2 suggester + RID + payload
    }

    // MARK: Cache

    func testCachedSecondCallDoesNotHitNetwork() async throws {
        stubRIDFlow()
        let cache = makeCacheDirectory()
        let client = makeClient(cacheDirectory: cache)

        let first = try await client.search(from: "6200080", to: "2000000", date: searchDate)
        XCTAssertEqual(RZDMockProtocol.requestCount, 2)
        XCTAssertFalse(first.offline)

        let second = try await client.search(from: "6200080", to: "2000000", date: searchDate)

        XCTAssertEqual(RZDMockProtocol.requestCount, 2)
        XCTAssertTrue(second.offline)
        XCTAssertEqual(second.trains, first.trains)
        XCTAssertEqual(second.rid, first.rid)
        XCTAssertEqual(second.fetchedAt, first.fetchedAt)
    }

    func testExpiredCacheRefetches() async throws {
        let cache = makeCacheDirectory()
        let start = searchDate
        let first = makeClient(clock: FixedClock(now: start), cacheDirectory: cache)
        stubRIDFlow()
        _ = try await first.search(from: "6200080", to: "2000000", date: searchDate)
        XCTAssertEqual(RZDMockProtocol.requestCount, 2)

        let later = start.addingTimeInterval(2 * 60 * 60)
        let second = makeClient(clock: FixedClock(now: later), cacheDirectory: cache)
        _ = try await second.search(from: "6200080", to: "2000000", date: searchDate)
        XCTAssertEqual(RZDMockProtocol.requestCount, 4)
    }

    // MARK: Trip mapping

    func testTripBuildsTwoStationsWithSamaraTimeZone() {
        let client = makeClient()
        let train = RZDTrain(
            number: "016А",
            number2: "016",
            time0: "11:40",
            time1: "08:05",
            date0: "03.12.2026",
            date1: "04.12.2026"
        )

        let trip = client.trip(
            train: train,
            from: "Саратов-1",
            to: "Москва-Павелецкая",
            date: searchDate,
            timeZone: samara
        )

        XCTAssertEqual(trip.trainNumber, "016")
        XCTAssertEqual(trip.stations.count, 2)
        XCTAssertEqual(trip.stations[0].name, "Саратов-1")
        XCTAssertEqual(trip.stations[1].name, "Москва-Павелецкая")
        XCTAssertEqual(trip.stations[0].timeZoneID, "Europe/Samara")
        XCTAssertEqual(trip.stations[1].timeZoneID, "Europe/Samara")
        XCTAssertNil(trip.stations[0].arrival)
        XCTAssertNil(trip.stations[1].departure)

        XCTAssertEqual(trip.stations[0].departure, expected(samara, day: 3, hour: 11, minute: 40))
        XCTAssertEqual(trip.stations[1].arrival, expected(samara, day: 4, hour: 8, minute: 5))
        XCTAssertEqual(trip.startDate, trip.stations[0].departure)
    }

    func testTripWithStopsRollsPastMidnight() {
        let client = makeClient()
        let train = RZDTrain(
            number: "016А",
            time0: "23:10",
            time1: "08:05",
            date0: "03.12.2026",
            date1: "04.12.2026",
            stops: [
                RZDStop(name: "Рязань-1", arrival: "02:30", departure: "02:42", stopMinutes: 12),
            ]
        )

        let trip = client.trip(
            train: train,
            from: "Саратов-1",
            to: "Москва-Павелецкая",
            date: searchDate,
            timeZone: moscow
        )

        XCTAssertEqual(trip.stations.count, 3)
        XCTAssertEqual(trip.stations[1].name, "Рязань-1")
        XCTAssertEqual(trip.stations[1].arrival, expected(moscow, day: 4, hour: 2, minute: 30))
        XCTAssertEqual(trip.stations[1].departure, expected(moscow, day: 4, hour: 2, minute: 42))
        XCTAssertEqual(trip.stations[1].dwellMinutes, 12)
        XCTAssertEqual(trip.stations[2].arrival, expected(moscow, day: 4, hour: 8, minute: 5))
    }

    // MARK: Stops detail

    func testStopsDetailParsesPipeRows() async throws {
        let detailJSON = """
        {
          "result": "OK",
          "tp": [
            {
              "list": [
                {
                  "number": "016А",
                  "number2": "016",
                  "stops": [
                    "РЯЗАНЬ-1 | 02:30 | 02:42 | 12",
                    "ВОРОНЕЖ-1 | 06:10 | 06:25 | 15"
                  ]
                }
              ]
            }
          ]
        }
        """
        stub(body: detailJSON)
        let client = makeClient()

        let stops = try await client.stops(rid: "RID-1", trainNumber: "016")

        XCTAssertEqual(stops.count, 2)
        XCTAssertEqual(stops[0].name, "РЯЗАНЬ-1")
        XCTAssertEqual(stops[0].arrival, "02:30")
        XCTAssertEqual(stops[0].departure, "02:42")
        XCTAssertEqual(stops[0].stopMinutes, 12)
        XCTAssertEqual(stops[1].name, "ВОРОНЕЖ-1")
    }

    func testStopsForUnknownTrainReturnEmpty() async throws {
        stub(body: #"{"result":"OK","tp":[]}"#)
        let client = makeClient()

        let stops = try await client.stops(rid: "RID-1", trainNumber: "999")
        XCTAssertTrue(stops.isEmpty)
    }

    // MARK: Helpers

    private func expected(_ timeZone: TimeZone, day: Int, hour: Int, minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var components = DateComponents()
        components.year = 2026
        components.month = 12
        components.day = day
        components.hour = hour
        components.minute = minute
        return calendar.date(from: components)!
    }
}
