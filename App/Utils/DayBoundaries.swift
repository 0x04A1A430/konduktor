import Foundation
import Core

/// Календарные дни рейса для показа в маршруте, шапке и листе станции.
///
/// Станции сравниваются по локальной дате в своём часовом поясе, а не по
/// абсолютному времени: на переезде Саратов-1 (UTC+4) → Москва (UTC+3) новый
/// день может начаться, хотя между станциями всего час.
enum DayBoundaries {

    /// Станция, с которой начинается новый календарный день.
    struct Day: Hashable, Identifiable {
        /// Индекс станции в `runtime.stations`.
        let index: Int
        /// Момент станции: по нему считаются дата, месяц и день недели.
        let date: Date
        let timeZone: TimeZone

        var id: Int { index }

        /// «4 дек» — короткая дата без ведущего нуля.
        var shortDate: String {
            TripFormat.shortDate(date, in: timeZone)
        }

        /// «4 декабря» — полный месяц; капс включает view.
        var fullDate: String {
            DayBoundaries.fullDate(date, in: timeZone)
        }
    }

    // MARK: - Дни

    /// Новые дни среди показанных станций `indices`, в порядке показа.
    /// Первая станция день не открывает: разделитель над стартом не нужен.
    static func days(in runtime: TripRuntime, indices: [Int]) -> [Day] {
        let visible = indices.filter { runtime.stations.indices.contains($0) }
        guard let firstIndex = visible.first else { return [] }

        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ru_RU")

        let first = runtime.stations[firstIndex]
        var previous = ordinal(of: moment(of: first), in: first.station.timeZone, calendar: calendar)

        var result: [Day] = []
        for index in visible.dropFirst() {
            let station = runtime.stations[index]
            let zone = station.station.timeZone
            guard let date = moment(of: station),
                  let current = ordinal(of: date, in: zone, calendar: calendar) else { continue }

            // День считается новым, только если он позже: обратный переезд
            // в западный пояс не рисует разделитель «вчера».
            if let previous, current > previous {
                result.append(Day(index: index, date: date, timeZone: zone))
            }
            previous = current
        }
        return result
    }

    /// Новые дни по всем станциям рейса.
    static func days(in runtime: TripRuntime) -> [Day] {
        days(in: runtime, indices: Array(runtime.stations.indices))
    }

    // MARK: - Подписи

    /// «сегодня», «завтра» или «4 дек» — относительно `now` в поясе станции.
    static func relativeLabel(for date: Date, in timeZone: TimeZone, now: Date) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "ru_RU")
        calendar.timeZone = timeZone
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: now),
            to: calendar.startOfDay(for: date)
        ).day ?? 0
        switch days {
        case 0: return "сегодня"
        case 1: return "завтра"
        default: return TripFormat.shortDate(date, in: timeZone)
        }
    }

    /// «4 декабря» — полный месяц в указанном поясе.
    static func fullDate(_ date: Date, in timeZone: TimeZone) -> String {
        formatter("d MMMM", in: timeZone).string(from: date)
    }

    /// «чт» — короткий день недели в указанном поясе.
    static func weekdayShort(_ date: Date, in timeZone: TimeZone) -> String {
        formatter("EEE", in: timeZone).string(from: date)
    }

    /// «3 — 4 дек», «3 дек — 4 янв» или «3 дек», когда день один.
    /// Месяцы берутся из `TripFormat.shortDate`, чтобы имена не дублировались.
    static func dateRange(
        from departure: Date,
        in departureZone: TimeZone,
        to arrival: Date,
        in arrivalZone: TimeZone
    ) -> String {
        let start = TripFormat.shortDate(departure, in: departureZone)
        let end = TripFormat.shortDate(arrival, in: arrivalZone)
        guard start != end else { return start }

        let startParts = start.split(separator: " ")
        let endParts = end.split(separator: " ")
        if startParts.count == 2, endParts.count == 2, startParts[1] == endParts[1] {
            return "\(startParts[0]) — \(endParts[0]) \(endParts[1])"
        }
        return "\(start) — \(end)"
    }

    // MARK: - Helpers

    /// Момент станции: сдвинутое время из runtime, иначе плановое.
    private static func moment(of station: StationRuntime) -> Date? {
        station.arrival ?? station.departure
            ?? station.station.arrival ?? station.station.departure
    }

    /// Локальная дата как одно число: год, месяц и день сравниваются сразу.
    private static func ordinal(
        of date: Date?,
        in timeZone: TimeZone,
        calendar: Calendar
    ) -> Int? {
        guard let date else { return nil }
        var calendar = calendar
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = components.year,
              let month = components.month,
              let day = components.day else { return nil }
        return year * 10_000 + month * 100 + day
    }

    private static func formatter(_ format: String, in timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter
    }
}
