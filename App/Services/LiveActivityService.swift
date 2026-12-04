//
//  LiveActivityService.swift
//  Konduktor — Live Activity (Dynamic Island / lock screen) control.
//
//  Deployment target is iOS 16.0, so EVERY ActivityKit call is behind
//  `#available(iOS 16.2, *)`. Nothing here throws to the caller: failures are
//  logged and swallowed.
//

#if canImport(ActivityKit) && !os(watchOS)

import Foundation
import ActivityKit
import os
import Core

@MainActor
final class LiveActivityService {

    static let shared = LiveActivityService()

    /// Минимальный интервал между обновлениями (одно обновление на 30 с).
    /// Редкие обновления: система перерисовывает активность на каждый вызов и не
    /// даёт экрану гаснуть. Между событиями хватает одного раза в пять минут.
    private let minimumUpdateInterval: TimeInterval = 300

    /// Отметка последнего обновления. Считается по `runtime.now` (инжектированные
    /// часы), чтобы не обращаться к `Date()` вне `SystemClock`.
    private var lastUpdate: Date?
    /// Станция+событие последнего обновления: пока они не сменились, активность не трогаем.
    private var lastEventKey: String?
    /// Время последнего пересоздания активности: end+request даёт видимую
    /// вспышку баннера на экране блокировки, поэтому не чаще раза в минуту.
    private var lastRestart: Date?

    /// Последний рантайм, о котором знает сервис. Нужен, чтобы перекрасить
    /// активность после смены акцента: `AccentObserver` не держит `TripStore`,
    /// а контент надо пересобрать заново. Обновляется при каждом `startOrUpdate`
    /// (даже если само обновление отсекло троттлингом).
    private var lastRuntime: TripRuntime?
    private var lastDelayMinutes: Int = 0

    /// Single-flight для перекраски: второй вызов, пока первый не завершился,
    /// игнорируется.
    private var isRefreshingAppearance = false

    private let logger = Logger(subsystem: "ru.journey.app", category: "LiveActivity")

    private init() {}

    // MARK: - Public

    /// Запускает или обновляет Live Activity по текущему состоянию рейса.
    /// Вызывать, когда рейс активен; при завершённом/пустом рейсе активность закрывается.
    func startOrUpdate(runtime: TripRuntime, delayMinutes: Int) {
        // Пользователь может выключить Live Activity и остров целиком:
        // тогда активность не создаём и уже показанную снимаем.
        guard UserDefaults.standard.object(forKey: StorageKey.liveActivityEnabled) as? Bool ?? true else {
            end()
            return
        }

        guard #available(iOS 16.2, *) else { return }
        guard runtime.hasActiveTrip, runtime.phase != .finished else {
            end()
            return
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            logger.debug("Live Activities disabled — nothing to start")
            end()
            return
        }
        lastRuntime = runtime
        lastDelayMinutes = delayMinutes
        let eventKey = "//\(runtime.currentStation?.name ?? runtime.nextStation?.name ?? "")|\(runtime.nextEvent?.date.timeIntervalSinceReferenceDate ?? 0)"
        if eventKey == lastEventKey,
           let lastUpdate,
           runtime.now.timeIntervalSince(lastUpdate) < minimumUpdateInterval {
            return
        }
        lastEventKey = eventKey
        lastUpdate = runtime.now

        let attributes = TripActivityAttributes(
            trainNumber: runtime.trip.trainNumber,
            routeTitle: runtime.trip.routeTitle,
            startDate: runtime.trip.startDate,
            stops: Self.stops(for: runtime)
        )
        let state = Self.contentState(runtime: runtime, delayMinutes: delayMinutes)
        let staleDate = state.eventDate

        Task {
            await self.apply(attributes: attributes, state: state, staleDate: staleDate)
        }
    }

