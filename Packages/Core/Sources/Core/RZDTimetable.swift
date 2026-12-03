import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - RZD timetable protocol
//
// This file talks to the same public endpoints the RZD site
// (https://passport.rzd.ru/timetable/) uses from the browser. There is no
// official, documented timetable API: the protocol below was reconstructed
// from the site's own XHR traffic and is inherently fragile.
//
// 1. Station code resolution
//    GET https://passport.rzd.ru/suggester
//        ?compactMode=y&stationNamePart=<name>&lang=ru&lat=0&lng=0
//    Response: [{"n":"БАЛАКОВО","c":"6200080"}, …]
//
// 2. Timetable search (two-step, cookie-based)
//    POST https://passport.rzd.ru/timetable/public/ru?STRUCTURE_ID=735&layer_id=5371
//    Headers: Content-Type: application/json
//             Accept: application/json, text/javascript, */*; q=0.01
//             X-Requested-With: XMLHttpRequest
//             Referer: https://passport.rzd.ru/timetable/
//             User-Agent: desktop Safari
//    Body: {"dir":0,"code0":"6200080","code1":"2000000","dt0":"03.12.2026","md0":"0"}
//          dir 0 = там (A→B), dir 1 = обратно.
//    First response: {"result":"RID","rid":"…"} — the result is not ready.
//    The client keeps the cookie jar and repeats the same POST once with
//        …&rid=<rid>&SESSION_ID=<sessionId>
//    Second response: {"tp":[{"list":[{"number":"016А","number2":"016",
//        "station0":…,"station1":…,"time0":"11:40","time1":"08:05",
//        "date0":"03.12.2026","date1":"04.12.2026"}]}],"result":"OK"}
//    A single-shot response carrying "tp" directly is also accepted.
//
// 3. Train detail (stops)
//    POST the same URL with &rid=<rid> returns
//        {"tp":[{"list":[{"cars":…,"stops":["РЯЗАНЬ-1 | 14:32 | 14:40 | 8", …]}]}]}
//    Stops arrive as pipe-separated strings in the wild; objects with named
//    fields are tolerated as well.
//
// Known fragility (important):
// - RZD blocks non-Russian IPs / datacenter ranges and answers with a captcha
//   page or HTTP 403/429. The client maps that to `.captcha` / `.blocked`
//   and never retries in a loop; callers must fall back to the bundled
//   timetable.
// - The RID handshake is cookie-bound. Requests without cookies (fresh
//   process, cookie-clearing proxies) may answer `{"result":"RID"}` forever;
//   that surfaces as `.badResponse`.
// - Times are local to each station; only the search date is formatted in
//   the configured calendar zone.
// - No third-party libraries, no UIKit, Foundation only.

// MARK: - Errors

public enum RZDTimetableError: Error, Equatable, Sendable {
    case badURL
    case noStationCode(String)
    case captcha
    case blocked(Int)
    case badResponse
    case decoding
    case empty
}

// MARK: - Direction

public enum RZDTimetableDirection: Int, Codable, Hashable, Sendable {
    case there = 0
    case back = 1
}

// MARK: - Station suggestion

/// One entry of the passport.rzd.ru suggester response.
public struct RZDStationSuggestion: Codable, Hashable, Sendable {
    public let n: String
    public let c: String

    public init(n: String, c: String) {
        self.n = n
        self.c = c
    }

    public init(name: String, code: String) {
        self.init(n: name, c: code)
    }

    public var name: String { n }
    public var code: String { c }

    private enum CodingKeys: String, CodingKey {
        case n
        case c
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        n = try container.decodeIfPresent(String.self, forKey: .n) ?? ""
        c = try container.decodeIfPresent(String.self, forKey: .c) ?? ""
    }
}

// MARK: - Stop

/// A stop of the train detail payload.
///
/// `arrival` / `departure` keep the raw `HH:mm` text as returned by RZD: the
/// site sends wall-clock times without a date, and the date is resolved when
/// the train is mapped to a `Trip`.
public struct RZDStop: Codable, Hashable, Sendable {
    public var name: String
    public var arrival: String?
    public var departure: String?
    public var stopMinutes: Int?
    /// Optional `dd.MM.yyyy` day; absent in the string form of the payload.
    public var date: String?

    public init(
        name: String,
        arrival: String? = nil,
        departure: String? = nil,
        stopMinutes: Int? = nil,
        date: String? = nil
    ) {
        self.name = name
        self.arrival = arrival
        self.departure = departure
        self.stopMinutes = stopMinutes
        self.date = date
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case title
        case station
        case arrival
        case departure
        case stopMinutes
        case stop
        case date
    }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let text = try? single.decode(String.self) {
            self = RZDStop.parsePipeRow(text)
            return
        }

