import Foundation

// MARK: - Template stop

/// One stop of a schedule template. Offsets are wall-clock minutes from the
/// departure of the first stop.
public struct ScheduleStop: Codable, Hashable, Sendable {
    public let name: String
    /// Template-level zone of the stop, inherited from the train's `z`.
    ///
    /// The bundled file carries one zone per train, so this is the departure
    /// zone rather than the station's own. It is kept as-is (schema unchanged)
    /// and is only the fallback: the zone a stop displays its time in comes
    /// from ``ScheduleCatalog/timeZoneID(forStop:)``.
    public let timeZoneID: String
    public let arrivalOffset: Int?
    public let departureOffset: Int?
    public let isTechnical: Bool
    public let platform: PlatformSide

    public init(
        name: String,
        timeZoneID: String,
        arrivalOffset: Int? = nil,
        departureOffset: Int? = nil,
        isTechnical: Bool = false,
        platform: PlatformSide = .unknown
    ) {
        self.name = name
        self.timeZoneID = timeZoneID
        self.arrivalOffset = arrivalOffset
        self.departureOffset = departureOffset
        self.isTechnical = isTechnical
        self.platform = platform
    }

    public var timeZone: TimeZone {
        TimeZone(identifier: timeZoneID) ?? TimeZone(secondsFromGMT: 0) ?? .current
    }

    // MARK: Codable

    /// Both shapes are accepted:
    ///
    /// * long keys — `name`, `timeZoneID`, `arrivalOffset`, `departureOffset`,
    ///   `isTechnical`, `platform` (`"left"`/`"right"`/`"unknown"`);
    /// * compact keys — `n`, `z`, `a`, `d`, `t`, `p` (`0` unknown, `1` left,
    ///   `2` right).
    private enum CodingKeys: String, CodingKey {
        case name, n
        case timeZoneID, tz, z
        case arrivalOffset, a
        case departureOffset, d
        case isTechnical, t
        case platform, p
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        guard let name = try container.decodeFirstString([.name, .n]) else {
            throw DecodingError.dataCorruptedError(
                forKey: .name,
                in: container,
                debugDescription: "A stop needs `name` or `n`."
            )
        }
        self.name = name

        self.timeZoneID = try container.decodeFirstString([.timeZoneID, .tz, .z]) ?? ""
        self.arrivalOffset = try container.decodeFirstInt([.arrivalOffset, .a])
        self.departureOffset = try container.decodeFirstInt([.departureOffset, .d])

        var technical = false
        for key in [CodingKeys.isTechnical, .t] {
            if let value = try container.decodeIfPresent(Bool.self, forKey: key) {
                technical = value
                break
            }
        }
        self.isTechnical = technical

        var side = PlatformSide.unknown
        for key in [CodingKeys.platform, .p] {
            if let raw = try? container.decode(String.self, forKey: key) {
                side = PlatformSide(rawValue: raw.lowercased()) ?? .unknown
                break
            }
            if let index = try? container.decode(Int.self, forKey: key) {
                side = PlatformSide(compactIndex: index)
                break
            }
        }
        self.platform = side
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(timeZoneID, forKey: .timeZoneID)
        try container.encodeIfPresent(arrivalOffset, forKey: .arrivalOffset)
        try container.encodeIfPresent(departureOffset, forKey: .departureOffset)
        try container.encode(isTechnical, forKey: .isTechnical)
        try container.encode(platform.rawValue, forKey: .platform)
    }
}

private extension PlatformSide {
    /// Compact form: 0 unknown, 1 left, 2 right.
    init(compactIndex: Int) {
        switch compactIndex {
        case 1: self = .left
        case 2: self = .right
        default: self = .unknown
        }
    }
}

// MARK: - Template

/// An offline timetable: a train number, a route title and its stops.
public struct ScheduleTemplate: Codable, Hashable, Sendable {
    public let trainNumber: String
    public let routeName: String
    /// Wall-clock departure time of the first stop, minutes from midnight in
    /// that stop's time zone (0...1439).
    public let departureMinutes: Int
    public let stops: [ScheduleStop]
    /// Human wording of the train's running days as the source gave it
    /// («28, 30 мая, 1 июня»). Absent when the timetable has no days data.
    public let daysText: String?
    /// Running days as `MMDD` integers (528 = May 28, 601 = June 1).
    /// Empty means unknown, never "does not run".
    public let runningDays: Set<Int>
    /// Recurring weekdays as ISO numbers (1 Monday … 7 Sunday). Empty means
    /// unknown. Explicit dates and weekdays are additive when both are known.
    public let weekdays: Set<Int>

    public init(
        trainNumber: String,
        routeName: String,
        departureMinutes: Int = 0,
        stops: [ScheduleStop],
        daysText: String? = nil,
        runningDays: Set<Int> = [],
        weekdays: Set<Int> = []
    ) {
        self.trainNumber = trainNumber
        self.routeName = routeName
        self.departureMinutes = departureMinutes
        self.stops = stops
        self.daysText = daysText
        self.runningDays = runningDays
        self.weekdays = weekdays
    }

    // MARK: Codable

