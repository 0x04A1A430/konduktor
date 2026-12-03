import Foundation

// MARK: - Station entry

/// A railway station the conductor can pick from the offline catalog.
public struct StationEntry: Codable, Hashable, Sendable {
    public let name: String
    public let timeZoneID: String
    /// Six-digit ESR code when known.
    public let esr: String?

    public init(name: String, timeZoneID: String, esr: String? = nil) {
        self.name = name
        self.timeZoneID = timeZoneID
        self.esr = esr
    }

    public var timeZone: TimeZone {
        TimeZone(identifier: timeZoneID) ?? TimeZone(secondsFromGMT: 0) ?? .current
    }
}

// MARK: - Catalog

/// Offline station catalog decoded once from `Resources/stations.json`.
public enum StationCatalog {

    /// Every known station, ordered alphabetically by folded name.
    public static var all: [StationEntry] { stored }

    /// Suggestions for a partially typed station name.
    ///
    /// Matching is case- and diacritic-insensitive; an entry matches when its full
    /// name starts with the query or when any word of its name does. Prefix matches
    /// come first, then shorter names, then alphabetical order. An empty query
    /// returns the first `limit` names of the alphabetical catalog.
    public static func suggest(_ query: String, limit: Int = 8) -> [StationEntry] {
        let cap = max(0, limit)
        guard cap > 0 else { return [] }

        let needle = folded(query)
        guard !needle.isEmpty else { return Array(stored.prefix(cap)) }

        var matches: [Match] = []
        matches.reserveCapacity(16)

        for entry in stored {
            let key = folded(entry.name)
            let rank: Int
            if key.hasPrefix(needle) {
                rank = 0
            } else if words(of: entry.name).contains(where: { $0.hasPrefix(needle) }) {
                rank = 1
            } else {
                continue
            }
            matches.append(Match(entry: entry, rank: rank, key: key))
        }

        matches.sort { lhs, rhs in
            if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
            if lhs.entry.name.count != rhs.entry.name.count {
                return lhs.entry.name.count < rhs.entry.name.count
            }
            if lhs.key != rhs.key { return lhs.key < rhs.key }
            return lhs.entry.name < rhs.entry.name
        }

        return matches.prefix(cap).map { $0.entry }
    }

    /// Exact (case- and diacritic-insensitive) lookup by station name.
    public static func exact(_ name: String) -> StationEntry? {
        let needle = folded(name)
        guard !needle.isEmpty else { return nil }
        return stored.first { folded($0.name) == needle }
    }

    // MARK: Storage

    private struct Match {
        let entry: StationEntry
        let rank: Int
        let key: String
    }

    private static let stored: [StationEntry] = load()

    private static func load() -> [StationEntry] {
        guard
            let url = Bundle.module.url(forResource: "stations", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let decoded = try? JSONDecoder().decode([StationEntry].self, from: data)
        else {
            return []
        }

        return decoded.sorted { lhs, rhs in
            let left = folded(lhs.name)
            let right = folded(rhs.name)
            if left != right { return left < right }
            return lhs.name < rhs.name
        }
    }

    // MARK: Text handling

    /// Case- and diacritic-insensitive form of a string, trimmed.
    private static func folded(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Folded words of a station name: "Москва-Павелецкая" → ["москва", "павелецкая"].
    private static func words(of name: String) -> [String] {
        name.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map { folded(String($0)) }
            .filter { !$0.isEmpty }
    }
}
