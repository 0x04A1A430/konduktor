import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - Tutu.ru timetable
//
// RZD's own endpoints are unreachable from some hosts (and captcha-walled),
// so this file talks to the public tutu.ru HTML pages instead:
//
// 1. Station board
//    GET https://www.tutu.ru/poezda/<Slug>/
//    A 180–300 KB HTML page with one `<tr data-ti="timetable-row">` per
//    train: the time, the train number (an anchor to
//    `view_d.php?np=<hash>`), the short route and the status.
//
// 2. Route page
//    GET https://www.tutu.ru/poezda/view_d.php?np=<hash>
//    A full stop table: one `<tr data-ti="train-route-station-row">` per
//    station with name, arrival, dwell, departure and distance cells.
//
// There is no JSON API, so everything is parsed with `NSRegularExpression`
// and plain string scanning. Markup changes are absorbed by trying a
// row-scoped pattern first and an anchor-with-context pattern second.
//
// Fragility notes:
// - tutu.ru is case-sensitive in the station slug (`Moskva` works, `moskva`
//   is a 404), so the slug is capitalised even though a lower-case fallback
//   is attempted when the first candidate 404s.
// - 403/429 (datacenter ranges) map to `.blocked`; no retry loops.
// - Times are wall-clock and per station; the day is resolved when a train is
//   mapped to a `Trip`, rolling forward at midnight.
// - Foundation only, no third-party libraries; compiles on iOS 16 and Linux.

// MARK: - Errors

public enum TutuError: Error, Equatable, Sendable {
    case badURL
    case stationNotFound(String)
    case blocked(Int)
    case badResponse
    case decoding
    case empty
    case offline
}

// MARK: - Models

/// One train row of a station board.
public struct TutuTrain: Codable, Hashable, Sendable {
    public let number: String
    public let route: String
    public let departure: String?
    public let arrival: String?
    public let routeHash: String

    public init(
        number: String,
        route: String,
        departure: String? = nil,
        arrival: String? = nil,
        routeHash: String
    ) {
        self.number = number
        self.route = route
        self.departure = departure
        self.arrival = arrival
        self.routeHash = routeHash
    }
}

/// One station row of a route page.
public struct TutuStop: Codable, Hashable, Sendable {
    public let name: String
    public let arrival: String?
    public let departure: String?
    public let kilometres: Int?

    public init(
        name: String,
        arrival: String? = nil,
        departure: String? = nil,
        kilometres: Int? = nil
    ) {
        self.name = name
        self.arrival = arrival
        self.departure = departure
        self.kilometres = kilometres
    }
}

/// Result of `search(from:to:)`. `offline == true` means the reply came from
/// the 30-minute disk cache and no board request was made by this call.
public struct TutuSchedule: Hashable, Sendable {
    public let trains: [TutuTrain]
    public let offline: Bool

    public init(trains: [TutuTrain], offline: Bool = false) {
        self.trains = trains
        self.offline = offline
    }
}

// MARK: - Client

public final class TutuTimetableClient: @unchecked Sendable {

    private let session: URLSession
    private let cacheDirectory: URL
    private let clock: () -> Date
    private let userAgent: String
    private let timeout: TimeInterval = 25

    private let lock = NSLock()
    private var slugCache: [String: String] = [:]

    private let boardTTL: TimeInterval = 30 * 60
    private let routeTTL: TimeInterval = 24 * 60 * 60
    private let scheduleTTL: TimeInterval = 30 * 60

    public init(
        session: URLSession = .shared,
        cacheDirectory: URL? = nil,
        clock: @escaping () -> Date = { Date() },
        userAgent: String = TutuDefaults.userAgent
    ) {
        self.session = session
        self.cacheDirectory = (cacheDirectory ?? TutuDefaults.cacheDirectory)
            .appendingPathComponent("TutuTimetable", isDirectory: true)
        self.clock = clock
        self.userAgent = userAgent
    }