    /// Long keys (`trainNumber`, `routeName`, `departureMinutes`, `stops`,
    /// `daysText`, `runningDays`, `weekdays`) or compact ones (`n`, `r`, `d`,
    /// `s`, `dy`, `dm`, `dw`) plus an optional template zone `z` that every
    /// stop without its own zone inherits.
    private enum CodingKeys: String, CodingKey {
        case trainNumber, n
        case routeName, r
        case departureMinutes, d
        case stops, s
        case timeZoneID, tz, z
        case daysText, dy
        case runningDays, dm
        case weekdays, dw
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        guard let number = try container.decodeFirstString([.trainNumber, .n]) else {
            throw DecodingError.dataCorruptedError(
                forKey: .trainNumber,
                in: container,
                debugDescription: "A template needs `trainNumber` or `n`."
            )
        }
        self.trainNumber = number
        self.routeName = try container.decodeFirstString([.routeName, .r]) ?? ""
        self.departureMinutes = try container.decodeFirstInt([.departureMinutes, .d]) ?? 0
        self.daysText = try container.decodeFirstString([.daysText, .dy])

        var days: Set<Int> = []
        for key in [CodingKeys.runningDays, .dm] {
            if let list = try container.decodeIfPresent([Int].self, forKey: key) {
                days = Set(list.filter { (101...1231).contains($0) })
                break
            }
        }
        self.runningDays = days

        var weekdays: Set<Int> = []
        for key in [CodingKeys.weekdays, .dw] {
            if let list = try container.decodeIfPresent([Int].self, forKey: key) {
                weekdays = Set(list.filter { (1...7).contains($0) })
                break
            }
        }
        self.weekdays = weekdays

        var decodedStops: [ScheduleStop] = []
        for key in [CodingKeys.stops, .s] {
            if let list = try container.decodeIfPresent([ScheduleStop].self, forKey: key) {
                decodedStops = list
                break
            }
        }

        let templateZone = try container.decodeFirstString([.z, .timeZoneID, .tz])
        if templateZone != nil || decodedStops.contains(where: { $0.timeZoneID.isEmpty }) {
            let fallback = templateZone
                ?? decodedStops.first(where: { !$0.timeZoneID.isEmpty })?.timeZoneID
                ?? ""
            self.stops = decodedStops.map { stop in
                guard stop.timeZoneID.isEmpty else { return stop }
                return ScheduleStop(
                    name: stop.name,
                    timeZoneID: fallback,
                    arrivalOffset: stop.arrivalOffset,
                    departureOffset: stop.departureOffset,
                    isTechnical: stop.isTechnical,
                    platform: stop.platform
                )
            }
        } else {
            self.stops = decodedStops
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(trainNumber, forKey: .trainNumber)
        try container.encode(routeName, forKey: .routeName)
        try container.encode(departureMinutes, forKey: .departureMinutes)
        try container.encodeIfPresent(daysText, forKey: .daysText)
        if !runningDays.isEmpty {
            try container.encode(runningDays.sorted(), forKey: .runningDays)
        }
        if !weekdays.isEmpty {
            try container.encode(weekdays.sorted(), forKey: .weekdays)
        }
        try container.encode(stops, forKey: .stops)
    }
}

// MARK: - Decoding helpers

private extension KeyedDecodingContainer {
    /// First key carrying a non-null `String`.
    func decodeFirstString(_ keys: [Key]) throws -> String? {
        for key in keys {
            if let value = try decodeIfPresent(String.self, forKey: key) { return value }
        }
        return nil
    }

    /// First key carrying a non-null `Int`.
    func decodeFirstInt(_ keys: [Key]) throws -> Int? {
        for key in keys {
            if let value = try decodeIfPresent(Int.self, forKey: key) { return value }
        }
        return nil
    }
}

private extension UInt8 {
    var isJSONWhitespace: Bool { self == 0x20 || self == 0x0A || self == 0x0D || self == 0x09 }
}

// MARK: - Catalog

/// Offline schedule templates decoded once from `Resources/schedules.json`.
///
/// The catalog covers the whole long-distance number space (001–999), so any
/// number a conductor types resolves to a template. Lookups are tolerant:
/// «47», «047», «47ж» and «047Ж» all find train 047Ж, «16а» and «016A» find
/// 016А, and a city query finds every train that stops there even when its
/// route title never mentions the city.
///
/// Nothing is decoded at app launch: the resource, the decoded templates and
/// the search index all live in one lazily initialised store. Call
/// ``preload()`` from a background task to front-load that work; `all` and the
/// lookups then only read the prepared store and never decode again.
public enum ScheduleCatalog {

    // MARK: Bundled data version

    /// Date the bundled timetable was last merged, ISO `yyyy-MM-dd`.
    ///
    /// `Resources/schedules.json` carries no date of its own — `Tools/merge_real.py`
    /// writes a bare `{"v":1,"trains":[…]}` envelope — so the date of the last
    /// merge lives here. Re-run the generator and bump this constant in the same
    /// commit (the script prints the resulting bytes/md5 in its summary).
    public static let dataVersionDate = "2026-12-04"

