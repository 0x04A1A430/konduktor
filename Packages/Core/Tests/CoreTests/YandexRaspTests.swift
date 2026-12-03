import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import Core

// MARK: - Mock transport

final class YandexRaspMockProtocol: URLProtocol {

    enum Failure: Error {
        case noHandler
    }

    private static let lock = NSLock()
    private static var storedHandler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    private static var storedRequests: [URLRequest] = []

    static func setHandler(_ handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)) {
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

    private static func currentHandler() -> ((URLRequest) throws -> (HTTPURLResponse, Data))? {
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
            let (response, data) = try handler(request)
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

final class YandexRaspTests: XCTestCase {

    private var cacheDirectories: [URL] = []

    override func setUp() {
        super.setUp()
        YandexRaspMockProtocol.reset()
    }

    override func tearDown() {
        YandexRaspMockProtocol.reset()
        for directory in cacheDirectories {
            try? FileManager.default.removeItem(at: directory)
        }
        cacheDirectories = []
        super.tearDown()
    }

    // MARK: Fixtures

    /// 2026-12-03 09:00 MSK.
    private let base: TimeInterval = 1_796_277_600

    private var date: Date { Date(timeIntervalSince1970: base) }

    private var twoSegmentsJSON: String {
        """
        {
          "pagination": { "total": 2 },
          "segments": [
            {
              "thread": { "number": "016А", "title": "Москва → Саратов", "vehicle": "Поезд" },
              "from": { "title": "Москва-Павелецкая", "station_type": "station", "transport_type": "train" },
              "to": { "title": "Саратов-1", "station_type": "station", "transport_type": "train" },
              "departure": "2026-12-03T11:40:00+03:00",
              "arrival": "2026-12-04T08:05:00+03:00",
              "duration": 73500,
              "stops": [
                {
                  "name": "Рязань-1",
                  "arrival": "2026-12-03T14:02:00+03:00",
                  "departure": "2026-12-03T14:06:00+03:00",
                  "time_zone": "Europe/Moscow"
                }
              ]
            },
            {
              "thread": { "number": "132Н", "title": "Москва → Балаково" },
              "from": { "title": "Москва-Казанская", "station_type": "station", "transport_type": "train" },
              "to": { "title": "Балаково", "station_type": "station", "transport_type": "train" },
              "departure": "2026-12-03T18:10:00+03",
              "arrival": "2026-12-04T09:25:00+03",
              "stops": []
            }
          ]
        }
        """
    }

    // MARK: Helpers

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [YandexRaspMockProtocol.self]
        configuration.timeoutIntervalForRequest = 5
        configuration.timeoutIntervalForResource = 5
        return URLSession(configuration: configuration)
    }

    private func makeCacheDirectory() -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("YandexRaspTests-\(UUID().uuidString)", isDirectory: true)
        cacheDirectories.append(url)
        return url
    }

    private func makeClient(
        apiKey: String = "test-key",
        cacheDirectory: URL? = nil,
        now: (@Sendable () -> Date)? = nil
    ) -> YandexRaspClient {
        let config = YandexRaspConfig(apiKey: apiKey)
        let cache = cacheDirectory ?? makeCacheDirectory()
        if let now {
            return YandexRaspClient(config: config, session: makeSession(), cacheDirectory: cache, now: now)
        }
        return YandexRaspClient(config: config, session: makeSession(), cacheDirectory: cache)
    }

    private static func respond(
        status: Int,
        body: String,
        request: URLRequest
    ) -> (HTTPURLResponse, Data) {
        let url = request.url ?? URL(string: "https://api.rasp.yandex.net/v3.0/search")!
        let response = HTTPURLResponse(
            url: url,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response, Data(body.utf8))
    }

    private func stub(status: Int, body: String) {
        YandexRaspMockProtocol.setHandler { request in
            Self.respond(status: status, body: body, request: request)
        }
    }

    // MARK: 200

    func testSearchParsesTwoSegmentsAndBuildsRequest() async throws {
        stub(status: 200, body: twoSegmentsJSON)

        let client = makeClient()
        let segments = try await client.search(from: "Москва-Павелецкая", to: "Саратов-1", date: date)

        XCTAssertEqual(segments.count, 2)

        XCTAssertEqual(segments[0].trainNumber, "016А")
        XCTAssertEqual(segments[0].routeTitle, "Москва → Саратов")
        XCTAssertEqual(segments[0].from.name, "Москва-Павелецкая")
        XCTAssertNil(segments[0].from.timeZoneID)
        XCTAssertEqual(segments[0].to.name, "Саратов-1")
        XCTAssertEqual(segments[0].departure, Date(timeIntervalSince1970: base + 2 * 3600 + 40 * 60))
        XCTAssertEqual(segments[0].arrival, Date(timeIntervalSince1970: base + 23 * 3600 + 5 * 60))
        XCTAssertEqual(segments[0].stops.count, 1)
        XCTAssertEqual(segments[0].stops[0].name, "Рязань-1")
        XCTAssertEqual(segments[0].stops[0].arrival, Date(timeIntervalSince1970: base + 5 * 3600 + 2 * 60))
        XCTAssertEqual(segments[0].stops[0].timeZoneID, "Europe/Moscow")

        // Bare "+03" offset is normalized to "+03:00".
        XCTAssertEqual(segments[1].departure, Date(timeIntervalSince1970: base + 9 * 3600 + 10 * 60))
        XCTAssertEqual(segments[1].arrival, Date(timeIntervalSince1970: base + 24 * 3600 + 25 * 60))
        XCTAssertTrue(segments[1].stops.isEmpty)

        XCTAssertEqual(YandexRaspMockProtocol.requestCount, 1)
        let urlString = try XCTUnwrap(YandexRaspMockProtocol.requests.first?.url?.absoluteString)
        XCTAssertTrue(urlString.contains("/v3.0/search?"), urlString)
        XCTAssertTrue(urlString.contains("transport_types=train"), urlString)
        XCTAssertTrue(urlString.contains("apikey=test-key"), urlString)
        XCTAssertTrue(urlString.contains("limit=10"), urlString)
        XCTAssertTrue(urlString.contains("lang=ru_RU"), urlString)
        XCTAssertTrue(urlString.contains("date=\(YandexRaspDate.dayString(date))"), urlString)
        XCTAssertTrue(urlString.contains("from=Москва") || urlString.contains("from=%D0%9C"), urlString)
    }

    // MARK: HTTP errors

    func testUnauthorizedMapsToUnauthorized() async {
        stub(status: 401, body: "{}")
        let client = makeClient()

        do {
            _ = try await client.search(from: "Москва", to: "Балаково", date: date)
            XCTFail("Expected .unauthorized")
        } catch {
            XCTAssertEqual(error as? YandexRaspError, .unauthorized)
        }
    }

    func testRateLimitedMapsToRateLimited() async {
        stub(status: 429, body: "{}")
        let client = makeClient()

        do {
            _ = try await client.search(from: "Москва", to: "Балаково", date: date)
            XCTFail("Expected .rateLimited")
        } catch {
            XCTAssertEqual(error as? YandexRaspError, .rateLimited)
        }
    }

    func testServerErrorMapsToBadResponse() async {
        stub(status: 503, body: "{}")
        let client = makeClient()

        do {
            _ = try await client.search(from: "Москва", to: "Балаково", date: date)
            XCTFail("Expected .badResponse(503)")
        } catch {
            XCTAssertEqual(error as? YandexRaspError, .badResponse(503))
        }
    }

    // MARK: Payload errors

    func testEmptySegmentsMapsToEmpty() async {
        stub(status: 200, body: #"{"segments": []}"#)
        let client = makeClient()

        do {
            _ = try await client.search(from: "Москва", to: "Балаково", date: date)
            XCTFail("Expected .empty")
        } catch {
            XCTAssertEqual(error as? YandexRaspError, .empty)
        }
    }

    func testGarbageBodyMapsToDecoding() async {
        stub(status: 200, body: "not json at all")
        let client = makeClient()

        do {
            _ = try await client.search(from: "Москва", to: "Балаково", date: date)
            XCTFail("Expected .decoding")
        } catch {
            XCTAssertEqual(error as? YandexRaspError, .decoding)
        }
    }

    func testMissingKeyDoesNotSendRequest() async {
        let client = makeClient(apiKey: "")

        do {
            _ = try await client.search(from: "Москва", to: "Балаково", date: date)
            XCTFail("Expected .missingKey")
        } catch {
            XCTAssertEqual(error as? YandexRaspError, .missingKey)
        }
        XCTAssertEqual(YandexRaspMockProtocol.requestCount, 0)
    }

    // MARK: Cache

    func testCacheHitAvoidsSecondRequest() async throws {
        stub(status: 200, body: twoSegmentsJSON)
        let client = makeClient()

        let first = try await client.search(from: "Москва-Павелецкая", to: "Саратов-1", date: date)
        let second = try await client.search(from: "Москва-Павелецкая", to: "Саратов-1", date: date)

        XCTAssertEqual(YandexRaspMockProtocol.requestCount, 1)
        XCTAssertEqual(first, second)
    }

    func testExpiredCacheRefetches() async throws {
        let cache = makeCacheDirectory()
        let start = date
        let first = makeClient(cacheDirectory: cache, now: { start })

        stub(status: 200, body: twoSegmentsJSON)
        _ = try await first.search(from: "Москва-Павелецкая", to: "Саратов-1", date: date)
        XCTAssertEqual(YandexRaspMockProtocol.requestCount, 1)

        let later = start.addingTimeInterval(25 * 60 * 60)
        let second = makeClient(cacheDirectory: cache, now: { later })
        _ = try await second.search(from: "Москва-Павелецкая", to: "Саратов-1", date: date)
        XCTAssertEqual(YandexRaspMockProtocol.requestCount, 2)
    }

    // MARK: Trip mapping

    func testTripMappingOrderTimesAndZones() async throws {
        stub(status: 200, body: twoSegmentsJSON)
        let client = makeClient()
        let segments = try await client.search(from: "Москва-Павелецкая", to: "Саратов-1", date: date)
        let segment = segments[0]

        let trip = client.trip(segment: segment, delay: nil)

        XCTAssertEqual(trip.trainNumber, "016А")
        XCTAssertEqual(trip.stations.map(\.name), ["Москва-Павелецкая", "Рязань-1", "Саратов-1"])

        XCTAssertNil(trip.stations[0].arrival)
        XCTAssertEqual(trip.stations[0].departure, segment.departure)
        XCTAssertEqual(trip.stations[1].arrival, segment.stops[0].arrival)
        XCTAssertEqual(trip.stations[1].departure, segment.stops[0].departure)
        XCTAssertEqual(trip.stations[2].arrival, segment.arrival)
        XCTAssertNil(trip.stations[2].departure)

        XCTAssertEqual(trip.stations[0].timeZoneID, "Europe/Moscow")
        XCTAssertEqual(trip.stations[1].timeZoneID, "Europe/Moscow")
        XCTAssertEqual(trip.stations[2].timeZoneID, "Europe/Saratov")

        for station in trip.stations {
            XCTAssertEqual(station.platform, .unknown)
            XCTAssertNil(station.note)
            XCTAssertFalse(station.isTechnical)
        }
        XCTAssertEqual(trip.startDate, segment.departure)
    }

    func testTripMappingAppliesDelay() async throws {
        stub(status: 200, body: twoSegmentsJSON)
        let client = makeClient()
        let segments = try await client.search(from: "Москва-Павелецкая", to: "Саратов-1", date: date)
        let segment = segments[0]

        let delay = Delay(minutes: 15, recordedAt: segment.departure.addingTimeInterval(-3600))
        let trip = client.trip(segment: segment, delay: delay)

        XCTAssertEqual(trip.stations[0].departure, segment.departure.addingTimeInterval(15 * 60))
        XCTAssertEqual(trip.stations[1].arrival, segment.stops[0].arrival?.addingTimeInterval(15 * 60))
        XCTAssertEqual(trip.stations[2].arrival, segment.arrival.addingTimeInterval(15 * 60))
    }

    // MARK: Thread normalization

    func testThreadKeepsDisplayNumberAndNormalizedDigits() throws {
        let json = #"{"number": "016А", "title": "Москва → Саратов"}"#
        let thread = try JSONDecoder().decode(YandexRaspThread.self, from: Data(json.utf8))

        XCTAssertEqual(thread.number, "016А")
        XCTAssertEqual(thread.trainNumber, "016")
        XCTAssertEqual(thread.title, "Москва → Саратов")
    }
}