        let container = try decoder.container(keyedBy: CodingKeys.self)
        let flatName = try container.decodeIfPresent(String.self, forKey: .name)
        let title = try container.decodeIfPresent(String.self, forKey: .title)
        let station = try container.decodeIfPresent(String.self, forKey: .station)
        name = flatName ?? title ?? station ?? ""
        arrival = try container.decodeIfPresent(String.self, forKey: .arrival)
        departure = try container.decodeIfPresent(String.self, forKey: .departure)
        date = try container.decodeIfPresent(String.self, forKey: .date)

        if let minutes = try container.decodeIfPresent(Int.self, forKey: .stopMinutes) {
            stopMinutes = minutes
        } else if let minutes = try container.decodeIfPresent(Int.self, forKey: .stop) {
            stopMinutes = minutes
        } else if let text = try container.decodeIfPresent(String.self, forKey: .stopMinutes) {
            stopMinutes = Int(text.trimmingCharacters(in: .whitespaces))
        } else {
            stopMinutes = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(arrival, forKey: .arrival)
        try container.encodeIfPresent(departure, forKey: .departure)
        try container.encodeIfPresent(stopMinutes, forKey: .stopMinutes)
        try container.encodeIfPresent(date, forKey: .date)
    }

    /// "РЯЗАНЬ-1 | 14:32 | 14:40 | 8" → stop with name/times/dwell.
    static func parsePipeRow(_ text: String) -> RZDStop {
        let parts = text
            .split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let name = parts.first ?? ""
        let arrival = parts.count > 1 ? RZDStop.cleanTime(parts[1]) : nil
        let departure = parts.count > 2 ? RZDStop.cleanTime(parts[2]) : nil
        let minutes = parts.count > 3 ? Int(parts[3]) : nil
        return RZDStop(name: name, arrival: arrival, departure: departure, stopMinutes: minutes)
    }

    private static func cleanTime(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != "-", trimmed != "—", trimmed != "–" else { return nil }
        return trimmed
    }
}

// MARK: - Train

/// One train row of the timetable payload.
///
/// Field names differ between the search and the detail payloads, so decoding
/// accepts the aliases used by the site (`trainNumber`, `timeIn`, `timeOut`).
public struct RZDTrain: Codable, Hashable, Sendable {
    public var number: String
    public var number2: String
    public var station0: String
    public var station1: String
    public var time0: String
    public var time1: String
    public var date0: String
    public var date1: String
    public var stops: [RZDStop]

    public init(
        number: String,
        number2: String = "",
        station0: String = "",
        station1: String = "",
        time0: String = "",
        time1: String = "",
        date0: String = "",
        date1: String = "",
        stops: [RZDStop] = []
    ) {
        self.number = number
        self.number2 = number2.isEmpty ? RZDTrain.digits(number) : number2
        self.station0 = station0
        self.station1 = station1
        self.time0 = time0
        self.time1 = time1
        self.date0 = date0
        self.date1 = date1
        self.stops = stops
    }

    private enum CodingKeys: String, CodingKey {
        case number
        case trainNumber
        case number2
        case trainNumber2
        case station0
        case station1
        case time0
        case time1
        case timeIn
        case timeOut
        case date0
        case date1
        case stops
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        let plain = RZDTrain.firstString(container, keys: [.number, .trainNumber]) ?? ""
        let plain2 = RZDTrain.firstString(container, keys: [.number2, .trainNumber2]) ?? ""

        number = plain
        number2 = plain2.isEmpty ? RZDTrain.digits(plain) : plain2
        station0 = try container.decodeIfPresent(String.self, forKey: .station0) ?? ""
        station1 = try container.decodeIfPresent(String.self, forKey: .station1) ?? ""
        time0 = RZDTrain.firstString(container, keys: [.time0, .timeIn]) ?? ""
        time1 = RZDTrain.firstString(container, keys: [.time1, .timeOut]) ?? ""
        date0 = try container.decodeIfPresent(String.self, forKey: .date0) ?? ""
        date1 = try container.decodeIfPresent(String.self, forKey: .date1) ?? ""
        stops = (try? container.decodeIfPresent([RZDStop].self, forKey: .stops)) ?? []
    }

    private static func firstString(
        _ container: KeyedDecodingContainer<CodingKeys>,
        keys: [CodingKeys]
    ) -> String? {
        for key in keys {
            if let value = try? container.decodeIfPresent(String.self, forKey: key) {
                return value
            }
        }
        return nil
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(number, forKey: .number)
        try container.encode(number2, forKey: .number2)
        try container.encode(station0, forKey: .station0)
        try container.encode(station1, forKey: .station1)
        try container.encode(time0, forKey: .time0)
        try container.encode(time1, forKey: .time1)
        try container.encode(date0, forKey: .date0)
        try container.encode(date1, forKey: .date1)
        try container.encode(stops, forKey: .stops)
    }