    /// The same date in words: «4 декабря 2026».
    ///
    /// Kept beside ``dataVersionDate`` so a view can show an "as of" date
    /// without building a formatter or calling `Date()`. Update both together.
    public static let dataVersionDateHuman = "4 декабря 2026"

    /// Every template, sorted by numeric part and letter suffix.
    public static var all: [ScheduleTemplate] { store.templates }

    /// Warms the decoded catalog and its index off the main thread.
    ///
    /// Safe to call from app launch; the work happens once and every later
    /// lookup reuses it.
    public static func preload() {
        Task.detached(priority: .utility) {
            _ = ScheduleCatalog.store.templates
        }
    }

    // MARK: Normalisation

    /// Canonical train number: uppercase letters/digits only, numeric part
    /// zero-padded to three digits, trailing letter suffix uppercased.
    ///
    /// - "47"    → "047"
    /// - "016"   → "016"
    /// - "16а"   → "016А"
    /// - " 102 " → "102"
    public static func normalizeTrainNumber(_ raw: String) -> String {
        parts(raw).normalized
    }

    // MARK: Lookup

    /// Suggestions by train number or route/stop words.
    ///
    /// Ranking: exact number (digits + letter) 0, the same digits with any
    /// other letter 1, numbers sharing the typed digit prefix 2, route/stop
    /// word prefix 3, route/stop substring 4. A letter-less query such as «47»
    /// therefore still surfaces the 47x trains, letter suffixes included, and
    /// is never narrowed down to a single exact hit.
    ///
    /// The search walks the precomputed index keys only (folded number, digits
    /// and route/stop words); nothing is folded or decoded per keystroke.
    public static func suggestTrains(_ query: String, limit: Int = 6) -> [ScheduleTemplate] {
        let cap = max(0, limit)
        guard cap > 0 else { return [] }

        let text = folded(query)
        let wanted = parts(query)
        let numeric = looksLikeTrainNumber(query) && !wanted.digits.isEmpty
        guard numeric || !text.isEmpty else {
            return Array(store.alphabetical.prefix(cap))
        }

        let matches: [Entry]
        if numeric {
            matches = numberMatches(wanted, cap: cap, entries: store.entries)
        } else {
            matches = textMatches(text, cap: cap, entries: store.entries)
        }
        return Array(matches.prefix(cap)).map(\.template)
    }

    /// Suggestions restricted to a caller-provided pool, e.g. the templates
    /// that already serve the chosen stations.
    public static func suggestTrains(
        _ query: String,
        in pool: [ScheduleTemplate],
        limit: Int = 6
    ) -> [ScheduleTemplate] {
        let cap = max(0, limit)
        guard cap > 0, !pool.isEmpty else { return [] }

        let text = folded(query)
        let wanted = parts(query)
        let numeric = looksLikeTrainNumber(query) && !wanted.digits.isEmpty
        guard numeric || !text.isEmpty else {
            return Array(pool.sorted { $0.trainNumber < $1.trainNumber }.prefix(cap))
        }

        var entries: [Entry] = []
        entries.reserveCapacity(pool.count)
        var folder = TextFolder()
        for template in pool {
            if let cached = store.byTrainNumber[template.trainNumber] {
                entries.append(cached)
            } else {
                entries.append(makeEntry(template, folder: &folder))
            }
        }
        entries.sort { lhs, rhs in
            if lhs.digits != rhs.digits { return lhs.digits < rhs.digits }
            return lhs.normalized < rhs.normalized
        }

        let matches: [Entry]
        if numeric {
            matches = numberMatches(wanted, cap: cap, entries: entries)
        } else {
            matches = textMatches(text, cap: cap, entries: entries)
        }
        return Array(matches.prefix(cap)).map(\.template)
    }

    /// Templates whose stops contain `from` before `to`.
    ///
    /// - both given: only trains calling at `from` first and at `to` later;
    /// - `from` only: trains departing from that station (it must not be their
    ///   terminal stop);
    /// - `to` only: trains arriving at that station (it must not be their
    ///   first stop).
    ///
    /// Matching is case- and diacritic-insensitive and compares the exact stop
    /// name, as passed by the station pickers. The candidates come from the
    /// precomputed station → templates map, so only trains calling at the
    /// station are inspected. Results are sorted by the template's departure
    /// time of day, then by train number.
    public static func trains(
        from: String? = nil,
        to: String? = nil,
        limit: Int = 30
    ) -> [ScheduleTemplate] {
        let cap = max(0, limit)
        guard cap > 0 else { return [] }

        let fromKey = from.map { folded($0) } ?? ""
        let toKey = to.map { folded($0) } ?? ""
        guard !fromKey.isEmpty || !toKey.isEmpty else { return [] }

        let candidates = store.stationEntries[fromKey.isEmpty ? toKey : fromKey] ?? []
        var results: [Entry] = []
        results.reserveCapacity(min(cap, candidates.count))

        for entry in candidates {
            let names = entry.stopNames

            if !fromKey.isEmpty {
                guard
                    let start = exactStopIndex(of: fromKey, in: names),
                    start < names.count - 1,
                    toKey.isEmpty || (exactStopIndex(of: toKey, in: names).map { start < $0 } ?? false)
                else { continue }
            } else {
                guard let end = exactStopIndex(of: toKey, in: names), end > 0 else { continue }
            }

            results.append(entry)
        }

        results.sort { lhs, rhs in
            if lhs.template.departureMinutes != rhs.template.departureMinutes {
                return lhs.template.departureMinutes < rhs.template.departureMinutes
            }
            return lhs.template.trainNumber < rhs.template.trainNumber
        }

        return Array(results.prefix(cap)).map(\.template)
    }

