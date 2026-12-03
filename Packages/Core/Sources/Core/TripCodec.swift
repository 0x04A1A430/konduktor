import Foundation

// MARK: - Schema version

/// Типизированная ошибка для файла, записанного более новой версией приложения.
public enum SchemaError: Error, Equatable, CustomStringConvertible {
    /// Конверт хранит версию, которую эта сборка читать не умеет.
    case unsupportedVersion(Int)

    public var description: String {
        switch self {
        case .unsupportedVersion(let version):
            return "Unsupported schema version \(version)"
        }
    }
}

// MARK: - Envelope

/// Общая форма хранения для всех сохраняемых данных:
///
/// ```json
/// {"payload": { … }, "schemaVersion": 1}
/// ```
///
/// Чтение принимает и «голый» payload, записанный до появления версий; такой
/// файл при следующем сохранении переписывается уже в конверте.
enum SchemaEnvelope {

    static let currentVersion = 1

    private struct Envelope<Payload: Codable>: Codable {
        let schemaVersion: Int
        let payload: Payload
    }

    /// Читает только версию, чтобы сразу отдать типизированную ошибку.
    private struct VersionProbe: Decodable {
        let schemaVersion: Int
    }

    static func encode<Payload: Codable>(
        _ payload: Payload,
        with encoder: JSONEncoder
    ) throws -> Data {
        try encoder.encode(Envelope(schemaVersion: currentVersion, payload: payload))
    }

    static func decode<Payload: Codable>(
        _ type: Payload.Type,
        from data: Data,
        with decoder: JSONDecoder
    ) throws -> Payload {
        if let probe = try? decoder.decode(VersionProbe.self, from: data) {
            guard probe.schemaVersion == currentVersion else {
                throw SchemaError.unsupportedVersion(probe.schemaVersion)
            }
            return try decoder.decode(Envelope<Payload>.self, from: data).payload
        }
        // Старый файл (без конверта или голый массив): читаем payload напрямую.
        return try decoder.decode(Payload.self, from: data)
    }
}

// MARK: - Single trip

/// Stable JSON representation of a `Trip` (sorted keys, ISO-8601 dates),
/// wrapped in a versioned envelope.
public enum TripCodec {

    /// Пишет `{"schemaVersion":1,"payload":{…}}` с сортированными ключами.
    public static func encodeVersioned(_ trip: Trip) throws -> Data {
        try SchemaEnvelope.encode(trip, with: encoder())
    }

    /// Читает конверт и старый «голый» `Trip`.
    public static func decodeVersioned(_ data: Data) throws -> Trip {
        try SchemaEnvelope.decode(Trip.self, from: data, with: decoder())
    }

    /// Прежние имена: пишут конверт, читают оба формата.
    public static func encode(_ trip: Trip) throws -> Data {
        try encodeVersioned(trip)
    }

    public static func decode(_ data: Data) throws -> Trip {
        try decodeVersioned(data)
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

/// JSON representation of the whole history list, versioned like `TripCodec`.
public enum TripRecordsCodec {

    public static func encodeVersioned(_ records: [TripRecord]) throws -> Data {
        try SchemaEnvelope.encode(records, with: TripCodec.encoder())
    }

    /// Читает конверт и старый «голый» массив записей.
    public static func decodeVersioned(_ data: Data) throws -> [TripRecord] {
        try SchemaEnvelope.decode([TripRecord].self, from: data, with: TripCodec.decoder())
    }

    public static func encode(_ records: [TripRecord]) throws -> Data {
        try encodeVersioned(records)
    }

    public static func decode(_ data: Data) throws -> [TripRecord] {
        try decodeVersioned(data)
    }
}