    /// Digits-only prefix: `"016А"` → `"016"`.
    static func digits(_ raw: String) -> String {
        String(raw.drop(while: { !$0.isNumber }).prefix(while: { $0.isNumber }))
    }
}

// MARK: - Timetable result

/// Result of a timetable search. `offline == true` means the payload was
/// served from the 1-hour disk cache and no request was made.
public struct RZDTimetable: Codable, Hashable, Sendable {
    public var trains: [RZDTrain]
    public var rid: String?
    public var offline: Bool
    public var fetchedAt: Date

    public init(trains: [RZDTrain], rid: String? = nil, offline: Bool = false, fetchedAt: Date) {
        self.trains = trains
        self.rid = rid
        self.offline = offline
        self.fetchedAt = fetchedAt
    }
}

// MARK: - Station resolver

/// Resolves a human station name to an RZD station code via
/// `passport.rzd.ru/suggester`, with an in-memory and a 30-day disk cache.
public final class RZDStationResolver: @unchecked Sendable {

    private struct MemoryEntry {
        let suggestions: [RZDStationSuggestion]
        let savedAt: Date
    }

    private let session: URLSession
    private let cacheDirectory: URL
    private let clock: TripClock
    private let userAgent: String
    private let timeout: TimeInterval = 20
    private let memoryTTL: TimeInterval = 30 * 24 * 60 * 60
    private let lock = NSLock()
    private var memory: [String: MemoryEntry] = [:]

    public init(
        session: URLSession = .shared,
        cacheDirectory: URL? = nil,
        clock: TripClock = SystemClock(),
        userAgent: String = RZDTimetableDefaults.userAgent
    ) {
        self.session = session
        self.cacheDirectory = (cacheDirectory ?? RZDTimetableDefaults.cacheDirectory)
            .appendingPathComponent("RZDTimetable", isDirectory: true)
        self.clock = clock
        self.userAgent = userAgent
    }

    /// Raw suggester response for a partial name.
    public func suggestions(for name: String) async throws -> [RZDStationSuggestion] {
        let query = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { throw RZDTimetableError.noStationCode(name) }

        let stamp = clock.now
        lock.lock()
        if let entry = memory[query], stamp.timeIntervalSince(entry.savedAt) < memoryTTL {
            let cached = entry.suggestions
            lock.unlock()
            return cached
        }
        lock.unlock()

        if let disk = await loadFromDisk(query, stamp: stamp) {
            lock.lock()
            memory[query] = MemoryEntry(suggestions: disk, savedAt: stamp)
            lock.unlock()
            return disk
        }

        let url = try makeSuggesterURL(query)
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        request.setValue("application/json, text/javascript, */*; q=0.01", forHTTPHeaderField: "Accept")
        request.setValue("ru-RU,ru;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        let (data, response) = try await transport(request)
        guard let http = response as? HTTPURLResponse else { throw RZDTimetableError.badResponse }
        try RZDCheck.status(http)
        try RZDCheck.captcha(data)

        let decoded: [RZDStationSuggestion]
        do {
            decoded = try JSONDecoder().decode([RZDStationSuggestion].self, from: data)
        } catch {
            throw RZDTimetableError.decoding
        }
        guard !decoded.isEmpty else { throw RZDTimetableError.noStationCode(name) }

        lock.lock()
        memory[query] = MemoryEntry(suggestions: decoded, savedAt: stamp)
        lock.unlock()

        await RZDStorage.save(
            StationCache(savedAt: stamp, suggestions: decoded),
            savedAt: stamp,
            to: cacheURL(for: query)
        )
        return decoded
    }

    /// Best suggestion for a station name: exact folded name first, then the
    /// shortest folded prefix match.
    public func resolve(_ name: String) async throws -> RZDStationSuggestion {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw RZDTimetableError.noStationCode(name) }
        let list = try await suggestions(for: trimmed)
        guard let best = RZDStationResolver.bestMatch(for: trimmed, in: list) else {
            throw RZDTimetableError.noStationCode(name)
        }
        return best
    }

    static func bestMatch(for name: String, in list: [RZDStationSuggestion]) -> RZDStationSuggestion? {
        let needle = folded(name)
        guard !needle.isEmpty else { return nil }
        if let exact = list.first(where: { folded($0.name) == needle }) {
            return exact
        }
        let prefixes = list.enumerated().filter { folded($0.element.name).hasPrefix(needle) }
        return prefixes.min { lhs, rhs in
            let left = lhs.element.name.count
            let right = rhs.element.name.count
            if left != right { return left < right }
            return lhs.offset < rhs.offset
        }?.element
    }