    // MARK: Slug

    /// Display slug for a station name.
    ///
    /// Returns the verified slug once `board(for:)` has confirmed it; before
    /// that it is the transliteration of `name` (`Саратов-1` → `Saratov-1`).
    public func stationSlug(for name: String) -> String {
        let key = TutuText.fold(name)
        if key.isEmpty { return "" }
        lock.lock()
        let cached = slugCache[key]
        lock.unlock()
        return cached ?? TutuTranslit.slug(name)
    }

    // MARK: Board

    /// Station board: every train through the station, in page order.
    public func board(for station: String) async throws -> [TutuTrain] {
        let name = station.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw TutuError.badURL }

        let key = "board:\(TutuText.fold(name))"
        if let cached: [TutuTrain] = loadCache(key, maxAge: boardTTL) {
            return cached
        }

        let slug = try await resolveSlug(name)
        let data = try await fetch(try boardURL(slug))
        let html = TutuText.decode(data)
        guard TutuText.looksLikeHTML(html) else { throw TutuError.decoding }

        let trains = TutuHTML.boardTrains(in: html)
        guard !trains.isEmpty else { throw TutuError.empty }

        saveCache(trains, key: key)
        return trains
    }

    // MARK: Stops

    /// Full stop table of a route page (`view_d.php?np=<hash>`).
    public func stops(hash: String) async throws -> [TutuStop] {
        let value = hash.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty,
              value.range(of: "^[A-Za-z0-9_-]+$", options: .regularExpression) != nil
        else {
            throw TutuError.badURL
        }

        let key = "route:\(value)"
        if let cached: [TutuStop] = loadCache(key, maxAge: routeTTL) {
            return cached
        }

        let data = try await fetch(try routeURL(value))
        let html = TutuText.decode(data)
        guard TutuText.looksLikeHTML(html) else { throw TutuError.decoding }

        let list = TutuHTML.stops(in: html)
        guard !list.isEmpty else { throw TutuError.empty }

        saveCache(list, key: key)
        return list
    }

    // MARK: Search

    /// Trains from `from` to `to`, taken from the board of the origin
    /// station and filtered by the direction of the route text.
    ///
    /// Results (including the empty-filter case) are cached for 30 minutes;
    /// a cache hit is returned with `offline == true`.
    public func search(from: String, to: String, limit: Int = 8) async throws -> TutuSchedule {
        let origin = from.trimmingCharacters(in: .whitespacesAndNewlines)
        let destination = to.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !origin.isEmpty, !destination.isEmpty else { throw TutuError.badURL }

        let cap = max(0, limit)
        let key = "search:\(TutuText.fold(origin))|\(TutuText.fold(destination))|\(cap)"
        if let cached: [TutuTrain] = loadCache(key, maxAge: scheduleTTL) {
            return TutuSchedule(trains: cached, offline: true)
        }

        let boardKey: [TutuTrain]? = loadCache("board:\(TutuText.fold(origin))", maxAge: boardTTL)
        let all = try await board(for: origin)
        let selected = TutuRouteFilter.select(all, from: origin, to: destination, limit: cap)
        guard !selected.isEmpty else { throw TutuError.empty }

        saveCache(selected, key: key)
        return TutuSchedule(trains: selected, offline: boardKey != nil)
    }

    // MARK: Trip

    /// Builds a `Trip` from the route page, asynchronously.
    ///
    /// Stop time zones come from `StationCatalog` when the name matches,
    /// otherwise from `timeZone`. The first and the last station of the slice
    /// carry no arrival/departure respectively. Rolls into the next day when
    /// a clock time decreases.
    public func trip(
        train: TutuTrain,
        from: String,
        to: String,
        day: Date,
        timeZone: TimeZone
    ) async throws -> Trip? {
        let list = (try? await stops(hash: train.routeHash)) ?? []
        return TutuTrip.build(
            train: train,
            stops: list,
            from: from,
            to: to,
            day: day,
            timeZone: timeZone
        )
    }

    /// Two-station fallback that never performs I/O: uses only the times the
    /// board itself carried.
    public func trip(
        train: TutuTrain,
        from: String,
        to: String,
        day: Date,
        timeZone: TimeZone
    ) -> Trip? {
        TutuTrip.build(
            train: train,
            stops: [],
            from: from,
            to: to,
            day: day,
            timeZone: timeZone
        )
    }

    // MARK: Slug resolution

    private func resolveSlug(_ name: String) async throws -> String {
        let key = TutuText.fold(name)
        lock.lock()
        let cached = slugCache[key]
        lock.unlock()
        if let cached { return cached }

        for slug in TutuTranslit.candidates(name) {
            let data: Data
            let response: URLResponse
            do {
                (data, response) = try await transport(makeRequest(url: try boardURL(slug)))
            } catch {
                throw TutuError.offline
            }

            guard let http = response as? HTTPURLResponse else { throw TutuError.badResponse }
            if http.statusCode == 404 { continue }
            try TutuHTTP.validate(http)

            let html = TutuText.decode(data)
            if TutuText.contains(name, in: html) {
                lock.lock()
                slugCache[key] = slug
                lock.unlock()
                return slug
            }
        }

        throw TutuError.stationNotFound(name)
    }

    // MARK: Networking

    private func makeRequest(url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeout
        request.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
                         forHTTPHeaderField: "Accept")
        request.setValue("ru-RU,ru;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    private func fetch(_ url: URL) async throws -> Data {
        do {
            let (data, response) = try await transport(makeRequest(url: url))
            guard let http = response as? HTTPURLResponse else { throw TutuError.badResponse }
            try TutuHTTP.validate(http)
            return data
        } catch let error as TutuError {
            throw error
        } catch {
            throw TutuError.offline
        }
    }

    private func transport(_ request: URLRequest) async throws -> (Data, URLResponse) {
        try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if error != nil {
                    continuation.resume(throwing: TutuError.offline)
                    return
                }
                guard let data, let response else {
                    continuation.resume(throwing: TutuError.badResponse)
                    return
                }
                continuation.resume(returning: (data, response))
            }
            task.resume()
        }
    }

    private func boardURL(_ slug: String) throws -> URL {
        guard let url = URL(string: "https://www.tutu.ru/poezda/\(slug)/") else {
            throw TutuError.badURL
        }
        return url
    }

    private func routeURL(_ hash: String) throws -> URL {
        guard var components = URLComponents(string: "https://www.tutu.ru/poezda/view_d.php") else {
            throw TutuError.badURL
        }
        components.queryItems = [URLQueryItem(name: "np", value: hash)]
        guard let url = components.url else { throw TutuError.badURL }
        return url
    }

    // MARK: Disk cache

    private func cacheURL(_ key: String) -> URL {
        cacheDirectory.appendingPathComponent(TutuDigest.sha256Hex(key) + ".json")
    }

    private func loadCache<T: Codable>(_ key: String, maxAge: TimeInterval) -> T? {
        let url = cacheURL(key)
        guard let data = try? Data(contentsOf: url),
              let entry = try? JSONDecoder().decode(TutuCacheEntry<T>.self, from: data)
        else {
            return nil
        }
        let now = clock()
        guard entry.savedAt <= now, now.timeIntervalSince(entry.savedAt) < maxAge else {
            return nil
        }
        return entry.value
    }

    private func saveCache<T: Codable>(_ value: T, key: String) {
        let url = cacheURL(key)
        let entry = TutuCacheEntry(savedAt: clock(), value: value)
        try? FileManager.default.createDirectory(
            at: cacheDirectory,
            withIntermediateDirectories: true
        )
        guard let data = try? JSONEncoder().encode(entry) else { return }
        try? data.write(to: url, options: [.atomic])
    }

    private struct TutuCacheEntry<T: Codable>: Codable {
        let savedAt: Date
        let value: T
    }
}