    /// The template for a train number whose stops contain `from` before `to`.
    ///
    /// The train's own template wins; when it does not serve that pair of
    /// stations the rest of the catalog is searched.
    public static func match(trainNumber: String, from: String, to: String) -> ScheduleTemplate? {
        let wanted = parts(trainNumber)
        let fromKey = folded(from)
        let toKey = folded(to)
        guard !fromKey.isEmpty, !toKey.isEmpty else { return nil }

        if !wanted.digits.isEmpty,
           let family = store.digitsFamilies[wanted.digits],
           let template = firstServing(from: fromKey, to: toKey, in: family) {
            return template
        }

        // Exact station names first (the map), then the whole catalog so a
        // shortened name still reaches its station.
        if let candidates = store.stationEntries[fromKey],
           let template = firstServing(from: fromKey, to: toKey, in: candidates) {
            return template
        }
        return firstServing(from: fromKey, to: toKey, in: store.entries)
    }

    /// Template by train number ("016А", "016", "016A", "16а", "47", "47ж").
    public static func template(for trainNumber: String) -> ScheduleTemplate? {
        let wanted = parts(trainNumber)
        guard !wanted.digits.isEmpty else { return nil }
        let store = self.store

        // 1. Exact match, letter included and across Cyrillic/Latin lookalikes.
        if let exact = store.byMatchKey[wanted.matchKey] {
            return exact.template
        }

        // 2. Same numeric part: «012А» matches «012Б», «016» matches «016А».
        if let numeric = store.byDigits[wanted.digits] {
            return numeric.template
        }

        // 3. Numeric prefix: «47» also reaches 470…479.
        for digits in store.digitsKeys where digits.hasPrefix(wanted.compact) {
            if let prefixed = store.byDigits[digits] {
                return prefixed.template
            }
        }

        return nil
    }

    /// Whether `number` runs on a given month/day (year ignored).
    ///
    /// Matches the train through the same tolerant number lookup as
    /// ``template(for:)``. Returns `nil` when the number is unknown or the
    /// template has no days data — "unknown", not "does not run".
    public static func runsOn(_ number: String, month: Int, day: Int) -> Bool? {
        guard let template = template(for: number) else { return nil }
        return runsOn(template, month: month, day: day)
    }

    /// Days check against a template already in hand.
    ///
    /// Only explicit dates can answer a date-only question; a template that
    /// knows weekdays but no dates returns `nil` here (use the weekday
    /// overload).
    static func runsOn(_ template: ScheduleTemplate, month: Int, day: Int) -> Bool? {
        guard (1...12).contains(month), (1...31).contains(day) else { return nil }
        guard !template.runningDays.isEmpty else { return nil }
        return template.runningDays.contains(month * 100 + day)
    }

    /// Whether `number` runs on a weekday (ISO 1 Monday … 7 Sunday) and/or date.
    ///
    /// Explicit dates and recurring weekdays are additive: a template with
    /// `dm` = [528] and `dw` = [4] runs on May 28 and on every Thursday.
    /// Returns `nil` when the template carries neither dates nor weekdays.
    public static func runsOn(
        _ number: String,
        weekday: Int,
        month: Int,
        day: Int
    ) -> Bool? {
        guard let template = template(for: number) else { return nil }
        return runsOn(template, weekday: weekday, month: month, day: day)
    }

    static func runsOn(
        _ template: ScheduleTemplate,
        weekday: Int,
        month: Int,
        day: Int
    ) -> Bool? {
        guard (1...7).contains(weekday),
              (1...12).contains(month),
              (1...31).contains(day)
        else { return nil }
        guard !template.runningDays.isEmpty || !template.weekdays.isEmpty else {
            return nil
        }
        if template.runningDays.contains(month * 100 + day) { return true }
        if template.weekdays.contains(weekday) { return true }
        return false
    }

    // MARK: Matching