    static func folded(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    // MARK: Cache

    private struct StationCache: Codable {
        let savedAt: Date
        let suggestions: [RZDStationSuggestion]
    }

    private func makeSuggesterURL(_ query: String) throws -> URL {
        guard var components = URLComponents(string: "https://passport.rzd.ru/suggester") else {
            throw RZDTimetableError.badURL
        }
        components.queryItems = [
            URLQueryItem(name: "compactMode", value: "y"),
            URLQueryItem(name: "stationNamePart", value: query),
            URLQueryItem(name: "lang", value: "ru"),
            URLQueryItem(name: "lat", value: "0"),
            URLQueryItem(name: "lng", value: "0"),
        ]
        guard let url = components.url else { throw RZDTimetableError.badURL }
        return url
    }

    private func cacheURL(for name: String) -> URL {
        cacheDirectory.appendingPathComponent("stations-\(RZDDigest.hex(name)).json")
    }

    private func loadFromDisk(_ name: String, stamp: Date) async -> [RZDStationSuggestion]? {
        let url = cacheURL(for: name)
        let ttl = memoryTTL
        let cached: StationCache? = await RZDStorage.load(StationCache.self, from: url, maxAge: ttl, now: stamp)
        guard let cached, !cached.suggestions.isEmpty else { return nil }
        return cached.suggestions
    }

    private func transport(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let data, let response else {
                    continuation.resume(throwing: RZDTimetableError.badResponse)
                    return
                }
                continuation.resume(returning: (data, response))
            }
            task.resume()
        }
    }
}

// MARK: - Client

public final class RZDTimetableClient: @unchecked Sendable {

    private let session: URLSession
    private let cacheDirectory: URL
    private let clock: TripClock
    private let calendarTimeZone: TimeZone
    private let userAgent: String
    private let resolver: RZDStationResolver
    private let jar = RZDCookieJar()
    private let bodyLock = NSLock()
    private var searchBodies: [String: Data] = [:]
    private let timeout: TimeInterval = 25
    private let cacheTTL: TimeInterval = 60 * 60

    public init(
        session: URLSession = .shared,
        cacheDirectory: URL? = nil,
        clock: TripClock = SystemClock(),
        calendarTimeZone: TimeZone = .current,
        userAgent: String = RZDTimetableDefaults.userAgent
    ) {
        self.session = session
        self.cacheDirectory = (cacheDirectory ?? RZDTimetableDefaults.cacheDirectory)
            .appendingPathComponent("RZDTimetable", isDirectory: true)
        self.clock = clock
        self.calendarTimeZone = calendarTimeZone
        self.userAgent = userAgent
        self.resolver = RZDStationResolver(
            session: session,
            cacheDirectory: cacheDirectory,
            clock: clock,
            userAgent: userAgent
        )
    }

    // MARK: Search

    /// Timetable search for a day.
    ///
    /// `from` / `to` may be 4+ digit RZD station codes or station names; names
    /// are resolved through the suggester. Results are cached for one hour on
    /// disk and returned with `offline == true` on a cache hit.
    public func search(
        from: String,
        to: String,
        date: Date,
        dir: RZDTimetableDirection = .there
    ) async throws -> RZDTimetable {
        let origin = from.trimmingCharacters(in: .whitespacesAndNewlines)
        let destination = to.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !origin.isEmpty, !destination.isEmpty else { throw RZDTimetableError.badURL }

        let fromCode = try await stationCode(origin)
        let toCode = try await stationCode(destination)

        let day = RZDDate.dayString(date, in: calendarTimeZone)
        let cacheKey = "\(fromCode)|\(toCode)|\(day)|\(dir.rawValue)"
        let cacheURL = self.cacheURL(for: cacheKey)

        if let cached = await loadCache(at: cacheURL) {
            return cached
        }

        let body = SearchBody(dir: dir.rawValue, code0: fromCode, code1: toCode, dt0: day, md0: "0")
        let encoded: Data
        do {
            encoded = try JSONEncoder().encode(body)
        } catch {
            throw RZDTimetableError.badURL
        }

        var (data, response) = try await post(body: encoded, query: [])
        try validate(data: data, response: response)

        var payload = try decodeSearch(data)
        var trains = payload.trains
        var rid = payload.rid

        if trains.isEmpty, let firstRID = rid, !firstRID.isEmpty {
            var query = [URLQueryItem(name: "rid", value: firstRID)]
            let sessionID = payload.sessionID
                ?? jar.value(named: "SESSION_ID")
                ?? jar.value(named: "JSESSIONID")
            if let sessionID, !sessionID.isEmpty {
                query.append(URLQueryItem(name: "SESSION_ID", value: sessionID))
            }
            (data, response) = try await post(body: encoded, query: query)
            try validate(data: data, response: response)
            payload = try decodeSearch(data)
            trains = payload.trains
            rid = firstRID
        }

        guard !trains.isEmpty else {
            if payload.result?.uppercased() == "OK" { throw RZDTimetableError.empty }
            throw RZDTimetableError.badResponse
        }

        if let rid {
            rememberBody(encoded, for: rid)
        }

        let result = RZDTimetable(
            trains: trains,
            rid: rid,
            offline: false,
            fetchedAt: clock.now
        )
        await storeCache(result, at: cacheURL)
        return result
    }

