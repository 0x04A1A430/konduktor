import Foundation

// MARK: - Entry

/// What the conductor remembers about a station by its name, across trips.
///
/// Trips are ephemeral: `Station.platform` starts as `.unknown` on every new
/// trip, and a note written on one trip is gone with it. This entry is the
/// long-lived counterpart, keyed by station name rather than station UUID.
public struct StationMemoryEntry: Codable, Hashable, Sendable {
    /// Station name as typed in the schedule («Саратов-1»).
    public var name: String
    /// Saved note; `nil` when the user cleared it.
    public var note: String?
    /// Saved platform side; `nil` means "not known yet".
    public var platform: PlatformSide?
    public var updatedAt: Date

    public init(
        name: String,
        note: String? = nil,
        platform: PlatformSide? = nil,
        updatedAt: Date
    ) {
        self.name = name
        self.note = note
        self.platform = platform
        self.updatedAt = updatedAt
    }
}

// MARK: - Codec

/// JSON persistence for the station memory list (sorted keys, ISO-8601 dates).
///
/// The file is a small envelope so the format can grow without guessing:
/// `{ "schemaVersion": 1, "stations": [ ... ] }`.
public enum StationMemoryCodec {

    public static let schemaVersion = 1

    public enum CodecError: Error, Equatable {
        /// Written by a newer app build; the file is left alone.
        case unsupportedSchema(Int)
    }

    private struct File: Codable {
        var schemaVersion: Int
        var stations: [StationMemoryEntry]
    }

    public static func encode(_ entries: [StationMemoryEntry]) throws -> Data {
        // Sorted by folded name: the file is stable and diffs stay tiny.
        let sorted = entries.sorted {
            StationMemoryMerging.key(for: $0.name) < StationMemoryMerging.key(for: $1.name)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(File(schemaVersion: schemaVersion, stations: sorted))
    }

    public static func decode(_ data: Data) throws -> [StationMemoryEntry] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let file = try decoder.decode(File.self, from: data)
        guard file.schemaVersion <= schemaVersion else {
            throw CodecError.unsupportedSchema(file.schemaVersion)
        }
        return file.stations
    }
}

// MARK: - Merging

/// Fills trip stations from the long-lived station memory.
///
/// Rules (first match wins per station, nothing is invented):
/// - stations are matched by name, folded (trimmed, case- and diacritic-
///   insensitive), so «саратов-1» finds «Саратов-1»;
/// - when the same name appears twice in memory, the entry with the newest
///   `updatedAt` wins;
/// - `station.note` is filled only when the trip has no note (empty or blank);
///   a blank memory note is ignored;
/// - `station.platform` is filled only when the trip has `.unknown` and memory
///   holds a concrete side; a memory `.unknown`/`nil` is ignored;
/// - every other field (times, ids, train number) is left untouched.
public enum StationMemoryMerging {

    /// Normalised lookup key: trimmed, case- and diacritic-insensitive.
    public static func key(for name: String) -> String {
        name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    public static func apply(memory: [StationMemoryEntry], to trip: Trip) -> Trip {
        guard !memory.isEmpty, !trip.stations.isEmpty else { return trip }

        var lookup: [String: StationMemoryEntry] = [:]
        for entry in memory {
            let key = key(for: entry.name)
            guard !key.isEmpty else { continue }
            if let existing = lookup[key], existing.updatedAt >= entry.updatedAt { continue }
            lookup[key] = entry
        }
        guard !lookup.isEmpty else { return trip }

        var merged = trip
        for index in merged.stations.indices {
            let stationKey = key(for: merged.stations[index].name)
            guard let entry = lookup[stationKey] else { continue }

            if isBlank(merged.stations[index].note),
               let note = entry.note?.trimmingCharacters(in: .whitespacesAndNewlines),
               !note.isEmpty {
                merged.stations[index].note = note
            }

            if merged.stations[index].platform == .unknown,
               let platform = entry.platform,
               platform != .unknown {
                merged.stations[index].platform = platform
            }
        }
        return merged
    }

    private static func isBlank(_ text: String?) -> Bool {
        guard let text else { return true }
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}