    private static func numberMatches(
        _ wanted: TrainNumberParts,
        cap: Int,
        entries: [Entry]
    ) -> [Entry] {
        var exact: [Entry] = []
        var siblings: [Entry] = []
        var prefixed: [Entry] = []
        var prefixedPenalty: [Entry] = []
        exact.reserveCapacity(4)
        siblings.reserveCapacity(4)

        let needle = wanted.compact
        let letterKey = wanted.letterKey
        var collected = 0

        for entry in entries {
            if entry.digits == wanted.digits {
                if letterKey == nil || entry.letterKey == letterKey {
                    exact.append(entry)
                } else {
                    siblings.append(entry)
                }
                collected += 1
            } else if entry.digits.hasPrefix(needle) {
                // Later entries can only rank lower, so once the output is
                // full there is nothing left to find.
                if collected >= cap { break }
                if letterKey == nil || entry.letterKey == letterKey {
                    prefixed.append(entry)
                } else {
                    prefixedPenalty.append(entry)
                }
                collected += 1
            }
        }

        var results: [Entry] = []
        results.reserveCapacity(min(cap, collected))
        results.append(contentsOf: exact)
        results.append(contentsOf: siblings)
        results.append(contentsOf: prefixed)
        results.append(contentsOf: prefixedPenalty)
        if results.count > cap { results.removeLast(results.count - cap) }
        return results
    }

    private static func textMatches(_ text: String, cap: Int, entries: [Entry]) -> [Entry] {
        var prefix: [Entry] = []
        var substring: [Entry] = []
        prefix.reserveCapacity(min(cap, 16))

        for entry in entries {
            if entry.routeKey.hasPrefix(text) || entry.hasWordPrefix(text) {
                prefix.append(entry)
            } else if prefix.count < cap,
                      entry.routeKey.contains(text) || entry.stopsJoined.contains(text) {
                // Substring scanning is the expensive branch; skip it once the
                // prefix bucket alone can satisfy the limit.
                substring.append(entry)
            }
        }

        var results = prefix
        results.append(contentsOf: substring)
        if results.count > cap { results.removeLast(results.count - cap) }
        return results
    }

    private static func firstServing(
        from fromKey: String,
        to toKey: String,
        in entries: [Entry]
    ) -> ScheduleTemplate? {
        for entry in entries {
            let names = entry.stopNames
            guard
                let fromIndex = stopIndex(of: fromKey, in: names),
                let toIndex = stopIndex(of: toKey, in: names),
                fromIndex < toIndex
            else {
                continue
            }
            return entry.template
        }
        return nil
    }

    // MARK: Stop time zones

    /// Display time zone for a stop, resolved from the station catalog.
    ///
    /// A template carries a single zone (`z`) and each stop inherits it, so a
    /// train arriving at Саратов-1 (Europe/Saratov) would be shown in the
    /// Moscow zone, an hour early. Absolute dates never move: offsets stay
    /// minutes from the first departure, only the zone a stop displays in is
    /// corrected.
    ///
    /// Resolution is exact first; when the catalog has no exact entry a single
    /// suggestion is accepted only if it is the same name after trimming, so a
    /// shortened or partial name never silently lands on another station.
    /// Returns `nil` when the name is unknown, letting the caller keep the
    /// template zone.
    public static func timeZoneID(forStop name: String) -> String? {
        let key = folded(name)
        guard !key.isEmpty else { return nil }

        zoneLock.lock()
        if let hit = zoneHits[key] {
            zoneLock.unlock()
            return hit
        }
        if zoneMisses.contains(key) {
            zoneLock.unlock()
            return nil
        }
        zoneLock.unlock()

        let resolved = resolveZone(forStop: name, key: key)

        zoneLock.lock()
        if let resolved {
            zoneHits[key] = resolved
        } else {
            zoneMisses.insert(key)
        }
        zoneLock.unlock()
        return resolved
    }

    private static func resolveZone(forStop name: String, key: String) -> String? {
        if let entry = StationCatalog.exact(name) { return entry.timeZoneID }
        guard let suggestion = StationCatalog.suggest(name, limit: 1).first else { return nil }
        guard folded(suggestion.name) == key else { return nil }
        return suggestion.timeZoneID
    }

    // MARK: Storage

    /// Memo behind ``timeZoneID(forStop:)``: the same station name repeats
    /// across hundreds of templates, so each name is resolved once.
    private static let zoneLock = NSLock()
    private static var zoneHits: [String: String] = [:]
    private static var zoneMisses: Set<String> = []

    private struct Entry: Sendable {
        let template: ScheduleTemplate
        let normalized: String
        let digits: String
        let letter: String?
        let letterKey: String?
        let matchKey: String
        let routeKey: String
        let words: [String]
        let stopNames: [String]
        let stopsJoined: String
        var digitsNumber: Int? { Int(digits) }

        func hasWordPrefix(_ needle: String) -> Bool {
            for word in words where word.hasPrefix(needle) { return true }
            return false
        }
    }

    private struct TrainNumberParts {
        /// Canonical form: three padded digits plus the uppercased letter suffix.
        let normalized: String
        /// Numeric part, zero-padded to three digits.
        let digits: String
        /// Digits as typed with leading zeros removed («47», «016», «1»);
        /// empty when the raw string has no digits.
        let compact: String
        /// Uppercased letter suffix as typed, when present.
        let letter: String?
        /// Letter suffix folded to its Latin lookalike for cross-script matching.
        let letterKey: String?
        var digitsNumber: Int? { Int(digits) }
        var matchKey: String { digits + (letterKey ?? "") }
    }