    // MARK: Stops

    /// Detail call for a train returned by `search`.
    ///
    /// `rid` comes from `RZDTimetable.rid`; `trainNumber` is matched against
    /// both `number` and `number2`. Returns `[]` when the payload carries no
    /// stops (that is common and not an error).
    public func stops(rid: String, trainNumber: String) async throws -> [RZDStop] {
        let trimmedRID = rid.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedRID.isEmpty else { throw RZDTimetableError.badResponse }

        // The site repeats the original search body with `rid` appended; the
        // stored copy keeps the request valid. Fall back to `{}` when the
        // client did not perform the search itself (e.g. after a relaunch).
        let body = rememberedBody(for: trimmedRID) ?? Data("{}".utf8)
        var (data, response) = try await post(body: body, query: [
            URLQueryItem(name: "rid", value: trimmedRID),
        ])
        try validate(data: data, response: response)

        if let detail = try? decodeDetail(data), !detail.isEmpty {
            return detail.stops(for: trainNumber)
        }

        guard body != Data("{}".utf8) else { return [] }
        (data, response) = try await post(body: Data("{}".utf8), query: [
            URLQueryItem(name: "rid", value: trimmedRID),
        ])
        try validate(data: data, response: response)
        return (try? decodeDetail(data))?.stops(for: trainNumber) ?? []
    }

    // MARK: Body memory

    private func rememberBody(_ body: Data, for rid: String) {
        bodyLock.lock()
        searchBodies[rid] = body
        if searchBodies.count > 4 {
            searchBodies.removeValue(forKey: searchBodies.keys.first ?? rid)
        }
        bodyLock.unlock()
    }

    private func rememberedBody(for rid: String) -> Data? {
        bodyLock.lock()
        defer { bodyLock.unlock() }
        return searchBodies[rid]
    }

    // MARK: Trip mapping

    /// Maps a timetable row to the app's `Trip`.
    ///
    /// With `train.stops` empty the trip has exactly two stations; otherwise
    /// the stop list becomes the middle of the route. Stop time zones come
    /// from the offline `StationCatalog`, falling back to `timeZone`.
    public func trip(
        train: RZDTrain,
        from: String,
        to: String,
        date: Date,
        timeZone: TimeZone
    ) -> Trip {
        let fallbackDay = RZDDate.dayString(date, in: timeZone)
        let depDay = train.date0.isEmpty ? fallbackDay : train.date0
        let arrDay = train.date1.isEmpty ? depDay : train.date1

        var dayStart = RZDDate.startOfDay(depDay, in: timeZone) ?? date
        var lastMinutes: Int?

        func absolute(_ minutes: Int?) -> Date? {
            guard let minutes else { return nil }
            var start = dayStart
            if let last = lastMinutes, minutes < last {
                start = start.addingTimeInterval(86_400)
                dayStart = start
            }
            lastMinutes = minutes
            return start.addingTimeInterval(TimeInterval(minutes * 60))
        }

        let departure = absolute(RZDDate.minutes(train.time0))
        let fromStation = Station(
            name: from,
            timeZoneID: timeZone.identifier,
            departure: departure,
            coordinate: CoordinateResolver.coordinate(forStationName: from)
        )

        var arrival: Date?
        if train.stops.isEmpty {
            let arrDayStart = RZDDate.startOfDay(arrDay, in: timeZone) ?? dayStart
            arrival = absoluteOnDay(arrDayStart, RZDDate.minutes(train.time1), after: departure)
        } else {
            var stations: [Station] = [fromStation]
            stations.reserveCapacity(train.stops.count + 2)
            for stop in train.stops {
                let stopZoneID = StationCatalog.exact(stop.name)?.timeZoneID ?? timeZone.identifier
                let stopArrival = absolute(RZDDate.minutes(stop.arrival))
                let stopDeparture = absolute(RZDDate.minutes(stop.departure))
                stations.append(
                    Station(
                        name: stop.name,
                        timeZoneID: stopZoneID,
                        arrival: stopArrival,
                        departure: stopDeparture,
                        coordinate: CoordinateResolver.coordinate(forStationName: stop.name)
                    )
                )
            }
            arrival = absoluteOnDay(
                RZDDate.startOfDay(arrDay, in: timeZone) ?? dayStart,
                RZDDate.minutes(train.time1),
                after: stations.compactMap(\.departure).last ?? departure
            )
            stations.append(
                Station(
                    name: to,
                    timeZoneID: timeZone.identifier,
                    arrival: arrival,
                    coordinate: CoordinateResolver.coordinate(forStationName: to)
                )
            )
            return Trip(
                trainNumber: train.number2.isEmpty ? train.number : train.number2,
                startDate: departure ?? date,
                stations: stations
            )
        }

        let toStation = Station(
            name: to,
            timeZoneID: timeZone.identifier,
            arrival: arrival,
            coordinate: CoordinateResolver.coordinate(forStationName: to)
        )
        return Trip(
            trainNumber: train.number2.isEmpty ? train.number : train.number2,
            startDate: departure ?? date,
            stations: [fromStation, toStation]
        )
    }

