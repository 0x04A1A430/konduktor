import Foundation

// MARK: - Template stop

/// One stop of a schedule template. Offsets are wall-clock minutes from the
/// departure of the first stop.
public struct ScheduleStop: Codable, Hashable, Sendable {
    public let name: String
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

    public init(
        trainNumber: String,
        routeName: String,
        departureMinutes: Int = 0,
        stops: [ScheduleStop]
    ) {
        self.trainNumber = trainNumber
        self.routeName = routeName
        self.departureMinutes = departureMinutes
        self.stops = stops
    }
}

// MARK: - Catalog

/// Offline schedule templates decoded once from `Resources/schedules.json`.
///
/// The catalog covers the whole long-distance number space (001–899), so any
/// number a conductor types resolves to a template. Lookups are tolerant:
/// «47», «047» and «047А» all find train 047, «16а» and «016A» find 016А.
public enum ScheduleCatalog {

    /// Every template, sorted by numeric part and letter suffix.
    public static var all: [ScheduleTemplate] { stored }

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

    /// Suggestions by train number or route/stop words (exact first, then
    /// numeric prefix, then route prefix and words, then substring).
    public static func suggestTrains(_ query: String, limit: Int = 6) -> [ScheduleTemplate] {
        let cap = max(0, limit)
        guard cap > 0 else { return [] }

        let text = folded(query)
        let wanted = parts(query)
        let hasDigits = !wanted.digits.isEmpty
        guard !text.isEmpty || hasDigits else { return Array(stored.prefix(cap)) }

        var matches: [Match] = []
        matches.reserveCapacity(16)

        for entry in index {
            let rank: Int
            if hasDigits, entry.normalized == wanted.normalized {
                rank = 0
            } else if hasDigits, entry.digits.hasPrefix(wanted.digits) {
                rank = 1
            } else if !text.isEmpty, entry.route.hasPrefix(text) {
                rank = 2
            } else if !text.isEmpty, entry.words.contains(where: { $0.hasPrefix(text) }) {
                rank = 3
            } else if hasDigits, entry.digits.contains(wanted.digits) {
                rank = 4
            } else if !text.isEmpty, entry.search.contains(text) {
                rank = 5
            } else {
                continue
            }
            matches.append(Match(entry: entry, rank: rank))
        }

        matches.sort { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            if lhs.entry.digits != rhs.entry.digits { return lhs.entry.digits < rhs.entry.digits }
            return lhs.entry.template.trainNumber < rhs.entry.template.trainNumber
        }

        return matches.prefix(cap).map { $0.entry.template }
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
           let template = firstServing(from: fromKey, to: toKey, in: index.filter {
               $0.digitsNumber == wanted.digitsNumber
           }) {
            return template
        }

        return firstServing(from: fromKey, to: toKey, in: index)
    }

    /// Template by train number ("016А", "016", "016A", "16а", "47" all match).
    public static func template(for trainNumber: String) -> ScheduleTemplate? {
        let wanted = parts(trainNumber)
        guard !wanted.digits.isEmpty else { return nil }

        // 1. Exact normalised match.
        if let exact = index.first(where: { $0.normalized == wanted.normalized }) {
            return exact.template
        }

        // 2. Same numeric part: «012А» matches «012Б», «016» matches «016А».
        if let numeric = index.first(where: { $0.digitsNumber == wanted.digitsNumber }) {
            return numeric.template
        }

        // 3. Numeric prefix.
        if let prefixed = index.first(where: { $0.digits.hasPrefix(wanted.digits) }) {
            return prefixed.template
        }

        return nil
    }

    // MARK: Storage

    private struct Match {
        let entry: Entry
        let rank: Int
    }

    private struct Entry {
        let template: ScheduleTemplate
        let normalized: String
        let digits: String
        let digitsNumber: Int?
        let route: String
        let search: String
        let words: [String]
    }

    private struct TrainNumberParts {
        let normalized: String
        let digits: String
        var digitsNumber: Int? { Int(digits) }
    }

    private static let stored: [ScheduleTemplate] = load()
    private static let index: [Entry] = makeIndex(stored)

    private static func load() -> [ScheduleTemplate] {
        guard
            let url = Bundle.module.url(forResource: "schedules", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let decoded = try? JSONDecoder().decode([ScheduleTemplate].self, from: data)
        else {
            return []
        }
        return decoded.sorted { lhs, rhs in
            let left = parts(lhs.trainNumber)
            let right = parts(rhs.trainNumber)
            if left.digits != right.digits { return left.digits < right.digits }
            return left.normalized < right.normalized
        }
    }

    private static func makeIndex(_ templates: [ScheduleTemplate]) -> [Entry] {
        templates.map { template in
            let number = parts(template.trainNumber)
            let route = folded(template.routeName)
            let stopNames = template.stops.map { folded($0.name) }
            let search = ([route] + stopNames).joined(separator: " ")
            var words: [String] = []
            words.reserveCapacity(16)
            for name in [template.routeName] + template.stops.map({ $0.name }) {
                for word in name.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
                    let foldedWord = folded(String(word))
                    if !foldedWord.isEmpty { words.append(foldedWord) }
                }
            }
            return Entry(
                template: template,
                normalized: number.normalized,
                digits: number.digits,
                digitsNumber: Int(number.digits),
                route: route,
                search: search,
                words: words
            )
        }
    }

    private static func firstServing(
        from fromKey: String,
        to toKey: String,
        in entries: [Entry]
    ) -> ScheduleTemplate? {
        for entry in entries {
            let names = entry.template.stops.map { folded($0.name) }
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

    // MARK: Text handling

    /// Case- and diacritic-insensitive form of a string, trimmed.
    private static func folded(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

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
            return TrainNumberParts(normalized: "", digits: "")
        }

        // Trim extra leading zeros, keeping at least three digits.
        while digits.count > 3, digits.first == "0" {
            digits.removeFirst()
        }
        for _ in digits.count..<3 {
            digits = "0" + digits
        }

        return TrainNumberParts(normalized: digits + suffix, digits: digits)
    }

    /// Index of the first stop whose folded name equals `key` (or starts with it
    /// when the query is at least three characters long).
    private static func stopIndex(of key: String, in names: [String]) -> Int? {
        if let exact = names.firstIndex(of: key) { return exact }
        guard key.count >= 3 else { return nil }
        return names.firstIndex { $0.hasPrefix(key) }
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
                    timeZoneID: stop.timeZoneID,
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
        guard let first = template.stops.first else {
            return Trip(trainNumber: template.trainNumber, startDate: departureDay, stations: [])
        }

        let minutes = min(1439, max(0, template.departureMinutes))
        var dayComponents = Calendar.current.dateComponents(
            [.year, .month, .day],
            from: departureDay
        )
        dayComponents.hour = minutes / 60
        dayComponents.minute = minutes % 60
        dayComponents.second = 0

        var zoneCalendar = Calendar(identifier: .gregorian)
        zoneCalendar.timeZone = first.timeZone
        zoneCalendar.locale = Locale(identifier: "en_US_POSIX")

        let departure = zoneCalendar.date(from: dayComponents) ?? departureDay
        return makeTrip(template: template, departure: departure)
    }

    /// Fallback trip when no template exists: two stations, a naive four-hour run.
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
                Station(name: from, timeZoneID: fromZone.identifier, departure: departure),
                Station(name: to, timeZoneID: toZone.identifier, arrival: arrival),
            ]
        )
    }
}
