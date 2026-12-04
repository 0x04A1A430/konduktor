import Foundation

// MARK: - Candidate

/// Один планируемый баннер: стабильный идентификатор запроса и абсолютное время
/// срабатывания. Идентификатор уникален внутри рейса, поэтому повторное
/// планирование того же события не создаёт дубль в очереди.
public struct NotificationCandidate: Hashable, Sendable {
    public let id: String
    public let fireDate: Date

    public init(id: String, fireDate: Date) {
        self.id = id
        self.fireDate = fireDate
    }
}

// MARK: - Plan

/// Что должно остаться в очереди после применения плана.
public struct NotificationPlan: Equatable, Sendable {
    /// Батч: только будущие события, хронологически, не больше `cap`.
    public let events: [NotificationCandidate]
    /// `true` — всё оставшееся в рейсе уже в батче, добирать нечего.
    public let isComplete: Bool
    /// Момент, когда батч перестаёт быть «cap ближайших событий» и его надо
    /// пересобрать. `nil` при `isComplete`. iOS сам очередь не добирает —
    /// это чистое «когда» для таймера приложения.
    public let refreshAt: Date?

    public init(events: [NotificationCandidate], isComplete: Bool, refreshAt: Date?) {
        self.events = events
        self.isComplete = isComplete
        self.refreshAt = refreshAt
    }

    public static let empty = NotificationPlan(events: [], isComplete: true, refreshAt: nil)
}

// MARK: - Planner

/// Чистый планировщик очереди уведомлений. Никаких `Date()` и I/O: время
/// приходит параметром, поэтому результат детерминирован.
public enum NotificationPlanner {

    /// Делит события на «сейчас в очередь» и «остальное».
    ///
    /// - `candidates`: все события рейса (прошлые и будущие, в любом порядке).
    /// - `now`: текущий момент.
    /// - `cap`: лимит ожидающих запросов (у iOS 64, у нас 12).
    /// - `minimumLead`: события ближе этого окна не планируются —
    ///   `UNTimeIntervalNotificationTrigger` требует положительный интервал.
    ///
    /// Правила: батч — ближайшие `cap` будущих событий по возрастанию даты;
    /// при равных датах порядок задаёт `id` (детерминизм). `refreshAt` — дата
    /// первого события батча, потому что сразу после его срабатывания окно уже
    /// не покрывает ближайшие `cap` событий.
    public static func plan(
        candidates: [NotificationCandidate],
        now: Date,
        cap: Int,
        minimumLead: TimeInterval = 1
    ) -> NotificationPlan {
        let upcoming = futureCandidates(candidates: candidates, now: now, minimumLead: minimumLead)

        let limit = max(0, cap)
        let batch = Array(upcoming.prefix(limit))

        guard upcoming.count > limit else {
            return NotificationPlan(events: batch, isComplete: true, refreshAt: nil)
        }

        return NotificationPlan(
            events: batch,
            isComplete: false,
            refreshAt: batch.first?.fireDate
        )
    }

    /// Сколько событий осталось за пределами батча.
    public static func remaining(
        candidates: [NotificationCandidate],
        plan: NotificationPlan,
        now: Date,
        minimumLead: TimeInterval = 1
    ) -> Int {
        let future = futureCandidates(candidates: candidates, now: now, minimumLead: minimumLead).count
        return max(0, future - plan.events.count)
    }

    /// Будущие события, по одному на `id`, хронологически.
    /// Одинаковые `id` с разными датами схлопываются в ближайшую: очередь
    /// адресуется идентификатором, и два запроса с ним же были бы дублем.
    private static func futureCandidates(
        candidates: [NotificationCandidate],
        now: Date,
        minimumLead: TimeInterval
    ) -> [NotificationCandidate] {
        let threshold = now.addingTimeInterval(minimumLead)
        var earliest: [String: NotificationCandidate] = [:]
        earliest.reserveCapacity(candidates.count)

        for candidate in candidates where candidate.fireDate > threshold {
            if let existing = earliest[candidate.id] {
                if candidate.fireDate < existing.fireDate {
                    earliest[candidate.id] = candidate
                }
            } else {
                earliest[candidate.id] = candidate
            }
        }

        return earliest.values.sorted {
            if $0.fireDate != $1.fireDate {
                return $0.fireDate < $1.fireDate
            }
            return $0.id < $1.id
        }
    }
}