// MARK: - Defaults

public enum TutuDefaults {
    public static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) "
        + "AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"

    public static var cacheDirectory: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
    }
}

// MARK: - HTTP status

private enum TutuHTTP {
    static func validate(_ response: HTTPURLResponse) throws {
        switch response.statusCode {
        case 200...299:
            return
        case 403, 429:
            throw TutuError.blocked(response.statusCode)
        default:
            throw TutuError.badResponse
        }
    }
}

// MARK: - Transliteration

private enum TutuTranslit {

    /// Cyrillic → Latin, matching the slugs tutu.ru itself uses
    /// (`Павелецкая` → `Paveleckaya`, so `ц` is `c`, not `ts`).
    private static let table: [Character: String] = [
        "а": "a", "б": "b", "в": "v", "г": "g", "д": "d", "е": "e", "ё": "yo",
        "ж": "zh", "з": "z", "и": "i", "й": "y", "к": "k", "л": "l", "м": "m",
        "н": "n", "о": "o", "п": "p", "р": "r", "с": "s", "т": "t", "у": "u",
        "ф": "f", "х": "kh", "ц": "c", "ч": "ch", "ш": "sh", "щ": "shch",
        "ъ": "", "ы": "y", "ь": "", "э": "e", "ю": "yu", "я": "ya",
        // Upper-case pairs map to the same lower-case Latin letters; the
        // capitalisation is restored segment by segment below.
        "А": "a", "Б": "b", "В": "v", "Г": "g", "Д": "d", "Е": "e", "Ё": "yo",
        "Ж": "zh", "З": "z", "И": "i", "Й": "y", "К": "k", "Л": "l", "М": "m",
        "Н": "n", "О": "o", "П": "p", "Р": "r", "С": "s", "Т": "t", "У": "u",
        "Ф": "f", "Х": "kh", "Ц": "c", "Ч": "ch", "Ш": "sh", "Щ": "shch",
        "Ъ": "", "Ы": "y", "Ь": "", "Э": "e", "Ю": "yu", "Я": "ya",
    ]

