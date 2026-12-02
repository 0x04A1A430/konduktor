import Foundation

// MARK: - Deterministic Moscow-time helpers

/// Time zone used by every demo station except Саратов-1.
private let demoMoscowTimeZoneID = "Europe/Moscow"

private let demoMoscowTimeZone: TimeZone =
    TimeZone(identifier: demoMoscowTimeZoneID) ?? TimeZone(secondsFromGMT: 3 * 3600) ?? .current

/// Fixed calendar, so `msk(_:_:)` returns the same instants on macOS, iOS and Linux
/// regardless of the machine time zone or locale.
private let demoMoscowCalendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = demoMoscowTimeZone
    calendar.locale = Locale(identifier: "en_US_POSIX")
    return calendar
}()

/// Midnight of the demo day (3 December 2026, Moscow time).
private let demoDayStart: Date = {
    var components = DateComponents()
    components.year = 2026
    components.month = 12
    components.day = 3
    components.hour = 0
    components.minute = 0
    components.second = 0
    return demoMoscowCalendar.date(from: components) ?? Date(timeIntervalSince1970: 1_796_289_600)
}()

/// Wall-clock time on the demo day (3 December 2026, Moscow).
func msk(_ hour: Int, _ minute: Int) -> Date {
    msk(hour, minute, days: 0)
}

/// Same as `msk(_:_:)`, shifted by whole days (used for after-midnight stations).
func msk(_ hour: Int, _ minute: Int, days: Int) -> Date {
    var components = demoMoscowCalendar.dateComponents([.year, .month, .day], from: demoDayStart)
    components.hour = hour
    components.minute = minute
    components.second = 0
    let date = demoMoscowCalendar.date(from: components) ?? demoDayStart
    return demoMoscowCalendar.date(byAdding: .day, value: days, to: date) ?? date.addingTimeInterval(TimeInterval(days) * 86_400)
}

// MARK: - Demo data

/// Deterministic demo content for demo mode, previews and tests.
///
/// The trip mirrors spec §6: train 016А, Москва-Павелецкая → Саратов-1, nine stations,
/// contiguous timeline, all times in Moscow time except Саратов-1 (Europe/Saratov).
public enum DemoData {

    /// 2026-12-03 12:20 Moscow time — the trip is in transit, next stop is Рязань-1.
    ///
    /// Note: the brief spelled this instant as `Date(timeIntervalSince1970: 1764753600)`,
    /// but that epoch is 2025-12-03 12:20 MSK (one year earlier than the stated date).
    /// The demo is anchored to the stated calendar day, so this value is 1796289600.
    public static let fixedNow = msk(12, 20)

    /// The active demo trip (also mirrored by `mock_schedule.json`).
    public static var trip016A: Trip { storedTrip016A }

    /// Three finished trips of the previous weeks, used by the history screen.
    public static var sampleHistory: [Trip] { storedSampleHistory }

    // MARK: Storage

    private static let storedTrip016A: Trip = makeTrip016A()
    private static let storedSampleHistory: [Trip] = makeSampleHistory()

    /// Compact station factory: `st("Рязань-1", arr: msk(14, 2), dep: msk(14, 6))`.
    private static func st(
        _ name: String,
        zone: String = "Europe/Moscow",
        arr: Date? = nil,
        dep: Date? = nil,
        platform: PlatformSide = .unknown,
        note: String? = nil,
        tech: Bool = false
    ) -> Station {
        Station(
            name: name,
            timeZoneID: zone,
            arrival: arr,
            departure: dep,
            platform: platform,
            note: note,
            isTechnical: tech
        )
    }

    // MARK: Trip 016А

    private static func makeTrip016A() -> Trip {
        Trip(
            trainNumber: "016А",
            startDate: msk(11, 40),
            stations: [
                st("Москва-Павелецкая", dep: msk(11, 40)),
                st("Рязань-1", arr: msk(14, 2), dep: msk(14, 6)),
                st("Ряжск-1", arr: msk(15, 31), dep: msk(15, 34), platform: .left),
                st("Мичуринск-Воронежский", arr: msk(17, 47), dep: msk(17, 55)),
                st("Ртищево-1", arr: msk(21, 19), dep: msk(21, 24), platform: .right),
                st("Вертуновка", arr: msk(22, 38), dep: msk(22, 40)),
                st("Аткарск", arr: msk(23, 29), dep: msk(23, 33), note: "Стоп-кран у третьего вагона"),
                st("Татищево", arr: msk(0, 41, days: 1), dep: msk(0, 43, days: 1), tech: true),
                st("Саратов-1", zone: "Europe/Saratov", arr: msk(3, 12, days: 1)),
            ]
        )
    }

