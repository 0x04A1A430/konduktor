import Foundation
import Core

/// Всё, что виджету нужно знать в конкретный момент: сохранённый рейс, отставание
/// и дата, на которую посчитан `TripRuntime`.
struct WidgetSnapshot {
    let trip: Trip?
    let delay: Delay?
    let now: Date

    init(trip: Trip?, delay: Delay?, now: Date) {
        self.trip = trip
        self.delay = delay
        self.now = now
    }
}

/// Читает App Group контейнер. Приложение пишет туда `current-trip.json` и `delay.json`
/// (`Trip`/`Delay` через `TripCodec`). Любая проблема — «данных нет», без падений.
enum WidgetStorage {

    static let appGroupID = "group.com.example.konduktor"
    static let tripFileName = "current-trip.json"
    static let delayFileName = "delay.json"

    static func load(now: Date) -> WidgetSnapshot {
        guard let container = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: appGroupID
        ) else {
            return WidgetSnapshot(trip: nil, delay: nil, now: now)
        }

        let trip = decode(Trip.self, at: container.appendingPathComponent(tripFileName))
        let delay = decode(Delay.self, at: container.appendingPathComponent(delayFileName))
        return WidgetSnapshot(trip: trip, delay: delay, now: now)
    }

    // MARK: - Decoding

    private static func decode<T: Decodable>(_ type: T.Type, at url: URL) -> T? {
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = tolerantDateStrategy
        return try? decoder.decode(type, from: data)
    }

    /// Принимает и ISO 8601 (как в docs/api.md), и standard Codable Double
    /// (`timeIntervalSinceReferenceDate`), чтобы не зависеть от стратегии TripCodec.
    private static let tolerantDateStrategy = JSONDecoder.DateDecodingStrategy.custom { decoder in
        let container = try decoder.singleValueContainer()

        if let seconds = try? container.decode(Double.self) {
            return Date(timeIntervalSinceReferenceDate: seconds)
        }

        if let string = try? container.decode(String.self) {
            let fractional = ISO8601DateFormatter()
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractional.date(from: string) { return date }

            let plain = ISO8601DateFormatter()
            plain.formatOptions = [.withInternetDateTime]
            if let date = plain.date(from: string) { return date }
        }

        throw DecodingError.dataCorruptedError(
            in: container,
            debugDescription: "Unsupported date representation"
        )
    }
}