    /// Everything the lookups need, built once on first access.
    private struct Store: Sendable {
        let templates: [ScheduleTemplate]
        let entries: [Entry]
        let alphabetical: [ScheduleTemplate]
        let digitsKeys: [String]
        let digitsFamilies: [String: [Entry]]
        let byDigits: [String: Entry]
        let byMatchKey: [String: Entry]
        let byTrainNumber: [String: Entry]
        let stationEntries: [String: [Entry]]
    }

    /// Memoises folded text while the index is built, so repeated station
    /// names are folded once instead of tens of thousands of times.
    private struct TextFolder {
        private var foldedNames: [String: String] = [:]
        private var wordLists: [String: [String]] = [:]

        mutating func fold(_ text: String) -> String {
            if let cached = foldedNames[text] { return cached }
            let value = ScheduleCatalog.folded(text)
            foldedNames[text] = value
            return value
        }

        mutating func words(of text: String) -> [String] {
            if let cached = wordLists[text] { return cached }
            var result: [String] = []
            for word in text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
                let value = fold(String(word))
                if !value.isEmpty { result.append(value) }
            }
            wordLists[text] = result
            return result
        }
    }

    private static let rawData: Data? = {
        guard
            let url = Bundle.module.url(forResource: "schedules", withExtension: "json"),
            let data = try? Data(contentsOf: url, options: [.mappedIfSafe])
        else { return nil }
        return data
    }()

    private static let store: Store = makeStore()

    // MARK: Decoding

    /// Decodes either shape of the bundled file:
    ///
    /// * a bare array of templates;
    /// * an envelope `{"v":1,"trains":[…]}` (also accepts `templates`/`data`).
    static func decodeTemplates(from data: Data) throws -> [ScheduleTemplate] {
        let decoder = JSONDecoder()
        let firstByte = data.first(where: { !$0.isJSONWhitespace })
        if firstByte == UInt8(ascii: "{") {
            return try decoder.decode(Envelope.self, from: data).trains
        }
        return try decoder.decode([ScheduleTemplate].self, from: data)
    }

    private struct Envelope: Decodable {
        let trains: [ScheduleTemplate]

        private enum CodingKeys: String, CodingKey {
            case trains, templates, data
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            for key in [CodingKeys.trains, .templates, .data] {
                if let list = try container.decodeIfPresent([ScheduleTemplate].self, forKey: key) {
                    self.trains = list
                    return
                }
            }
            throw DecodingError.dataCorruptedError(
                forKey: .trains,
                in: container,
                debugDescription: "Envelope has no `trains` array."
            )
        }
    }

    private static func makeStore() -> Store {
        let templates = loadTemplates()
        var folder = TextFolder()

        var entries: [Entry] = []
        entries.reserveCapacity(templates.count)
        for template in templates {
            entries.append(makeEntry(template, folder: &folder))
        }

        var digitsFamilies: [String: [Entry]] = [:]
        var byDigits: [String: Entry] = [:]
        var byMatchKey: [String: Entry] = [:]
        var byTrainNumber: [String: Entry] = [:]
        var stationEntries: [String: [Entry]] = [:]
        digitsFamilies.reserveCapacity(1000)
        byDigits.reserveCapacity(1000)
        stationEntries.reserveCapacity(1200)

        for entry in entries {
            digitsFamilies[entry.digits, default: []].append(entry)
            if byDigits[entry.digits] == nil { byDigits[entry.digits] = entry }
            if byMatchKey[entry.matchKey] == nil { byMatchKey[entry.matchKey] = entry }
            byTrainNumber[entry.template.trainNumber] = entry

            var seen = Set<String>(minimumCapacity: entry.stopNames.count)
            for name in entry.stopNames where seen.insert(name).inserted {
                stationEntries[name, default: []].append(entry)
            }
        }

        return Store(
            templates: templates,
            entries: entries,
            alphabetical: templates.sorted { $0.trainNumber < $1.trainNumber },
            digitsKeys: digitsFamilies.keys.sorted(),
            digitsFamilies: digitsFamilies,
            byDigits: byDigits,
            byMatchKey: byMatchKey,
            byTrainNumber: byTrainNumber,
            stationEntries: stationEntries
        )
    }

    private static func loadTemplates() -> [ScheduleTemplate] {
        guard let data = rawData, let decoded = try? decodeTemplates(from: data) else {
            return []
        }
        return decoded.sorted { lhs, rhs in
            let left = parts(lhs.trainNumber)
            let right = parts(rhs.trainNumber)
            if left.digits != right.digits { return left.digits < right.digits }
            return left.normalized < right.normalized
        }
    }

    private static func makeEntry(_ template: ScheduleTemplate, folder: inout TextFolder) -> Entry {
        let number = parts(template.trainNumber)
        let route = folder.fold(template.routeName)

        var stopNames: [String] = []
        stopNames.reserveCapacity(template.stops.count)
        var words: [String] = []
        words.reserveCapacity(template.stops.count * 2)

        for stop in template.stops {
            stopNames.append(folder.fold(stop.name))
            words.append(contentsOf: folder.words(of: stop.name))
        }
        words.append(contentsOf: folder.words(of: template.routeName))

        return Entry(
            template: template,
            normalized: number.normalized,
            digits: number.digits,
            letter: number.letter,
            letterKey: number.letterKey,
            matchKey: number.matchKey,
            routeKey: route,
            words: words,
            stopNames: stopNames,
            stopsJoined: stopNames.joined(separator: " ")
        )
    }

