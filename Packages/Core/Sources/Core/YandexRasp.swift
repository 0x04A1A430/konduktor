import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Config

/// Settings for the Yandex Rasp API v3 client.
///
/// A free API key is requested at https://yandex.ru/dev/rasp/.
public struct YandexRaspConfig: Sendable {
    public var apiKey: String
    public var baseURL: URL
    public var language: String

    public init(
        apiKey: String,
        baseURL: URL = URL(string: "https://api.rasp.yandex.net/v3.0/")!,
        language: String = "ru_RU"
    ) {
        self.apiKey = apiKey
        self.baseURL = baseURL
        self.language = language
    }
}

// MARK: - Errors

public enum YandexRaspError: Error, Equatable {
    case missingKey
    case badURL
    case unauthorized
    case rateLimited
    case badResponse(Int)
    case decoding
    case empty
}

// MARK: - Thread

/// A thread (train) as returned by the API.
///
/// `number` keeps the display form including the letter suffix (`"016А"`),
/// `trainNumber` is the digits-only form (`"016"`) kept for matching.
public struct YandexRaspThread: Codable, Hashable, Sendable {
    public let number: String
    public let title: String
    public let trainNumber: String

    public init(number: String, title: String, trainNumber: String) {
        self.number = number
        self.title = title
        self.trainNumber = trainNumber
    }

    private enum CodingKeys: String, CodingKey {
        case number
        case title
        case trainNumber
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let raw = try container.decodeIfPresent(String.self, forKey: .number) ?? ""
        number = raw
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        if let stored = try container.decodeIfPresent(String.self, forKey: .trainNumber), !stored.isEmpty {
            trainNumber = stored
        } else {
            trainNumber = YandexRaspThread.normalized(raw)
        }
    }

    /// Digits-only prefix of a display number: `"016А"` → `"016"`.
    static func normalized(_ raw: String) -> String {
        let digits = raw.drop(while: { !$0.isNumber }).prefix(while: { $0.isNumber })
        return String(digits)
    }
}

// MARK: - Station

public struct YandexRaspStation: Codable, Hashable, Sendable {
    public let name: String
    public let timeZoneID: String?

    public init(name: String, timeZoneID: String? = nil) {
        self.name = name
        self.timeZoneID = timeZoneID
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case title
        case timeZoneID
        case timeZone = "time_zone"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let flatName = try container.decodeIfPresent(String.self, forKey: .name)
        let apiName = try container.decodeIfPresent(String.self, forKey: .title)
        name = flatName ?? apiName ?? ""
        let flatZone = try container.decodeIfPresent(String.self, forKey: .timeZoneID)
        let apiZone = try container.decodeIfPresent(String.self, forKey: .timeZone)
        timeZoneID = flatZone ?? apiZone
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(timeZoneID, forKey: .timeZoneID)
    }
}

// MARK: - Stop

public struct YandexRaspStop: Codable, Hashable, Sendable {
    public let name: String
    public let arrival: Date?
    public let departure: Date?
    public let timeZoneID: String?

    public init(name: String, arrival: Date? = nil, departure: Date? = nil, timeZoneID: String? = nil) {
        self.name = name
        self.arrival = arrival
        self.departure = departure
        self.timeZoneID = timeZoneID
    }

    private enum CodingKeys: String, CodingKey {
        case name
        case title
        case station
        case arrival
        case departure
        case timeZoneID
        case timeZone = "time_zone"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let station = try? container.decode(YandexRaspStation.self, forKey: .station) {
            name = station.name
            timeZoneID = station.timeZoneID
        } else {
            let flatName = try container.decodeIfPresent(String.self, forKey: .name)
            let apiName = try container.decodeIfPresent(String.self, forKey: .title)
            name = flatName ?? apiName ?? ""
            let flatZone = try container.decodeIfPresent(String.self, forKey: .timeZoneID)
            let apiZone = try container.decodeIfPresent(String.self, forKey: .timeZone)
            timeZoneID = flatZone ?? apiZone
        }
        arrival = YandexRaspStop.dateIfPresent(container, .arrival)
        departure = YandexRaspStop.dateIfPresent(container, .departure)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(arrival, forKey: .arrival)
        try container.encodeIfPresent(departure, forKey: .departure)
        try container.encodeIfPresent(timeZoneID, forKey: .timeZoneID)
    }