    // MARK: History

    private static func makeSampleHistory() -> [Trip] {
        var trips: [Trip] = []

        // Week 1 back (19.11.2026): eight stations, Вертуновка skipped, eleven-minute
        // late departure, Ряжск-1 on the right-hand platform.
        trips.append(
            Trip(
                trainNumber: "016А",
                startDate: msk(11, 51, days: -14),
                stations: [
                    st("Москва-Павелецкая", dep: msk(11, 51, days: -14), note: "Опоздание отправления 11 мин"),
                    st("Рязань-1", arr: msk(14, 14, days: -14), dep: msk(14, 18, days: -14)),
                    st("Ряжск-1", arr: msk(15, 43, days: -14), dep: msk(15, 46, days: -14), platform: .right),
                    st("Мичуринск-Воронежский", arr: msk(17, 59, days: -14), dep: msk(18, 07, days: -14)),
                    st("Ртищево-1", arr: msk(21, 33, days: -14), dep: msk(21, 38, days: -14)),
                    st("Аткарск", arr: msk(23, 43, days: -14), dep: msk(23, 47, days: -14)),
                    st("Татищево", arr: msk(0, 55, days: -13), dep: msk(0, 57, days: -13), tech: true),
                    st("Саратов-1", zone: "Europe/Saratov", arr: msk(3, 24, days: -13)),
                ]
            )
        )

        // Week 2 back (26.11.2026): the full route, three-minute late arrival,
        // platform change on Ртищево-1 and a shortened stop in Аткарск.
        trips.append(
            Trip(
                trainNumber: "016А",
                startDate: msk(11, 40, days: -7),
                stations: [
                    st("Москва-Павелецкая", dep: msk(11, 40, days: -7)),
                    st("Рязань-1", arr: msk(14, 3, days: -7), dep: msk(14, 7, days: -7)),
                    st("Ряжск-1", arr: msk(15, 32, days: -7), dep: msk(15, 35, days: -7), platform: .left),
                    st("Мичуринск-Воронежский", arr: msk(17, 48, days: -7), dep: msk(17, 56, days: -7)),
                    st("Ртищево-1", arr: msk(21, 20, days: -7), dep: msk(21, 26, days: -7), platform: .left),
                    st("Вертуновка", arr: msk(22, 40, days: -7), dep: msk(22, 42, days: -7)),
                    st("Аткарск", arr: msk(23, 31, days: -7), dep: msk(23, 33, days: -7), note: "Стоянка сокращена до 2 мин"),
                    st("Татищево", arr: msk(0, 43, days: -6), dep: msk(0, 45, days: -6), tech: true),
                    st("Саратов-1", zone: "Europe/Saratov", arr: msk(3, 23, days: -6)),
                ]
            )
        )

        // Three weeks back (12.11.2026): different train number, eight stations,
        // morning departure, arrival reported four minutes late.
        trips.append(
            Trip(
                trainNumber: "132Н",
                startDate: msk(8, 15, days: -21),
                stations: [
                    st("Москва-Павелецкая", dep: msk(8, 15, days: -21)),
                    st("Рязань-1", arr: msk(10, 34, days: -21), dep: msk(10, 38, days: -21)),
                    st("Ряжск-1", arr: msk(12, 1, days: -21), dep: msk(12, 4, days: -21), platform: .left),
                    st("Мичуринск-Воронежский", arr: msk(14, 12, days: -21), dep: msk(14, 21, days: -21)),
                    st("Ртищево-1", arr: msk(17, 40, days: -21), dep: msk(17, 46, days: -21), platform: .right),
                    st("Аткарск", arr: msk(19, 51, days: -21), dep: msk(19, 55, days: -21)),
                    st("Татищево", arr: msk(20, 59, days: -21), dep: msk(21, 1, days: -21), tech: true),
                    st("Саратов-1", zone: "Europe/Saratov", arr: msk(23, 27, days: -21), note: "Прибытие с опозданием 4 мин"),
                ]
            )
        )

        return trips
    }
}
