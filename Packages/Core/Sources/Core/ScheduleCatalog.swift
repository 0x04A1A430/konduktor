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
    public let stops: [ScheduleStop]

    public init(trainNumber: String, routeName: String, stops: [ScheduleStop]) {
        self.trainNumber = trainNumber
        self.routeName = routeName
        self.stops = stops
    }
}

// MARK: - Catalog

/// Offline schedule templates decoded once from `Resources/schedules.json`.
public enum ScheduleCatalog {

    public static var all: [ScheduleTemplate] { stored }

    /// Suggestions by train number or route name (prefix first, then substring).
    public static func suggestTrains(_ query: String, limit: Int = 6) -> [ScheduleTemplate] {
        let cap = max(0, limit)
        guard cap > 0 else { return [] }

        let text = folded(query)
        guard !text.isEmpty else { return Array(stored.prefix(cap)) }
        let number = trainKey(query)

        var matches: [Match] = []
        for template in stored {
            let templateNumber = trainKey(template.trainNumber)
            let route = folded(template.routeName)

            let rank: Int
            if !number.isEmpty && templateNumber.hasPrefix(number) {
                rank = 0
            } else if route.hasPrefix(text) {
                rank = 1
            } else if !number.isEmpty && templateNumber.contains(number) {
                rank = 2
            } else if route.contains(text) {
                rank = 3
            } else {
                continue
            }

            matches.append(Match(template: template, rank: rank, key: templateNumber))
        }

        matches.sort { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            if lhs.key != rhs.key { return lhs.key < rhs.key }
            return lhs.template.trainNumber < rhs.template.trainNumber
        }

        return matches.prefix(cap).map { $0.template }
    }

    /// The template for a train number whose stops contain `from` before `to`.
    public static func match(trainNumber: String, from: String, to: String) -> ScheduleTemplate? {
        let key = trainKey(trainNumber)
        let fromKey = folded(from)
        let toKey = folded(to)
        guard !fromKey.isEmpty, !toKey.isEmpty else { return nil }

        let sameTrain = stored.filter { trainKey($0.trainNumber) == key }
        let pool = sameTrain.isEmpty ? stored : sameTrain

        for template in pool {
            let names = template.stops.map { folded($0.name) }
            guard
                let fromIndex = stopIndex(of: fromKey, in: names),
                let toIndex = stopIndex(of: toKey, in: names),
                fromIndex < toIndex
            else {
                continue
            }
            return template
        }

        return nil
    }

    /// Template by train number ("016А", "016A", "16а" all match).
    public static func template(for trainNumber: String) -> ScheduleTemplate? {
        let key = trainKey(trainNumber)
        guard !key.isEmpty else { return nil }
        return stored.first { trainKey($0.trainNumber) == key }
    }

    // MARK: Storage

    private struct Match {
        let template: ScheduleTemplate
        let rank: Int
        let key: String
    }

    private static let stored: [ScheduleTemplate] = load()

    private static func load() -> [ScheduleTemplate] {
        guard
            let url = Bundle.module.url(forResource: "schedules", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let decoded = try? JSONDecoder().decode([ScheduleTemplate].self, from: data)
        else {
            return []
        }
        return decoded
    }

    // MARK: Text handling

    /// Case- and diacritic-insensitive form of a string, trimmed.
    private static func folded(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static let latinLookalikes: [Character: Character] = [
        "A": "А", "B": "В", "C": "С", "E": "Е", "H": "Н",
        "K": "К", "M": "М", "O": "О", "P": "Р", "T": "Т",
        "X": "Х", "Y": "У",
    ]

    /// Normalised train number: uppercase, Latin lookalikes mapped to Cyrillic,
    /// separators dropped, leading zeros of the numeric part removed.
    /// "016А" / "016a" / "16 А" all become "16А".
    private static func trainKey(_ raw: String) -> String {
        let characters: [Character] = raw.uppercased().compactMap { character in
            guard character.isLetter || character.isNumber else { return nil }
            return latinLookalikes[character] ?? character
        }
        guard !characters.isEmpty else { return "" }

        var stripped = characters
        while let first = stripped.first, first == "0" {
            stripped.removeFirst()
        }
        if stripped.isEmpty { stripped = characters }
        return String(stripped)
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