    // MARK: Requests

    private struct SearchBody: Encodable {
        let dir: Int
        let code0: String
        let code1: String
        let dt0: String
        let md0: String
    }

    private func stationCode(_ nameOrCode: String) async throws -> String {
        let trimmed = nameOrCode.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count >= 4, trimmed.allSatisfy({ $0.isNumber }) {
            return trimmed
        }
        return try await resolver.resolve(trimmed).code
    }

    private func makeSearchURL(query: [URLQueryItem]) throws -> URL {
        guard var components = URLComponents(string: RZDTimetableDefaults.searchURL) else {
            throw RZDTimetableError.badURL
        }
        if !query.isEmpty {
            components.queryItems = (components.queryItems ?? []) + query
        }
        guard let url = components.url else { throw RZDTimetableError.badURL }
        return url
    }

    private func post(body: Data, query: [URLQueryItem]) async throws -> (Data, URLResponse) {
        let url = try makeSearchURL(query: query)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = timeout
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(
            "application/json, text/javascript, */*; q=0.01",
            forHTTPHeaderField: "Accept"
        )
        request.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        request.setValue("https://passport.rzd.ru/timetable/", forHTTPHeaderField: "Referer")
        request.setValue("https://passport.rzd.ru", forHTTPHeaderField: "Origin")
        request.setValue("ru-RU,ru;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let cookie = jar.header() {
            request.setValue(cookie, forHTTPHeaderField: "Cookie")
        }

        let (data, response) = try await transport(request)
        if let http = response as? HTTPURLResponse {
            jar.absorb(http, url: url, session: session)
        }
        return (data, response)
    }

    private func validate(data: Data, response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw RZDTimetableError.badResponse }
        try RZDCheck.captcha(data)
        try RZDCheck.status(http)
    }

    private func transport(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let data, let response else {
                    continuation.resume(throwing: RZDTimetableError.badResponse)
                    return
                }
                continuation.resume(returning: (data, response))
            }
            task.resume()
        }
    }

    // MARK: Payload

    private struct SearchPayload {
        let result: String?
        let rid: String?
        let sessionID: String?
        let trains: [RZDTrain]
    }

    private struct SearchPayloadDTO: Decodable {
        let result: String?
        let rid: String?
        let sessionId: String?
        let sessionID: String?
        let tp: [Page]?

        struct Page: Decodable {
            let list: [RZDTrain]?
        }

        var flatTrains: [RZDTrain] {
            (tp ?? []).flatMap { $0.list ?? [] }
        }

        var flatSessionID: String? { sessionId ?? sessionID }
    }

    private func decodeSearch(_ data: Data) throws -> SearchPayload {
        let dto: SearchPayloadDTO
        do {
            dto = try JSONDecoder().decode(SearchPayloadDTO.self, from: data)
        } catch {
            throw RZDTimetableError.decoding
        }
        let trains = dto.flatTrains.filter { !$0.number.isEmpty || !$0.number2.isEmpty }
        return SearchPayload(
            result: dto.result,
            rid: dto.rid,
            sessionID: dto.flatSessionID,
            trains: trains
        )
    }

    private struct DetailPayload: Decodable {
        let tp: [DetailPage]?

        struct DetailPage: Decodable {
            let list: [DetailRow]?
        }

        struct DetailRow: Decodable {
            let number: String?
            let number2: String?
            let stops: [RZDStop]?
        }

        func stops(for trainNumber: String) -> [RZDStop] {
            let wanted = trainNumber.trimmingCharacters(in: .whitespacesAndNewlines)
            let wantedDigits = RZDTrain.digits(wanted)
            for page in tp ?? [] {
                for row in page.list ?? [] {
                    let number = row.number ?? ""
                    let number2 = row.number2 ?? RZDTrain.digits(number)
                    let matches = number == wanted
                        || number2 == wanted
                        || (!wantedDigits.isEmpty && number2 == wantedDigits)
                    if matches, let stops = row.stops, !stops.isEmpty {
                        return stops
                    }
                }
            }
            return []
        }

        var isEmpty: Bool {
            (tp ?? []).allSatisfy { ($0.list ?? []).isEmpty }
        }
    }

    private func decodeDetail(_ data: Data) throws -> DetailPayload {
        do {
            return try JSONDecoder().decode(DetailPayload.self, from: data)
        } catch {
            throw RZDTimetableError.decoding
        }
    }

    // MARK: Cache

    private struct CacheEntry: Codable {
        let savedAt: Date
        let rid: String?
        let trains: [RZDTrain]
    }

    private func cacheURL(for key: String) -> URL {
        cacheDirectory.appendingPathComponent("search-\(RZDDigest.hex(key)).json")
    }

    private func loadCache(at url: URL) async -> RZDTimetable? {
        let ttl = cacheTTL
        let stamp = clock.now
        guard let entry = await RZDStorage.load(CacheEntry.self, from: url, maxAge: ttl, now: stamp),
              !entry.trains.isEmpty
        else {
            return nil
        }
        return RZDTimetable(
            trains: entry.trains,
            rid: entry.rid,
            offline: true,
            fetchedAt: entry.savedAt
        )
    }

    private func storeCache(_ result: RZDTimetable, at url: URL) async {
        let entry = CacheEntry(savedAt: result.fetchedAt, rid: result.rid, trains: result.trains)
        await RZDStorage.save(entry, savedAt: result.fetchedAt, to: url)
    }
}