    /// `Саратов-1` → `Saratov-1`, `Москва` → `Moskva`.
    static func slug(_ name: String) -> String {
        var output = ""
        for character in name.trimmingCharacters(in: .whitespacesAndNewlines) {
            if let mapped = table[character] {
                output += mapped
            } else if character == " " {
                output += "_"
            } else if character == "." {
                continue
            } else if character.isASCII,
                      character.isLetter || character.isNumber || character == "-" || character == "_" {
                output.append(character)
            } else {
                output += "_"
            }
        }

        while output.contains("__") { output = output.replacingOccurrences(of: "__", with: "_") }
        while output.contains("-_") { output = output.replacingOccurrences(of: "-_", with: "_") }
        while output.contains("_-") { output = output.replacingOccurrences(of: "_-", with: "_") }

        let pieces = output.split(separator: "_", omittingEmptySubsequences: true).map { segment -> String in
            capitalize(segment)
        }
        output = pieces.joined(separator: "_")
        return output.trimmingCharacters(in: CharacterSet(charactersIn: "-_"))
    }

    /// Up to three alternates after the base slug: dash/underscore swap,
    /// `yo`↔`e`, duplicated letters collapsed and a trailing `-1`/`_1`
    /// dropped (tutu redirects `Saratov-1-Pass` to `Saratov`).
    static func candidates(_ name: String) -> [String] {
        let base = slug(name)
        var list: [String] = [base]

        func add(_ candidate: String) {
            guard list.count < 4, !candidate.isEmpty, !list.contains(candidate) else { return }
            list.append(candidate)
        }

        add(base.replacingOccurrences(of: "-", with: "_"))
        add(base.replacingOccurrences(of: "_", with: "-"))

        if base.contains("yo") {
            add(base.replacingOccurrences(of: "yo", with: "e"))
        } else if base.contains("Ye") || base.contains("ye") {
            add(base.replacingOccurrences(of: "Ye", with: "Yo")
                .replacingOccurrences(of: "ye", with: "yo"))
        }

        add(base.replacingOccurrences(
            of: "[-_][0-9]+$",
            with: "",
            options: .regularExpression
        ))
        add(collapseDoubles(base))
        add(base.prefix(1).lowercased() + base.dropFirst())

        return list
    }