    /// API stops carry ISO strings; cached stops carry `Date` values.
    private static func dateIfPresent(
        _ container: KeyedDecodingContainer<CodingKeys>,
        _ key: CodingKeys
    ) -> Date? {
        guard container.contains(key) else { return nil }
        if let text = try? container.decode(String.self, forKey: key) {
            return YandexRaspDate.parse(text)
        }
        if let date = try? container.decode(Date.self, forKey: key) {
            return date
        }
        return nil
    }
}

// MARK: - Segment

public struct YandexRaspSegment: Codable, Hashable, Sendable {
    public let trainNumber: String
    public let routeTitle: String
    public let from: YandexRaspStation
    public let to: YandexRaspStation
    public let departure: Date
    public let arrival: Date
    public let stops: [YandexRaspStop]

    public init(
        trainNumber: String,
        routeTitle: String,
        from: YandexRaspStation,
        to: YandexRaspStation,
        departure: Date,
        arrival: Date,
        stops: [YandexRaspStop] = []
    ) {
        self.trainNumber = trainNumber
        self.routeTitle = routeTitle
        self.from = from
        self.to = to
        self.departure = departure
        self.arrival = arrival
        self.stops = stops
    }

    private enum CodingKeys: String, CodingKey {
        case thread
        case from
        case to
        case departure
        case arrival
        case stops
        case trainNumber
        case routeTitle
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        let thread = try container.decodeIfPresent(YandexRaspThread.self, forKey: .thread)
        let storedNumber = try container.decodeIfPresent(String.self, forKey: .trainNumber)
        let storedTitle = try container.decodeIfPresent(String.self, forKey: .routeTitle)
        trainNumber = thread?.number ?? storedNumber ?? ""
        routeTitle = thread?.title ?? storedTitle ?? ""

        from = try container.decode(YandexRaspStation.self, forKey: .from)
        to = try container.decode(YandexRaspStation.self, forKey: .to)

        guard let departure = Self.date(forKey: .departure, in: container) else {
            throw DecodingError.dataCorruptedError(
                forKey: .departure,
                in: container,
                debugDescription: "Expected an ISO 8601 departure date"
            )
        }
        self.departure = departure

        guard let arrival = Self.date(forKey: .arrival, in: container) else {
            throw DecodingError.dataCorruptedError(
                forKey: .arrival,
                in: container,
                debugDescription: "Expected an ISO 8601 arrival date"
            )
        }
        self.arrival = arrival

        if container.contains(.stops) {
            stops = (try? container.decode([YandexRaspStop].self, forKey: .stops)) ?? []
        } else {
            stops = []
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(trainNumber, forKey: .trainNumber)
        try container.encode(routeTitle, forKey: .routeTitle)
        try container.encode(from, forKey: .from)
        try container.encode(to, forKey: .to)
        try container.encode(departure, forKey: .departure)
        try container.encode(arrival, forKey: .arrival)
        try container.encode(stops, forKey: .stops)
    }

    /// API payloads carry ISO strings; cached payloads carry `Date` values.
    private static func date(
        forKey key: CodingKeys,
        in container: KeyedDecodingContainer<CodingKeys>
    ) -> Date? {
        guard container.contains(key) else { return nil }
        if let text = try? container.decode(String.self, forKey: key) {
            return YandexRaspDate.parse(text)
        }
        return try? container.decode(Date.self, forKey: key)
    }
}

// MARK: - Client

/// Yandex Rasp API v3 client.
///
/// Thread-safe and Foundation-only (`URLSession` comes from FoundationNetworking
/// on Linux). `search` never blocks the main thread: HTTP runs on the session,
/// disk cache work runs on a utility queue.
public final class YandexRaspClient: @unchecked Sendable {

    private let config: YandexRaspConfig
    private let session: URLSession
    private let cacheDirectory: URL
    private let now: @Sendable () -> Date
    private let lock = NSLock()

    private let timeout: TimeInterval = 20
    private let cacheTTL: TimeInterval = 24 * 60 * 60

