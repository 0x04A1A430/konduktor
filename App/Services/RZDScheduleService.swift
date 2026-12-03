import Core
import Foundation

// MARK: - RZD schedule service

/// Общая точка входа к онлайновому расписанию РЖД для экранов приложения.
///
/// Клиент создаётся один раз: он держит cookie-jar и часовой дисковый кэш,
/// поэтому второй экран не должен заводить свой. Сам клиент добавляет к
/// переданной папке подкаталог `RZDTimetable`, так что здесь передаётся
/// корень `Caches`.
///
/// `search` работает в режиме single-flight: одновременные запросы с
/// одинаковыми `from`/`to`/`date` ждут одну и ту же сетевую задачу.
@MainActor
enum RZDScheduleService {

    // MARK: Configuration

    /// Тумблер «Онлайн-график РЖД» в настройках; по умолчанию выключен.
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: StorageKey.rzdEnabled) as? Bool ?? false
    }

    /// Пояс станций расписания: Москва — эталон сети РЖД.
    static var timeZone: TimeZone {
        TimeZone(identifier: "Europe/Moscow") ?? .current
    }

    // MARK: State

    /// Ключ — `from|to|день`; значение живёт, пока запрос не завершился.
    private static var inFlight: [String: Task<RZDTimetable, Error>] = [:]

    private static let client: RZDTimetableClient = RZDTimetableClient(
        cacheDirectory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
        calendarTimeZone: TimeZone(identifier: "Europe/Moscow") ?? .current
    )

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = TimeZone(identifier: "Europe/Moscow") ?? .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    // MARK: Search

    /// Расписание на день; повторный вызов тех же параметров переиспользует
    /// уже идущий запрос.
    static func search(from: String, to: String, date: Date) async throws -> RZDTimetable {
        let key = dayKey(from: from, to: to, date: date)
        if let running = inFlight[key] {
            return try await running.value
        }

        let client = self.client
        let task = Task<RZDTimetable, Error>.detached(priority: .userInitiated) {
            try await client.search(from: from, to: to, date: date)
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }

        return try await task.value
    }

    // MARK: Trip

    /// Строка расписания → `Trip` приложения. `nil` — у поезда нет номера,
    /// сопоставлять нечего.
    static func trip(
        from timetable: RZDTimetable,
        train: RZDTrain,
        from: String,
        to: String,
        date: Date
    ) -> Trip? {
        guard !train.number.isEmpty || !train.number2.isEmpty else { return nil }
        return client.trip(
            train: train,
            from: from,
            to: to,
            date: date,
            timeZone: timeZone
        )
    }

    // MARK: Errors

    /// Понятное пользователю объяснение для любого сбоя расписания.
    static func describe(_ error: Error) -> String {
        if let rzd = error as? RZDTimetableError {
            switch rzd {
            case .badURL:
                return String(localized: "Некорректный запрос к расписанию РЖД.")
            case .noStationCode(let name):
                return String(localized: "Станция «\(name)» не найдена на сайте РЖД.")
            case .captcha:
                return String(localized: "Сайт РЖД просит ввести капчу. Попробуйте позже.")
            case .blocked(let code):
                return String(localized: "Сайт РЖД отклонил запрос (\(String(code))).")
            case .badResponse:
                return String(localized: "Сайт РЖД ответил неожиданно. Попробуйте позже.")
            case .decoding:
                return String(localized: "Не удалось разобрать ответ РЖД.")
            case .empty:
                return String(localized: "На эту дату поездов не найдено.")
            }
        }

        if let url = error as? URLError {
            switch url.code {
            case .notConnectedToInternet:
                return String(localized: "Нет подключения к интернету.")
            case .timedOut:
                return String(localized: "Сайт РЖД не ответил вовремя.")
            default:
                break
            }
        }

        return String(localized: "Не удалось загрузить расписание РЖД.")
    }

    // MARK: Key

    private static func dayKey(from: String, to: String, date: Date) -> String {
        let day = dayFormatter.string(from: date)
        return "\(from)|\(to)|\(day)"
    }
}