    /// `saratov` → `Saratov`, `saratov-1-pass` → `Saratov-1-Pass`.
    private static func capitalize(_ segment: Substring) -> String {
        var output = ""
        var previous: Character = "-"
        for character in segment {
            if (previous == "-" || previous.isNumber) && character.isLetter {
                output.append(Character(String(character).uppercased()))
            } else {
                output.append(Character(String(character).lowercased()))
            }
            previous = character
        }
        return output
    }

    private static func collapseDoubles(_ text: String) -> String {
        var output = ""
        var last: Character?
        for character in text {
            if character.isLetter, character == last {
                continue
            }
            output.append(character)
            last = character
        }
        return output
    }
}

// MARK: - Text helpers

private enum TutuText {

    static func decode(_ data: Data) -> String {
        if let text = String(data: data, encoding: .utf8) { return text }
        if let text = String(data: data, encoding: .windowsCP1251) { return text }
        return String(data: data, encoding: .isoLatin1) ?? ""
    }

    static func looksLikeHTML(_ text: String) -> Bool {
        text.contains("<html") || text.contains("<table") || text.contains("<tr")
    }

    static func plain(_ html: String) -> String {
        var text = html
        for (entity, replacement) in entities {
            text = text.replacingOccurrences(of: entity, with: replacement)
        }
        text = text.replacingOccurrences(of: "<!--.*?-->", with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        return text
    }

    static func collapse(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    static func fold(_ text: String) -> String {
        collapse(text)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "ё", with: "е")
            .replacingOccurrences(of: "Ё", with: "Е")
            .lowercased()
    }

    /// True when `name` occurs in the page text in any case.
    static func contains(_ name: String, in html: String) -> Bool {
        let needle = fold(name)
        guard !needle.isEmpty else { return false }
        let haystack = fold(plain(html))
        return haystack.contains(needle)
    }

    static func normalizeRoute(_ text: String) -> String {
        let unified = collapse(text)
            .replacingOccurrences(of: "—", with: "→")
            .replacingOccurrences(of: "–", with: "→")
            .replacingOccurrences(of: "->", with: "→")
        let parts = unified
            .components(separatedBy: "→")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return parts.joined(separator: " → ")
    }

    private static let entities: [(String, String)] = [
        ("&nbsp;", " "),
        ("&#160;", " "),
        ("&amp;", "&"),
        ("&quot;", "\""),
        ("&#39;", "'"),
        ("&laquo;", "«"),
        ("&raquo;", "»"),
        ("&mdash;", "—"),
        ("&ndash;", "–"),
        ("&rarr;", "→"),
    ]
}

// MARK: - Regex

private enum TutuRegex {

    private static let lock = NSLock()
    private static var cache: [String: NSRegularExpression] = [:]

    static func captures(_ pattern: String, in text: String) -> [String] {
        guard let expression = compile(pattern) else { return [] }
        let ns = text as NSString
        return expression
            .matches(in: text, range: NSRange(location: 0, length: ns.length))
            .compactMap { match in
                guard match.numberOfRanges > 1, match.range(at: 1).location != NSNotFound else {
                    return nil
                }
                return ns.substring(with: match.range(at: 1))
            }
    }

    static func firstCapture(_ pattern: String, in text: String) -> String? {
        captures(pattern, in: text).first
    }