    public init(
        config: YandexRaspConfig,
        session: URLSession = .shared,
        cacheDirectory: URL? = nil,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.config = config
        self.session = session
        self.cacheDirectory = cacheDirectory ?? Self.defaultCacheDirectory()
        self.now = now
    }

    // MARK: Search

    public func search(from: String, to: String, date: Date, limit: Int = 10) async throws -> [YandexRaspSegment] {
        let apiKey = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !apiKey.isEmpty else { throw YandexRaspError.missingKey }

        let origin = from.trimmingCharacters(in: .whitespacesAndNewlines)
        let destination = to.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !origin.isEmpty, !destination.isEmpty else { throw YandexRaspError.badURL }

        let cappedLimit = max(1, limit)
        let day = YandexRaspDate.dayString(date)
        let cacheKey = "\(origin)|\(destination)|\(day)|\(cappedLimit)"

        if let cached = await loadCache(key: cacheKey) { return cached }

        guard let request = makeRequest(
            apiKey: apiKey,
            from: origin,
            to: destination,
            day: day,
            limit: cappedLimit
        ) else {
            throw YandexRaspError.badURL
        }

        // Transport failures (offline, DNS, TLS) propagate as `URLError` so the
        // Settings check can show its own "network" state.
        let (data, response) = try await fetch(request)

        guard let http = response as? HTTPURLResponse else {
            throw YandexRaspError.badResponse(0)
        }
        switch http.statusCode {
        case 200:
            break
        case 401:
            throw YandexRaspError.unauthorized
        case 429:
            throw YandexRaspError.rateLimited
        default:
            throw YandexRaspError.badResponse(http.statusCode)
        }

        let payload: Payload
        do {
            payload = try JSONDecoder().decode(Payload.self, from: data)
        } catch {
            throw YandexRaspError.decoding
        }

        let segments = payload.segments ?? []
        guard !segments.isEmpty else { throw YandexRaspError.empty }

        await storeCache(segments, key: cacheKey)
        return segments
    }

    // MARK: Request

