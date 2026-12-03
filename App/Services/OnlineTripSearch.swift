import Combine
import Core
import Foundation

// MARK: - OnlineTripSearch

/// Живой поиск поездов по API Яндекс Расписания для экрана «Новый рейс».
///
/// Один запрос в полёте: новый вызов отменяет прошлый и ждёт 0.4 с, чтобы не
/// дёргать API на каждую букву. Сеть не блокирует UI — результат приходит в
/// `state` на главном потоке. Выключенный тумблер или пустой ключ дают `.idle`
/// без единого сетевого запроса.
@MainActor
final class OnlineTripSearch: ObservableObject {

    // MARK: State

    enum State: Equatable {
        case idle
        case loading
        case segments([YandexRaspSegment])
        case failed(String)
    }

    // MARK: Published

    @Published private(set) var state: State = .idle

    // MARK: Private

    private let delay: UInt64
    private var task: Task<Void, Never>?

    /// `delay` — пауза после последней правки запроса, по умолчанию 0.4 с.
    init(delay: UInt64 = 400_000_000) {
        self.delay = delay
    }

    deinit {
        task?.cancel()
    }

    // MARK: Search

    /// Запускает поиск и сразу возвращает состояние: `.loading`, если запрос
    /// принят, иначе `.idle`. Повторный вызов отменяет предыдущий запрос.
    @discardableResult
    func search(from: String, to: String, date: Date) -> State {
        cancel()

        let origin = from.trimmingCharacters(in: .whitespacesAndNewlines)
        let destination = to.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let client = OnlineScheduleSettings.client,
              !origin.isEmpty,
              !destination.isEmpty
        else {
            state = .idle
            return state
        }

        state = .loading
        let delay = self.delay

        task = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: delay)
            } catch {
                return
            }
            guard !Task.isCancelled else { return }

            do {
                let segments = try await client.search(from: origin, to: destination, date: date)
                guard !Task.isCancelled else { return }
                self?.state = .segments(segments)
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled else { return }
                self?.state = .failed(OnlineTripSearch.message(for: error))
            }
        }

        return state
    }

    /// Сброс без запроса: маршрут очищен или онлайн выключен.
    func reset() {
        cancel()
        state = .idle
    }

    // MARK: Private

    private func cancel() {
        task?.cancel()
        task = nil
    }

    /// Ошибка клиента → короткая причина для строки блока.
    private static func message(for error: Error) -> String {
        if let raspError = error as? YandexRaspError {
            switch raspError {
            case .missingKey: return "Сначала введите ключ API."
            case .badURL: return "Неверный адрес сервиса."
            case .unauthorized: return "Неверный ключ — проверьте его на yandex.ru/dev/rasp."
            case .rateLimited: return "Лимит запросов — попробуйте позже."
            case .badResponse: return "Не удалось загрузить расписание."
            case .decoding: return "Не удалось прочитать ответ сервера."
            case .empty: return "Поездов не нашлось."
            }
        }
        if error is URLError {
            return "Нет сети — проверьте подключение."
        }
        return "Не удалось загрузить расписание."
    }
}