    static func windows(around pattern: String, in text: String, radius: Int) -> [String] {
        guard let expression = compile(pattern) else { return [] }
        let ns = text as NSString
        return expression
            .matches(in: text, range: NSRange(location: 0, length: ns.length))
            .map { match in
                let start = max(0, match.range.location - radius)
                let end = min(ns.length, match.range.location + match.range.length + radius)
                return ns.substring(with: NSRange(location: start, length: max(0, end - start)))
            }
    }

    private static func compile(_ pattern: String) -> NSRegularExpression? {
        let key = pattern
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[key] { return cached }
        guard let expression = try? NSRegularExpression(
            pattern: pattern,
            options: [.dotMatchesLineSeparators, .caseInsensitive]
        ) else {
            return nil
        }
        cache[key] = expression
        return expression
    }
}

// MARK: - HTML parsing

private enum TutuHTML {

    // MARK: Board

    static func boardTrains(in html: String) -> [TutuTrain] {
        var rows = TutuRegex.captures(
            "<tr[^>]*data-ti=\"timetable-row\"[^>]*>(.*?)</tr>",
            in: html
        )
        if rows.isEmpty {
            rows = TutuRegex.captures("<tr[^>]*>(.*?)</tr>", in: html)
                .filter { $0.contains("view_d.php?np=") }
        }

        var trains = rows.compactMap(parseTrainRow)
        if trains.isEmpty {
            // Anchor-with-context: bounded window around every route link.
            trains = TutuRegex
                .windows(around: "view_d\\.php\\?np=[A-Za-z0-9_-]+", in: html, radius: 2500)
                .compactMap(parseTrainRow)
        }
        return trains
    }

    static func parseTrainRow(_ chunk: String) -> TutuTrain? {
        guard let hash = TutuRegex.firstCapture("view_d\\.php\\?np=([A-Za-z0-9_-]+)", in: chunk) else {
            return nil
        }

        let number = trainNumber(in: chunk)
        guard !number.isEmpty else { return nil }

        let times = timeList(in: chunk)
        let arrival: String?
        let departure: String?
        if times.count >= 2 {
            arrival = times[0]
            departure = times[1]
        } else {
            arrival = nil
            departure = times.first
        }

        return TutuTrain(
            number: number,
            route: routeText(in: chunk),
            departure: departure,
            arrival: arrival,
            routeHash: hash
        )
    }

    static func trainNumber(in chunk: String) -> String {
        let raw = TutuRegex.firstCapture("data-ti=\"train-number\"[^>]*>(.*?)</a>", in: chunk) ?? ""
        let text = TutuText.collapse(TutuText.plain(raw))
        if let number = TutuRegex.firstCapture("^(\\d{1,3}[[:alpha:]]?)", in: text), !number.isEmpty {
            return number
        }
        if let fallback = TutuRegex.firstCapture("\\b(\\d{3}[[:alpha:]]?)\\b", in: TutuText.plain(chunk)) {
            return fallback
        }
        return ""
    }

    static func timeList(in chunk: String) -> [String] {
        let tagged = TutuRegex.captures(
            "data-ti=\"train-time\"[^>]*>\\s*((?:[01]?\\d|2[0-3]):[0-5]\\d)",
            in: chunk
        )
        if !tagged.isEmpty { return tagged }
        return TutuRegex.captures(
            "\\b((?:[01]?\\d|2[0-3]):[0-5]\\d)\\b",
            in: TutuText.plain(chunk)
        )
    }

