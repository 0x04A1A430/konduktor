import Core
import Foundation

// MARK: - HistoryCSV

/// CSV истории рейсов для Excel: разделитель `;`, CRLF, UTF-8 с BOM.
enum HistoryCSV {

    /// Колонки таблицы; порядок совпадает с `row(_:)`.
    static let header = "дата;поезд;откуда;куда;станций;задержка_мин"

    // MARK: Public API

    static func data(_ records: [TripRecord]) -> Data {
        var lines = [header]
        for record in records {
            lines.append(row(record))
        }
        let text = "\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n"
        return Data(text.utf8)
    }

    /// Пишет `Journey-history-<yyyyMMdd>.csv` во временную папку.
    static func fileURL(records: [TripRecord], now: Date) throws -> URL {
        let name = "Journey-history-\(dayStamp(now)).csv"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try data(records).write(to: url, options: .atomic)
        return url
    }

    // MARK: Rows

    private static func row(_ record: TripRecord) -> String {
        let stations = record.trip.stations
        let fields = [
            dateText(record.endedAt, in: stations.last?.timeZone ?? .current),
            record.trip.trainNumber,
            stations.first?.name ?? "",
            stations.last?.name ?? "",
            String(stations.count),
            String(record.delayMinutes)
        ]
        return fields.map(field).joined(separator: ";")
    }

    /// Кавычки только там, где Excel иначе развалит строку.
    private static func field(_ raw: String) -> String {
        let needsQuotes = raw.contains(";")
            || raw.contains("\"")
            || raw.contains("\n")
            || raw.contains("\r")
        guard needsQuotes else { return raw }
        return "\"" + raw.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // MARK: Dates

    private static let rowFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    private static let stampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd"
        return formatter
    }()

    private static func dateText(_ date: Date, in timeZone: TimeZone) -> String {
        rowFormatter.timeZone = timeZone
        return rowFormatter.string(from: date)
    }

    private static func dayStamp(_ date: Date) -> String {
        stampFormatter.timeZone = .current
        return stampFormatter.string(from: date)
    }
}