    // MARK: Text handling

    /// Case- and diacritic-insensitive form of a string, trimmed.
    private static func folded(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Numeric queries go through the number index; anything with a letter
    /// that is not part of a number (dashes, dots, digits inside station
    /// names) is treated as text.
    private static func looksLikeTrainNumber(_ raw: String) -> Bool {
        var sawDigit = false
        for character in raw {
            if character.isNumber { sawDigit = true; continue }
            if character.isLetter { continue }
            if character.isWhitespace { continue }
            if character == "№" || character == "#" || character == "." { continue }
            return false
        }
        return sawDigit
    }

    /// Cyrillic letters that are visually identical to Latin ones, so «016A»
    /// typed with a Latin «A» still matches the stored «016А».
    private static let latinLookalikes: [Character: Character] = [
        "А": "A", "В": "B", "С": "C", "Е": "E", "Н": "H", "І": "I",
        "Ј": "J", "К": "K", "М": "M", "О": "O", "Р": "P", "Ѕ": "S",
        "Т": "T", "У": "Y", "Х": "X",
    ]

    /// Splits a raw train number into its canonical form and numeric key.
    ///
    /// Digits are collected first; any letters typed before the first digit
    /// (a prefix like «поезд») are ignored, letters after it form the suffix.
    private static func parts(_ raw: String) -> TrainNumberParts {
        var digits = ""
        var suffix = ""
        var sawDigit = false

        for character in raw.uppercased() {
            if character.isNumber {
                digits.append(character)
                sawDigit = true
            } else if character.isLetter, sawDigit, suffix.count < 3 {
                suffix.append(character)
            }
        }

        guard !digits.isEmpty else {
            return TrainNumberParts(
                normalized: "",
                digits: "",
                compact: "",
                letter: nil,
                letterKey: nil
            )
        }

        // Digits as typed, without leading zeros, for prefix matching: «47»
        // must find 470…479, while «047» stays on the 047 family.
        var compact = digits
        while compact.count > 1, compact.first == "0" {
            compact.removeFirst()
        }

        // Canonical numeric part: at most three digits, zero-padded.
        var padded = digits
        while padded.count > 3, padded.first == "0" {
            padded.removeFirst()
        }
        while padded.count < 3 {
            padded = "0" + padded
        }

        let letter = suffix.isEmpty ? nil : suffix
        return TrainNumberParts(
            normalized: padded + suffix,
            digits: padded,
            compact: compact,
            letter: letter,
            letterKey: letter.map { String($0.map { latinLookalikes[$0] ?? $0 }) }
        )
    }

    /// Index of the first stop whose folded name equals `key` (or starts with it
    /// when the query is at least three characters long).
    private static func stopIndex(of key: String, in names: [String]) -> Int? {
        if let exact = names.firstIndex(of: key) { return exact }
        guard key.count >= 3 else { return nil }
        return names.firstIndex { $0.hasPrefix(key) }
    }

    /// Index of the stop whose folded name is exactly `key`. Used by
    /// `trains(from:to:)`, where the names come straight from the station
    /// pickers and must not fan out to neighbouring stations.
    private static func exactStopIndex(of key: String, in names: [String]) -> Int? {
        names.firstIndex(of: key)
    }
}

// MARK: - Trip builder

/// Turns a schedule template into a `Trip` anchored at a concrete departure.
public enum TripBuilder {

    /// Builds a trip from `template`; `departure` is the wall-clock departure of
    /// the first stop in that stop's time zone.
    public static func makeTrip(template: ScheduleTemplate, departure: Date) -> Trip {
        guard let first = template.stops.first else {
            return Trip(trainNumber: template.trainNumber, startDate: departure, stations: [])
        }

        let zone = TimeZone(identifier: first.timeZoneID) ?? TimeZone(secondsFromGMT: 0) ?? .current
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        calendar.locale = Locale(identifier: "en_US_POSIX")

        func shifted(_ minutes: Int?) -> Date? {
            guard let minutes = minutes else { return nil }
            return calendar.date(byAdding: .minute, value: minutes, to: departure)
                ?? departure.addingTimeInterval(TimeInterval(minutes) * 60)
        }

        let lastIndex = template.stops.count - 1
        var stations: [Station] = []
        stations.reserveCapacity(template.stops.count)

        for (index, stop) in template.stops.enumerated() {
            let arrival: Date?
            let departureDate: Date?

            if index == 0 {
                arrival = nil
                departureDate = departure
            } else if index == lastIndex {
                arrival = shifted(stop.arrivalOffset ?? stop.departureOffset)
                departureDate = nil
            } else {
                arrival = shifted(stop.arrivalOffset ?? stop.departureOffset)
                departureDate = shifted(stop.departureOffset ?? stop.arrivalOffset)
            }

            stations.append(
                Station(
                    name: stop.name,
                    timeZoneID: displayZone(for: stop),
                    arrival: arrival,
                    departure: departureDate,
                    platform: stop.platform,
                    note: nil,
                    isTechnical: stop.isTechnical
                )
            )
        }

        return Trip(trainNumber: template.trainNumber, startDate: departure, stations: stations)
    }