// MARK: - Shared helpers

public enum RZDTimetableDefaults {
    public static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"

    public static let searchURL = "https://passport.rzd.ru/timetable/public/ru?STRUCTURE_ID=735&layer_id=5371"

    public static var cacheDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
    }
}

private enum RZDCheck {

    static func status(_ response: HTTPURLResponse) throws {
        switch response.statusCode {
        case 200...299:
            return
        case 403, 429:
            throw RZDTimetableError.blocked(response.statusCode)
        default:
            throw RZDTimetableError.badResponse
        }
    }

    /// A captcha page is plain HTML; search for the markers the site uses.
    static func captcha(_ data: Data) throws {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1251) else {
            return
        }
        let lower = text.lowercased()
        if lower.contains("captcha") || text.contains("Введите символы") {
            throw RZDTimetableError.captcha
        }
    }
}

private enum RZDDate {

    static func dayString(_ date: Date, in timeZone: TimeZone) -> String {
        formatter("dd.MM.yyyy", timeZone: timeZone).string(from: date)
    }

    static func startOfDay(_ text: String, in timeZone: TimeZone) -> Date? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let date = formatter("dd.MM.yyyy", timeZone: timeZone).date(from: trimmed) {
            return date
        }
        if let date = formatter("yyyy-MM-dd", timeZone: timeZone).date(from: trimmed) {
            return date
        }
        return nil
    }

    /// "11:40", "11:40:00", "8:05" → minutes since midnight.
    static func minutes(_ text: String?) -> Int? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let parts = trimmed.split(separator: ":")
        guard parts.count >= 2,
              let hours = Int(parts[0]),
              let minutes = Int(parts[1]),
              (0..<24).contains(hours),
              (0..<60).contains(minutes)
        else {
            return nil
        }
        return hours * 60 + minutes
    }

    private static func formatter(_ format: String, timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }
}

/// Builds an absolute date, adding a day when the arrival clock is earlier
/// than the departure (cross-midnight trip).
private func absoluteOnDay(_ dayStart: Date, _ minutes: Int?, after departure: Date?) -> Date? {
    guard let minutes else { return nil }
    var date = dayStart.addingTimeInterval(TimeInterval(minutes * 60))
    if let departure, date < departure {
        date = date.addingTimeInterval(86_400)
    }
    return date
}

// MARK: - Cookie jar

private final class RZDCookieJar: @unchecked Sendable {

    private let lock = NSLock()
    private var values: [String: String] = [:]

    func absorb(_ response: HTTPURLResponse, url: URL, session: URLSession) {
        var headerFields: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            guard let key = key as? String,
                  key.caseInsensitiveCompare("Set-Cookie") == .orderedSame,
                  let value = value as? String
            else { continue }
            headerFields["Set-Cookie"] = value
        }