    static func routeText(in chunk: String) -> String {
        var parts: [String] = []
        let head = TutuRegex.firstCapture(
            "data-ti=\"train-direction-text\"[^>]*>(.*?)</span>",
            in: chunk
        )
        let tail = TutuRegex.firstCapture(
            "data-ti=\"train-direction-link\"[^>]*>(.*?)</a>",
            in: chunk
        )
        for part in [head, tail] {
            guard let part else { continue }
            let text = TutuText.collapse(TutuText.plain(part))
            if !text.isEmpty { parts.append(text) }
        }
        if parts.isEmpty,
           let whole = TutuRegex.firstCapture(
               "data-ti=\"train-direction\"[^>]*>(.*?)</div>",
               in: chunk
           ) {
            let text = TutuText.collapse(TutuText.plain(whole))
            if !text.isEmpty { parts = [text] }
        }
        return TutuText.normalizeRoute(parts.joined(separator: " "))
    }

    // MARK: Stops

    static func stops(in html: String) -> [TutuStop] {
        var rows = TutuRegex.captures(
            "<tr[^>]*data-ti=\"train-route-station-row\"[^>]*>(.*?)</tr>",
            in: html
        )
        if rows.isEmpty {
            rows = TutuRegex.captures("<tr[^>]*>(.*?)</tr>", in: html)
                .filter { $0.contains("train-route-station-name") }
        }

        var result: [TutuStop] = []
        result.reserveCapacity(rows.count)
        for row in rows {
            guard let nameCell = TutuRegex.firstCapture(
                "data-ti=\"train-route-station-name\"[^>]*>(.*?)</td>",
                in: row
            ) else {
                continue
            }
            let name = TutuText.collapse(TutuText.plain(nameCell))
            guard !name.isEmpty else { continue }

            result.append(
                TutuStop(
                    name: name,
                    arrival: time(in: cell("train-route-arrival", row)),
                    departure: time(in: cell("train-route-departure", row)),
                    kilometres: kilometres(in: cell("train-route-distance", row))
                )
            )
        }
        return result
    }

    static func cell(_ attribute: String, _ row: String) -> String {
        guard let raw = TutuRegex.firstCapture(
            "data-ti=\"\(attribute)\"[^>]*>(.*?)</td>",
            in: row
        ) else {
            return ""
        }
        return TutuText.plain(raw)
    }

    static func time(in text: String) -> String? {
        let value = TutuText.collapse(text)
        guard value.range(
            of: "^(?:[01]?\\d|2[0-3]):[0-5]\\d$",
            options: .regularExpression
        ) != nil else {
            return nil
        }
        if value.count == 4 { return "0" + value }
        return value
    }

    static func kilometres(in text: String) -> Int? {
        guard let digits = TutuRegex.firstCapture("(\\d+)", in: text) else { return nil }
        return Int(digits)
    }
}

// MARK: - Route filter

private enum TutuRouteFilter {

    static func select(_ trains: [TutuTrain], from: String, to: String, limit: Int) -> [TutuTrain] {
        guard limit > 0 else { return [] }
        let origin = TutuText.fold(from)
        let destination = TutuText.fold(to)
        guard !origin.isEmpty, !destination.isEmpty else { return [] }

        var seen = Set<String>()
        var result: [TutuTrain] = []
        for train in trains {
            let segments = train.route
                .components(separatedBy: "→")
                .map { TutuText.fold($0) }
                .filter { !$0.isEmpty }
            guard let fromIndex = segments.firstIndex(where: { matches($0, origin) }),
                  let toIndex = segments.firstIndex(where: { matches($0, destination) }),
                  fromIndex < toIndex
            else {
                continue
            }
            let key = "\(train.number)|\(train.routeHash)"
            guard seen.insert(key).inserted else { continue }
            result.append(train)
            if result.count >= limit { break }
        }
        return result
    }

    static func matches(_ segment: String, _ needle: String) -> Bool {
        guard !needle.isEmpty, !segment.isEmpty else { return false }
        if segment == needle { return true }
        if segment.contains(needle) { return true }
        return needle.contains(segment) && segment.count >= 4
    }
}

// MARK: - Trip mapping

private enum TutuTrip {