    private func makeRequest(apiKey: String, from: String, to: String, day: String, limit: Int) -> URLRequest? {
        let endpoint = config.baseURL.appendingPathComponent("search")
        guard var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "apikey", value: apiKey),
            URLQueryItem(name: "from", value: from),
            URLQueryItem(name: "to", value: to),
            URLQueryItem(name: "date", value: day),
            URLQueryItem(name: "transport_types", value: "train"),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "lang", value: config.language),
        ]
        guard let url = components.url else { return nil }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private struct Payload: Decodable {
        let segments: [YandexRaspSegment]?
    }

    /// `URLSession.data(for:)` is not available on Linux FoundationNetworking,
    /// so the task API is bridged to async with a continuation.
    private func fetch(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let data, let response else {
                    continuation.resume(throwing: YandexRaspError.badResponse(0))
                    return
                }
                continuation.resume(returning: (data, response))
            }
            task.resume()
        }
    }

    // MARK: Trip mapping

    /// Maps an API segment to the app's `Trip`.
    ///
    /// First station departs at `segment.departure`, last arrives at
    /// `segment.arrival`, stops sit in between. Missing time zones fall back to
    /// the offline `StationCatalog`, then to the segment's own zone, then to
    /// `Europe/Moscow`. Coordinates come from `CoordinateResolver` when known.
    public func trip(segment: YandexRaspSegment, delay: Delay?) -> Trip {
        let fromZone = segment.from.timeZoneID ?? StationCatalog.exact(segment.from.name)?.timeZoneID
        let toZone = segment.to.timeZoneID ?? StationCatalog.exact(segment.to.name)?.timeZoneID
        let fallbackZone = "Europe/Moscow"

        func shifted(_ date: Date) -> Date {
            delay?.applied(to: date) ?? date
        }

        var stations: [Station] = []
        stations.reserveCapacity(segment.stops.count + 2)

        stations.append(
            Station(
                name: segment.from.name,
                timeZoneID: fromZone ?? toZone ?? fallbackZone,
                arrival: nil,
                departure: shifted(segment.departure),
                platform: .unknown,
                note: nil,
                isTechnical: false,
                coordinate: CoordinateResolver.coordinate(forStationName: segment.from.name)
            )
        )

        for stop in segment.stops {
            let zone = stop.timeZoneID
                ?? StationCatalog.exact(stop.name)?.timeZoneID
                ?? fromZone
                ?? toZone
                ?? fallbackZone
            stations.append(
                Station(
                    name: stop.name,
                    timeZoneID: zone,
                    arrival: stop.arrival.map(shifted),
                    departure: stop.departure.map(shifted),
                    platform: .unknown,
                    note: nil,
                    isTechnical: false,
                    coordinate: CoordinateResolver.coordinate(forStationName: stop.name)
                )
            )
        }

        stations.append(
            Station(
                name: segment.to.name,
                timeZoneID: toZone ?? fromZone ?? fallbackZone,
                arrival: shifted(segment.arrival),
                departure: nil,
                platform: .unknown,
                note: nil,
                isTechnical: false,
                coordinate: CoordinateResolver.coordinate(forStationName: segment.to.name)
            )
        )

        return Trip(
            trainNumber: segment.trainNumber,
            startDate: shifted(segment.departure),
            stations: stations
        )
    }

    // MARK: Cache

    private struct CacheEntry: Codable {
        let savedAt: Date
        let segments: [YandexRaspSegment]
    }

    private static func defaultCacheDirectory() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        return base.appendingPathComponent("YandexRasp", isDirectory: true)
    }

    private func cacheURL(for key: String) -> URL {
        cacheDirectory.appendingPathComponent(YandexRaspSHA256.hex(key) + ".json")
    }

    private func loadCache(key: String) async -> [YandexRaspSegment]? {
        let url = cacheURL(for: key)
        let stamp = now()
        let ttl = cacheTTL
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                guard let data = try? Data(contentsOf: url),
                      let entry = try? JSONDecoder().decode(CacheEntry.self, from: data)
                else {
                    continuation.resume(returning: nil)
                    return
                }
                let age = stamp.timeIntervalSince(entry.savedAt)
                guard age >= 0, age < ttl, !entry.segments.isEmpty else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: entry.segments)
            }
        }
    }

    private func storeCache(_ segments: [YandexRaspSegment], key: String) async {
        let url = cacheURL(for: key)
        let entry = CacheEntry(savedAt: now(), segments: segments)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .utility).async {
                let directory = url.deletingLastPathComponent()
                try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                if let data = try? JSONEncoder().encode(entry) {
                    try? data.write(to: url, options: [.atomic])
                }
                continuation.resume()
            }
        }
    }
}

// MARK: - Date handling

enum YandexRaspDate {

    /// `yyyy-MM-dd` in the device's calendar; POSIX digits so the API always
    /// gets ASCII and the local day.
    static func dayString(_ date: Date) -> String {
        dayFormatter.string(from: date)
    }

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone.current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    /// ISO 8601 with either `+03:00` or a bare `+03` offset.
    static func parse(_ raw: String) -> Date? {
        let text = normalizedOffset(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !text.isEmpty else { return nil }

        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let date = iso.date(from: text) { return date }

        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: text) { return date }

        let fallback = DateFormatter()
        fallback.locale = Locale(identifier: "en_US_POSIX")
        fallback.calendar = Calendar(identifier: .gregorian)
        fallback.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
        if let date = fallback.date(from: text) { return date }

        fallback.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSSZ"
        return fallback.date(from: text)
    }

    static func optional(_ text: String?) -> Date? {
        guard let text else { return nil }
        return parse(text)
    }

    /// `"…T11:40:00+03"` → `"…T11:40:00+03:00"`.
    static func normalizedOffset(_ text: String) -> String {
        guard text.count >= 4 else { return text }
        let characters = Array(text)
        let tail = characters.suffix(3)
        guard let sign = tail.first, sign == "+" || sign == "-",
              tail.dropFirst().allSatisfy({ $0.isNumber })
        else {
            return text
        }
        let beforeTail = characters[characters.count - 4]
        guard beforeTail.isNumber else { return text }
        return text + ":00"
    }
}

// MARK: - SHA-256

/// Minimal SHA-256, used only to name cache files deterministically.
private enum YandexRaspSHA256 {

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