        var cookies: [HTTPCookie] = []
        if !headerFields.isEmpty {
            cookies = HTTPCookie.cookies(withResponseHeaderFields: headerFields, for: url)
        }
        if cookies.isEmpty,
           let stored = session.configuration.httpCookieStorage?.cookies(for: url) {
            cookies = stored
        }
        guard !cookies.isEmpty else { return }

        lock.lock()
        for cookie in cookies {
            values[cookie.name] = cookie.value
        }
        lock.unlock()
    }

    func value(named name: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        if let exact = values[name] { return exact }
        return values.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    func header() -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard !values.isEmpty else { return nil }
        return values
            .sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value)" }
            .joined(separator: "; ")
    }
}

// MARK: - Disk storage

private enum RZDStorage {

    static func load<T: Codable>(
        _ type: T.Type,
        from url: URL,
        maxAge: TimeInterval,
        now: Date
    ) async -> T? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                guard let data = try? Data(contentsOf: url),
                      let entry = try? JSONDecoder().decode(Entry<T>.self, from: data),
                      entry.savedAt <= now,
                      now.timeIntervalSince(entry.savedAt) < maxAge
                else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: entry.value)
            }
        }
    }

    static func save<T: Codable>(_ value: T, savedAt: Date, to url: URL) async {
        let entry = Entry<T>(savedAt: savedAt, value: value)
        let directory = url.deletingLastPathComponent()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .utility).async {
                try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                if let data = try? JSONEncoder().encode(entry) {
                    try? data.write(to: url, options: [.atomic])
                }
                continuation.resume()
            }
        }
    }

    private struct Entry<T: Codable>: Codable {
        let savedAt: Date
        let value: T
    }
}

// MARK: - SHA-256

/// Minimal SHA-256, used only to name cache files deterministically.
private enum RZDDigest {

    private static let constants: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
    ]

    static func hex(_ text: String) -> String {
        let message = Array(text.utf8)
        var hashes: [UInt32] = [
            0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
            0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19,
        ]

        var padded = message
        padded.append(0x80)
        while padded.count % 64 != 56 { padded.append(0) }
        let bitLength = UInt64(message.count) * 8
        for shift in stride(from: 56, through: 0, by: -8) {
            padded.append(UInt8(truncatingIfNeeded: bitLength >> shift))
        }

        var words = [UInt32](repeating: 0, count: 64)
        for chunk in stride(from: 0, to: padded.count, by: 64) {
            for index in 0..<16 {
                let offset = chunk + index * 4
                words[index] = (UInt32(padded[offset]) << 24)
                    | (UInt32(padded[offset + 1]) << 16)
                    | (UInt32(padded[offset + 2]) << 8)
                    | UInt32(padded[offset + 3])
            }
            for index in 16..<64 {
                let s0 = rotateRight(words[index - 15], 7)
                    ^ rotateRight(words[index - 15], 18)
                    ^ (words[index - 15] >> 3)
                let s1 = rotateRight(words[index - 2], 17)
                    ^ rotateRight(words[index - 2], 19)
                    ^ (words[index - 2] >> 10)
                words[index] = words[index - 16] &+ s0 &+ words[index - 7] &+ s1
            }

            var a = hashes[0]
            var b = hashes[1]
            var c = hashes[2]
            var d = hashes[3]
            var e = hashes[4]
            var f = hashes[5]
            var g = hashes[6]
            var h = hashes[7]

            for index in 0..<64 {
                let s1 = rotateRight(e, 6) ^ rotateRight(e, 11) ^ rotateRight(e, 25)
                let choose = (e & f) ^ (~e & g)
                let temp1 = h &+ s1 &+ choose &+ constants[index] &+ words[index]
                let s0 = rotateRight(a, 2) ^ rotateRight(a, 13) ^ rotateRight(a, 22)
                let majority = (a & b) ^ (a & c) ^ (b & c)
                let temp2 = s0 &+ majority

                h = g
                g = f
                f = e
                e = d &+ temp1
                d = c
                c = b
                b = a
                a = temp1 &+ temp2
            }

            hashes[0] = hashes[0] &+ a
            hashes[1] = hashes[1] &+ b
            hashes[2] = hashes[2] &+ c
            hashes[3] = hashes[3] &+ d
            hashes[4] = hashes[4] &+ e
            hashes[5] = hashes[5] &+ f
            hashes[6] = hashes[6] &+ g
            hashes[7] = hashes[7] &+ h
        }

        return hashes.map { String(format: "%08x", $0) }.joined()
    }

    private static func rotateRight(_ value: UInt32, _ amount: Int) -> UInt32 {
        (value >> UInt32(amount)) | (value << UInt32(32 - amount))
    }
}