    static func build(
        train: TutuTrain,
        stops: [TutuStop],
        from: String,
        to: String,
        day: Date,
        timeZone: TimeZone
    ) -> Trip? {
        var roll = TutuRoll(dayStart: TutuTime.startOfDay(day, in: timeZone))

        if let slice = slice(stops, from: from, to: to), slice.count >= 2 {
            var stations: [Station] = []
            stations.reserveCapacity(slice.count)
            for (offset, stop) in slice.enumerated() {
                let arrival = roll.date(TutuTime.minutes(stop.arrival))
                let departure = roll.date(TutuTime.minutes(stop.departure))
                let zoneID = StationCatalog.exact(stop.name)?.timeZoneID ?? timeZone.identifier
                stations.append(
                    Station(
                        name: stop.name,
                        timeZoneID: zoneID,
                        arrival: offset == 0 ? nil : arrival,
                        departure: offset == slice.count - 1 ? nil : departure,
                        coordinate: CoordinateResolver.coordinate(forStationName: stop.name)
                    )
                )
            }
            let start = stations.first?.departure ?? stations.first?.arrival ?? day
            return Trip(trainNumber: train.number, startDate: start, stations: stations)
        }

        // No usable stop table: the board row itself carries two times.
        let departure = roll.date(TutuTime.minutes(train.departure))
        let arrival = roll.date(TutuTime.minutes(train.arrival))
        guard departure != nil || arrival != nil else { return nil }

        let fromStation = Station(
            name: from,
            timeZoneID: StationCatalog.exact(from)?.timeZoneID ?? timeZone.identifier,
            departure: departure,
            coordinate: CoordinateResolver.coordinate(forStationName: from)
        )
        let toStation = Station(
            name: to,
            timeZoneID: StationCatalog.exact(to)?.timeZoneID ?? timeZone.identifier,
            arrival: arrival,
            coordinate: CoordinateResolver.coordinate(forStationName: to)
        )
        return Trip(
            trainNumber: train.number,
            startDate: departure ?? day,
            stations: [fromStation, toStation]
        )
    }

    static func slice(_ stops: [TutuStop], from: String, to: String) -> [TutuStop]? {
        guard !stops.isEmpty else { return nil }
        let origin = TutuText.fold(from)
        let destination = TutuText.fold(to)
        let names = stops.map { TutuText.fold($0.name) }

        guard let fromIndex = names.firstIndex(where: { TutuRouteFilter.matches($0, origin) }) else {
            return nil
        }
        guard fromIndex + 1 < names.count else { return nil }

        let toIndex = ((fromIndex + 1)..<names.count)
            .first { TutuRouteFilter.matches(names[$0], destination) }
        guard let toIndex, toIndex > fromIndex else { return nil }
        return Array(stops[fromIndex...toIndex])
    }
}

// MARK: - Time helpers

private enum TutuTime {

    /// "14:05", "8:05" → minutes since midnight.
    static func minutes(_ text: String?) -> Int? {
        guard let text else { return nil }
        let parts = text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ":")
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

    static func startOfDay(_ date: Date, in timeZone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar.startOfDay(for: date)
    }
}

/// Monotonic clock within a trip: every time that decreases rolls into the
/// next day, so `23:50 → 00:10` becomes a 20-minute dwell across midnight.
private struct TutuRoll {

    let dayStart: Date
    private var last: Int?
    private var offsetDays = 0

    init(dayStart: Date) {
        self.dayStart = dayStart
    }

    mutating func date(_ minutes: Int?) -> Date? {
        guard let minutes else { return nil }
        if let last, minutes < last { offsetDays += 1 }
        last = minutes
        let total = offsetDays * 1440 + minutes
        return dayStart.addingTimeInterval(TimeInterval(total * 60))
    }
}

// MARK: - SHA-256

/// Minimal SHA-256, used only to name cache files deterministically.
private enum TutuDigest {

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

    static func sha256Hex(_ text: String) -> String {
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