    /// Builds a trip anchored at the template's own departure time of day.
    ///
    /// `departureDay` is any instant on the chosen calendar day (device
    /// calendar); the result starts at that day's `template.departureMinutes`
    /// wall clock in the first stop's time zone.
    public static func makeTrip(template: ScheduleTemplate, departureDay: Date) -> Trip {
        let departure = anchoredDeparture(
            template: template,
            departureDay: departureDay,
            timeZone: .current
        )
        return makeTrip(template: template, departure: departure)
    }

    /// Builds a trip over one segment of a template: from `from` to `to`.
    ///
    /// The train does not have to start at `from`: both names only have to be
    /// stops of the template, with `from` ahead of `to`. Stop times stay the
    /// template's own — the first station keeps the departure the full route
    /// gives it, the last keeps the arrival, and every stop in between keeps
    /// both, so absolute dates never shift. Technical flags, platforms and
    /// coordinates are carried over untouched.
    ///
    /// `departureDay` is any instant on the calendar day the template's first
    /// stop leaves on, read in `timeZone` (device zone by default).
    ///
    /// Returns `nil` when either name is not a stop of the template or `from`
    /// does not come before `to`.
    public static func makeTrip(
        template: ScheduleTemplate,
        from: String,
        to: String,
        departureDay: Date,
        timeZone: TimeZone = .current
    ) -> Trip? {
        let fromKey = folded(from)
        let toKey = folded(to)
        guard !fromKey.isEmpty, !toKey.isEmpty else { return nil }

        let names = template.stops.map { folded($0.name) }
        guard
            let start = names.firstIndex(of: fromKey),
            let end = names.firstIndex(of: toKey),
            start < end
        else { return nil }

        let departure = anchoredDeparture(
            template: template,
            departureDay: departureDay,
            timeZone: timeZone
        )
        let full = makeTrip(template: template, departure: departure)
        guard end < full.stations.count else { return nil }

        var stations = Array(full.stations[start...end])
        guard !stations.isEmpty else { return nil }

        // Boarding stop: departure only. Alighting stop: arrival only.
        stations[0].arrival = nil
        stations[stations.count - 1].departure = nil
        guard let firstDeparture = stations[0].departure else { return nil }

        return Trip(
            trainNumber: template.trainNumber,
            startDate: firstDeparture,
            stations: stations
        )
    }

    /// Absolute departure of the template's first stop on the day `departureDay`
    /// falls on in `timeZone`.
    private static func anchoredDeparture(
        template: ScheduleTemplate,
        departureDay: Date,
        timeZone: TimeZone
    ) -> Date {
        guard let first = template.stops.first else { return departureDay }

        let minutes = min(1439, max(0, template.departureMinutes))
        var dayCalendar = Calendar(identifier: .gregorian)
        dayCalendar.timeZone = timeZone
        dayCalendar.locale = Locale(identifier: "en_US_POSIX")
        var dayComponents = dayCalendar.dateComponents(
            [.year, .month, .day],
            from: departureDay
        )
        dayComponents.hour = minutes / 60
        dayComponents.minute = minutes % 60
        dayComponents.second = 0

        var zoneCalendar = Calendar(identifier: .gregorian)
        zoneCalendar.timeZone = first.timeZone
        zoneCalendar.locale = Locale(identifier: "en_US_POSIX")

        return zoneCalendar.date(from: dayComponents) ?? departureDay
    }

    /// Fallback trip when no template exists: two stations, a naive four-hour run.
    ///
    /// The zones come from the station catalog when the names resolve; the
    /// caller's zones stay the fallback for names the catalog does not know.
    public static func manualTrip(
        trainNumber: String,
        departure: Date,
        from: String,
        to: String,
        fromZone: TimeZone,
        toZone: TimeZone
    ) -> Trip {
        let arrival = departure.addingTimeInterval(4 * 60 * 60)
        return Trip(
            trainNumber: trainNumber,
            startDate: departure,
            stations: [
                Station(
                    name: from,
                    timeZoneID: ScheduleCatalog.timeZoneID(forStop: from) ?? fromZone.identifier,
                    departure: departure
                ),
                Station(
                    name: to,
                    timeZoneID: ScheduleCatalog.timeZoneID(forStop: to) ?? toZone.identifier,
                    arrival: arrival
                ),
            ]
        )
    }

    /// Zone a stop displays its time in: the station's own when the catalog
    /// knows it, otherwise the template zone the stop inherited.
    private static func displayZone(for stop: ScheduleStop) -> String {
        ScheduleCatalog.timeZoneID(forStop: stop.name) ?? stop.timeZoneID
    }

    /// Case- and diacritic-insensitive stop name, trimmed — the same folding the
    /// catalog uses, so a segment matches the stops `trains(from:to:)` found.
    private static func folded(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
