import Foundation
import Core

/// Как показывать время на всех экранах приложения.
enum TimeMode: String, CaseIterable, Identifiable {
    /// Всегда по Москве (базовый пояс расписаний).
    case moscow
    /// По часовому поясу станции.
    case station
    /// По поясу станции, а если устройство в соседнем поясе (< 1 ч) — по устройству.
    case adaptive

    var id: String { rawValue }

    /// Короткая подпись сегмента: помещается в треть дорожки без сжатия.
    /// Полное объяснение режимов — сноской под контролом в настройках.
    var title: String {
        switch self {
        case .moscow: return "МСК"
        case .station: return "Местное"
        case .adaptive: return "Авто"
        }
    }
}

/// Единая точка форматирования времени: режим читается из `UserDefaults`
/// (`display.timeMode`) при каждом вызове, поэтому смена в настройках
/// подхватывается без перезапуска.
@MainActor
enum TimeDisplay {

    // MARK: - Mode

    static var mode: TimeMode {
        get {
            let raw = UserDefaults.standard.string(forKey: StorageKey.timeMode) ?? ""
            return TimeMode(rawValue: raw) ?? .station
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: StorageKey.timeMode)
        }
    }

    /// База расписаний — Москва.
    static let moscowZone = TimeZone(identifier: "Europe/Moscow") ?? TimeZone.current

    // MARK: - Zone

    /// Пояс, в котором реально форматируется время.
    static func zone(for stationZone: TimeZone) -> TimeZone {
        switch mode {
        case .moscow:
            return moscowZone
        case .station:
            return stationZone
        case .adaptive:
            return isNearDevice(stationZone) ? TimeZone.current : stationZone
        }
    }

    // MARK: - Output

    /// «14:32» в действующем поясе. Подпись пояса — отдельно, `zoneNote(at:)`.
    static func clock(_ date: Date, at timeZone: TimeZone) -> String {
        TripFormat.clock(date, in: zone(for: timeZone))
    }

    /// «МСК» / «местное UTC+4» / nil — подпись к времени на действующих экранах.
    /// В шторке станции показывается всегда, в остальных местах — только «МСК».
    static func zoneNote(at timeZone: TimeZone) -> String? {
        switch mode {
        case .moscow:
            return "МСК"
        case .station:
            let offset = offsetLabel(timeZone)
            return String(localized: "местное \(offset)")
        case .adaptive:
            return nil
        }
    }

    // MARK: - Helpers

    /// Пояса ближе часа: адаптивно показываем время устройства без подписи.
    private static func isNearDevice(_ stationZone: TimeZone) -> Bool {
        let station = stationZone.secondsFromGMT(for: Date())
        let device = TimeZone.current.secondsFromGMT(for: Date())
        return abs(station - device) < 3600
    }

    /// «UTC+4», «UTC−3», «UTC+5:30».
    private static func offsetLabel(_ zone: TimeZone) -> String {
        let totalMinutes = zone.secondsFromGMT(for: Date()) / 60
        let hours = abs(totalMinutes) / 60
        let minutes = abs(totalMinutes) % 60
        let sign = totalMinutes < 0 ? "−" : "+"
        if minutes == 0 {
            return "UTC\(sign)\(hours)"
        }
        return "UTC\(sign)\(hours):\(String(format: "%02d", minutes))"
    }
}
