import Foundation

// MARK: - Single trip

/// Stable JSON representation of a `Trip` (sorted keys, ISO-8601 dates).
public enum TripCodec {

    public static func encode(_ trip: Trip) throws -> Data {
        try encoder().encode(trip)
    }

    public static func decode(_ data: Data) throws -> Trip {
        try decoder().decode(Trip.self, from: data)
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

// MARK: - History record

/// One finished trip as stored in the history file.
public struct TripRecord: Codable, Identifiable, Sendable {
    public var id: UUID
    public var trip: Trip
    public var delayMinutes: Int
    public var endedAt: Date

    public init(id: UUID = UUID(), trip: Trip, delayMinutes: Int, endedAt: Date) {
        self.id = id
        self.trip = trip
        self.delayMinutes = delayMinutes
        self.endedAt = endedAt
    }
}

/// JSON representation of the whole history list, with the same encoder settings
/// as `TripCodec`.
public enum TripRecordsCodec {

    public static func encode(_ records: [TripRecord]) throws -> Data {
        try TripCodec.encoder().encode(records)
    }

    public static func decode(_ data: Data) throws -> [TripRecord] {
        try TripCodec.decoder().decode([TripRecord].self, from: data)
    }
}