    /// Перекрашивает уже показанную активность после смены палитры акцента.
    ///
    /// Цвета едут в `ContentState` (см. `contentState`), а не читаются вьюхой
    /// из App Group: у переподписанной сборки entitlement группы нет, и
    /// `Theme.Color.accent` там откатывается к янтарю. ActivityKit сам вьюху
    /// не перерисовывает, поэтому отправляем новое содержимое с актуальными
    /// HEX — баннер на экране блокировки и Dynamic Island перерисуются.
    /// Троттлинг `minimumUpdateInterval` здесь намеренно не применяется:
    /// перекраска — реакция на действие пользователя, а не тик.
    func refreshAppearance() {
        guard #available(iOS 16.2, *) else { return }
        guard !isRefreshingAppearance else { return }
        guard let runtime = lastRuntime,
              runtime.hasActiveTrip,
              runtime.phase != .finished,
              !Activity<TripActivityAttributes>.activities.isEmpty else {
            return
        }

        isRefreshingAppearance = true
        let state = Self.contentState(runtime: runtime, delayMinutes: lastDelayMinutes)
        let staleDate = state.eventDate

        Task {
            defer { self.isRefreshingAppearance = false }
            await self.repaint(state: state, staleDate: staleDate)
        }
    }

    /// Закрывает все активности рейса, оставляя финальное состояние на экране до
    /// немедленного снятия (`.immediate`).
    func end() {
        lastUpdate = nil
        lastRuntime = nil
        lastDelayMinutes = 0
        guard #available(iOS 16.2, *) else { return }
        let activities = Activity<TripActivityAttributes>.activities
        guard !activities.isEmpty else { return }

        Task {
            for activity in activities {
                let content = ActivityContent(state: activity.content.state, staleDate: nil)
                await activity.end(content, dismissalPolicy: .immediate)
            }
        }
    }


    // MARK: - Apply

    @available(iOS 16.2, *)
    private func apply(
        attributes: TripActivityAttributes,
        state: TripActivityAttributes.ContentState,
        staleDate: Date
    ) async {
        let content = ActivityContent(state: state, staleDate: staleDate)
        let existing = Activity<TripActivityAttributes>.activities

        guard let current = existing.first else {
            requestNew(attributes: attributes, content: content)
            return
        }

        for extra in existing.dropFirst() {
            await extra.end(nil, dismissalPolicy: .immediate)
        }

        if current.attributes.matches(attributes) {
            await current.update(content)
        } else {
            // Атрибуты неизменяемы, а расписание и поезд могли поменяться
            // (опоздание сдвигает все остановки). Тогда старую активность
            // снимаем и просим новую — иначе виджет считал бы фазы по
            // устаревшему расписанию.
            let now = Date()
            let canRestart = lastRestart.map { now.timeIntervalSince($0) > 60 } ?? true
            guard canRestart else { return }
            lastRestart = now
            await current.end(nil, dismissalPolicy: .immediate)
            requestNew(attributes: attributes, content: content)
        }
    }

    /// Отправляет свежее содержимое уже показанной активности, не трогая
    /// её атрибуты и троттлинг. Ошибок не бросает — молча выходим.
    @available(iOS 16.2, *)
    private func repaint(
        state: TripActivityAttributes.ContentState,
        staleDate: Date
    ) async {
        let content = ActivityContent(state: state, staleDate: staleDate)
        let activities = Activity<TripActivityAttributes>.activities
        guard !activities.isEmpty else { return }

        for activity in activities {
            await activity.update(content)
        }
    }

