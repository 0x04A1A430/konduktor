import Core
import Foundation

// MARK: - tutu.ru schedule service

/// Общая точка входа к онлайновому расписанию tutu.ru для экранов приложения.
///
/// Клиент создаётся один раз: он держит дисковый кэш досок и маршрутов,
/// поэтому второй экран не должен заводить свой. Сам клиент добавляет к
/// переданной папке подкаталог `TutuTimetable`, так что здесь передаётся
/// корень `Caches`.
///
/// `search` работает в режиме single-flight: одновременные запросы с
/// одинаковыми `from`/`to`/`day` ждут одну и ту же сетевую задачу.
@MainActor
enum TutuScheduleService {

    // MARK: Configuration

    /// Тумблер «Онлайн-график (tutu.ru)» в настройках; по умолчанию выключен.
    static var isEnabled: Bool {
        migrateLegacyDefaults()
        return UserDefaults.standard.object(forKey: StorageKey.tutuEnabled) as? Bool ?? false
    }

    /// Пояс станций расписания: Москва — эталон сети РЖД.
    static var timeZone: TimeZone {
        TimeZone(identifier: "Europe/Moscow") ?? .current
    }

    /// Старый тумблер РЖД (`online.rzdEnabled`) переезжает в
    /// `online.tutuEnabled` один раз: значение сохраняется, ключ удаляется.
    /// Отсутствие нового ключа считается «ещё не мигрировали».
    static func migrateLegacyDefaults() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: StorageKey.tutuEnabled) == nil,
              let legacy = defaults.object(forKey: StorageKey.rzdEnabledLegacy) as? Bool
        else {
            return
        }
        defaults.set(legacy, forKey: StorageKey.tutuEnabled)
        defaults.removeObject(forKey: StorageKey.rzdEnabledLegacy)
    }

    // MARK: State

    /// Ключ — `from|to|день`; значение живёт, пока запрос не завершился.
    private static var inFlight: [String: Task<TutuSchedule, Error>] = [:]

    private static let client: TutuTimetableClient = TutuTimetableClient(
        cacheDirectory: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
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
    /// уже идущий запрос. `day` участвует только в ключе: доска tutu.ru
    /// отдаёт текущие поезда, кэш клиента живёт 30 минут.
    static func search(from: String, to: String, day: Date) async throws -> TutuSchedule {
        let key = dayKey(from: from, to: to, day: day)
        if let running = inFlight[key] {
            return try await running.value
        }

        let client = self.client
        let task = Task<TutuSchedule, Error>.detached(priority: .userInitiated) {
            try await client.search(from: from, to: to)
        }
        inFlight[key] = task
        defer { inFlight[key] = nil }

        return try await task.value
    }

    // MARK: Trip

    /// Строка расписания → `Trip` приложения: подтягивает страницу маршрута,
    /// при её сбое остаётся пара станций из самой доски. `nil` — собрать рейс
    /// не из чего.
    static func trip(
        from schedule: TutuSchedule,
        train: TutuTrain,
        from: String,
        to: String,
        day: Date
    ) async throws -> Trip? {
        do {
            return try await client.trip(
                train: train,
                from: from,
                to: to,
                day: day,
                timeZone: timeZone
            )
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            return nil
        }
    }

    // MARK: Errors

    /// Понятное пользователю объяснение для любого сбоя расписания.
    static func describe(_ error: Error) -> String {
        if let tutu = error as? TutuError {
            switch tutu {
            case .badURL:
                return String(localized: "Некорректный запрос к расписанию tutu.ru.")
            case .stationNotFound(let name):
                return String(localized: "Станция «\(name)» не найдена на tutu.ru.")
            case .blocked(let code):
                return String(localized: "tutu.ru не отвечает (код \(String(code))).")
            case .badResponse:
                return String(localized: "tutu.ru ответил неожиданно. Попробуйте позже.")
            case .decoding:
                return String(localized: "Не удалось разобрать ответ tutu.ru.")
            case .empty:
                return String(localized: "На эту дату поездов не найдено.")
            case .offline:
                return String(localized: "Нет сети.")
            }
        }

        if let url = error as? URLError {
            switch url.code {
            case .notConnectedToInternet,
                 .networkConnectionLost,
                 .dataNotAllowed,
                 .cannotConnectToHost,
                 .dnsLookupFailed:
                return String(localized: "Нет сети.")
            case .timedOut:
                return String(localized: "tutu.ru не ответил вовремя.")
            default:
                break
            }
        }

        return String(localized: "Не удалось загрузить расписание с tutu.ru.")
    }

    // MARK: Key

    private static func dayKey(from: String, to: String, day: Date) -> String {
        let stamp = dayFormatter.string(from: day)
        return "\(from)|\(to)|\(stamp)"
    }
}
