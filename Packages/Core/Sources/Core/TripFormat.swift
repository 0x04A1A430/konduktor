import Foundation

/// Форматирование значений для UI. Без `DateFormatter` для обратного отсчёта.
public enum TripFormat {

    /// "1:12:40" — час и больше, "41:07" — меньше часа, отрицательное — "0:00".
    public static func countdown(_ interval: TimeInterval) -> String {
        guard interval.isFinite, interval > 0 else { return "0:00" }
        let total = Int(min(interval, 315_360_000))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return "\(hours):\(pad2(minutes)):\(pad2(seconds))"
        }
        return "\(minutes):\(pad2(seconds))"
    }

    /// "14:32" в указанном часовом поясе.
    public static func clock(_ date: Date, in timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    /// "3 дек" — день без ведущего нуля и родительный падеж месяца.
    public static func shortDate(_ date: Date, in timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.day, .month], from: date)
        let day = components.day ?? 1
        let month = components.month ?? 1
        let names = ["янв", "фев", "мар", "апр", "мая", "июн",
                     "июл", "авг", "сен", "окт", "ноя", "дек"]
        let name = names[min(max(month - 1, 0), names.count - 1)]
        return "\(day) \(name)"
    }

    /// "+12 мин", "−3 мин" (U+2212), "По графику" для нуля.
    public static func signedMinutes(_ minutes: Int) -> String {
        if minutes == 0 { return "По графику" }
        if minutes > 0 { return "+\(minutes) мин" }
        return "\u{2212}\(minutes.magnitude) мин"
    }

    // MARK: - Helpers

    private static func pad2(_ value: Int) -> String {
        value < 10 ? "0\(value)" : "\(value)"
    }
}