    @available(iOS 16.2, *)
    private func requestNew(
        attributes: TripActivityAttributes,
        content: ActivityContent<TripActivityAttributes.ContentState>
    ) {
        do {
            _ = try Activity<TripActivityAttributes>.request(
                attributes: attributes,
                content: content,
                pushType: nil
            )
        } catch {
            logger.error("Live Activity request failed: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: - State mapping

    @available(iOS 16.2, *)
    private static func contentState(
        runtime: TripRuntime,
        delayMinutes: Int
    ) -> TripActivityAttributes.ContentState {
        let eventDate = runtime.nextEvent?.date ?? runtime.now
        let stationName = stationName(for: runtime)

        var plannedDate: Date?
        if delayMinutes != 0, runtime.delay != nil {
            plannedDate = eventDate.addingTimeInterval(-Double(delayMinutes) * 60)
        }

        // Акцент читается здесь — на каждом стейте, включая перекраску:
        // `refreshAppearance` пересобирает контент тем же путём и потому
        // всегда берёт текущую палитру.
        let accent = Theme.AccentChoice.current
        let progress = min(max(runtime.progress, 0), 1)
        let segment = progressSegment(for: runtime)
        let dwelling = isDwelling(runtime.phase)

        return TripActivityAttributes.ContentState(
            stationName: stationName,
            eventDate: eventDate,
            plannedDate: plannedDate,
            // Данные устаревают ровно в момент события: если к этому времени
            // приложение не прислало следующую станцию, старый баннер не должен
            // выглядеть текущим.
            staleAfter: eventDate,
            delayMinutes: delayMinutes,
            progress: progress,
            isDwelling: dwelling,
            dwellProgress: dwelling ? dwellProgress(for: runtime) : nil,
            segmentStart: segment?.start,
            segmentEnd: segment?.end,
            phaseLabel: phaseLabel(for: runtime.phase),
            phase: phase(for: runtime.phase),
            caption: caption(for: runtime.phase),
            trainNumber: runtime.trip.trainNumber,
            remainingKilometres: remainingKilometres(progress: progress),
            accentHex: accent.colorHex,
            onAccentHex: accent.onColorHex
        )
    }

    /// Расписание рейса для атрибутов активности. Даты берутся у
    /// `runtime.stations`: движок уже сдвинул их на опоздание, и виджету не надо
    /// ничего пересчитывать. Расписание неизменяемо, поэтому едет в атрибутах,
    /// а не в `ContentState`, который обновляется каждые 30 с.
    @available(iOS 16.1, *)
    private static func stops(for runtime: TripRuntime) -> [TripActivityAttributes.Stop] {
        runtime.stations.map { station in
            TripActivityAttributes.Stop(
                name: station.station.name,
                arrival: station.arrival,
                departure: station.departure,
                isTechnical: station.station.isTechnical
            )
        }
    }

    /// Поезд стоит на станции.
    private static func isDwelling(_ phase: TripPhase) -> Bool {
        if case .dwelling = phase { return true }
        return false
    }

    /// Окно, в котором движется полоса прогресса. В пути — те же границы, что у
    /// `progressValue` в движке: от последнего отправления до следующего
    /// прибытия (если прибытия впереди нет — до следующего отправления). На
    /// стоянке — от прибытия до отправления: полоса тогда идёт назад.
    /// Даты уезжают в контент, чтобы вьюха двигала полосу сама: в блокировке
    /// система приложение не будит, новых состояний подолгу нет.
    @available(iOS 16.2, *)
    private static func progressSegment(
        for runtime: TripRuntime
    ) -> (start: Date, end: Date)? {
        if case let .dwelling(at) = runtime.phase,
           runtime.stations.indices.contains(at),
           let arrival = runtime.stations[at].arrival,
           let departure = runtime.stations[at].departure,
           departure > arrival {
            return (arrival, departure)
        }

        var start: Date?
        var end: Date?
        for station in runtime.stations {
            if let departure = station.departure, departure <= runtime.now {
                start = departure
            }
            if start != nil, end == nil, let arrival = station.arrival, arrival > runtime.now {
                end = arrival
            }
        }
        if end == nil {
            end = runtime.stations.compactMap(\.departure).first { $0 > runtime.now }
        }

        if let start, let end, end > start { return (start, end) }

        // Страховка: полоса обязана двигаться, даже если в расписании нет
        // соседних дат (например, у рейса осталась одна станция). Тогда окно —
        // весь рейс: от первого отправления до последнего прибытия.
        let departures = runtime.stations.compactMap(\.departure)
        let arrivals = runtime.stations.compactMap(\.arrival)
        guard let first = departures.first,
              let last = arrivals.last ?? departures.last,
              last > first else { return nil }
        return (first, last)
    }

    /// Остаток стоянки 1 → 0: сколько запланированной стоянки ещё впереди.
    /// `nil` — стоим без расписания (прибытие = отправление).
    @available(iOS 16.2, *)
    private static func dwellProgress(for runtime: TripRuntime) -> Double? {
        guard case let .dwelling(at) = runtime.phase,
              runtime.stations.indices.contains(at),
              let arrival = runtime.stations[at].arrival,
              let departure = runtime.stations[at].departure,
              departure > arrival else { return nil }
        let total = departure.timeIntervalSince(arrival)
        let elapsed = runtime.now.timeIntervalSince(arrival)
        return min(max(1 - elapsed / total, 0), 1)
    }

    /// Остаток пути в километрах: полная длина линии маршрута × (1 − прогресс).
    /// Геометрия берётся у общего `RouteGeometryLoader` (та же линия, что на
    /// карте). Пока линия не загружена или прогресс неизвестен — `nil`, и
    /// баннер просто не рисует километры.
    @available(iOS 16.2, *)
    private static func remainingKilometres(progress: Double) -> Int? {
        guard let points = RouteGeometryLoader.shared.path?.points,
              points.count >= 2 else { return nil }
        let total = RouteGeometry.totalKilometres(points)
        guard total > 0 else { return nil }
        return Int((total * (1 - progress)).rounded())
    }

    @available(iOS 16.2, *)
    private static func stationName(for runtime: TripRuntime) -> String {
        if let index = runtime.nextEvent?.stationIndex,
           runtime.trip.stations.indices.contains(index) {
            return runtime.trip.stations[index].name
        }
        if let next = runtime.nextStation {
            return next.name
        }
        if let current = runtime.currentStation {
            return current.name
        }
        return runtime.trip.routeTitle
    }

    @available(iOS 16.2, *)
    private static func phase(for tripPhase: TripPhase) -> TripActivityAttributes.ContentState.Phase {
        switch tripPhase {
        case .beforeDeparture:
            return .beforeDeparture
        case .inTransit:
            return .inTransit
        case .dwelling:
            return .dwelling
        case .finished:
            return .finished
        }
    }

    /// Язык приложения: выбранный в настройках, иначе системный.
    private static var isRussian: Bool {
        switch UserDefaults.standard.string(forKey: StorageKey.language) ?? AppLanguage.system.rawValue {
        case AppLanguage.ru.rawValue: return true
        case AppLanguage.en.rawValue: return false
        default: return Locale.preferredLanguages.first?.hasPrefix("ru") ?? true
        }
    }

    private static func phaseLabel(for phase: TripPhase) -> String {
        switch (phase, isRussian) {
        case (.beforeDeparture, true): return "До отправления"
        case (.inTransit, true): return "В пути"
        case (.dwelling, true): return "Стоянка"
        case (.finished, true): return "Рейс завершён"
        case (.beforeDeparture, false): return "Before departure"
        case (.inTransit, false): return "En route"
        case (.dwelling, false): return "Stop"
        case (.finished, false): return "Trip finished"
        }
    }

    /// Подпись капсом для экрана блокировки и острова.
    private static func caption(for phase: TripPhase) -> String {
        switch (phase, isRussian) {
        case (.beforeDeparture, true): return "ДО ОТПРАВЛЕНИЯ"
        case (.inTransit, true): return "ДО ПРИБЫТИЯ"
        case (.dwelling, true): return "СТОЯНКА"
        case (.finished, true): return "РЕЙС ЗАВЕРШЁН"
        case (.beforeDeparture, false): return "TO DEPARTURE"
        case (.inTransit, false): return "TO ARRIVAL"
        case (.dwelling, false): return "STOP"
        case (.finished, false): return "TRIP FINISHED"
        }
    }
}

#endif
