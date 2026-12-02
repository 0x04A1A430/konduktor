import Foundation
import WidgetKit
import Core

struct KonduktorEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    let runtime: TripRuntime?
}

extension WidgetSnapshot {
    /// Рантайм считается один раз на запись таймлайна, а не в теле вью.
    var runtime: TripRuntime? {
        guard let trip, !trip.stations.isEmpty else { return nil }
        return TripEngine.evaluate(trip: trip, now: now, delay: delay)
    }
}

struct KonduktorProvider: TimelineProvider {

    /// Горизонт расписания виджета.
    private static let horizon: TimeInterval = 8 * 60 * 60
    /// Регулярная сетка обновлений.
    private static let tick: TimeInterval = 15 * 60
    /// Защита от раздувания таймлайна.
    private static let maxEntries = 72

    func placeholder(in context: Context) -> KonduktorEntry {
        Self.demoEntry()
    }

    func getSnapshot(in context: Context, completion: @escaping (KonduktorEntry) -> Void) {
        if context.isPreview {
            completion(Self.demoEntry())
            return
        }
        let now = SystemClock().now
        let snapshot = WidgetStorage.load(now: now)
        completion(KonduktorEntry(date: now, snapshot: snapshot, runtime: snapshot.runtime))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<KonduktorEntry>) -> Void) {
        let now = SystemClock().now
        let stored = WidgetStorage.load(now: now)

        let entries = Self.timelineDates(from: stored, now: now).map { date -> KonduktorEntry in
            let snapshot = WidgetSnapshot(trip: stored.trip, delay: stored.delay, now: date)
            return KonduktorEntry(date: date, snapshot: snapshot, runtime: snapshot.runtime)
        }

        completion(Timeline(entries: entries, policy: .atEnd))
    }

    // MARK: - Demo (placeholder / gallery preview)

    private static func demoEntry() -> KonduktorEntry {
        let now = SystemClock().now
        let base = DemoData.trip016A

        // Сдвигаем демо-рейс так, чтобы он начинался через 25 минут от текущего момента.
        let anchor = base.firstDeparture ?? base.startDate
        let delta = now.addingTimeInterval(25 * 60).timeIntervalSince(anchor)
        let trip = shifted(base, by: delta)

        let snapshot = WidgetSnapshot(
            trip: trip,
            delay: Delay(minutes: 12, recordedAt: now.addingTimeInterval(-60)),
            now: now
        )
        return KonduktorEntry(date: now, snapshot: snapshot, runtime: snapshot.runtime)
    }

    private static func shifted(_ trip: Trip, by delta: TimeInterval) -> Trip {
        var copy = trip
        copy.startDate = trip.startDate.addingTimeInterval(delta)
        copy.stations = trip.stations.map { station in
            var moved = station
            moved.arrival = station.arrival?.addingTimeInterval(delta)
            moved.departure = station.departure?.addingTimeInterval(delta)
            return moved
        }
        return copy
    }

    // MARK: - Timeline dates

    /// now → каждая граница событий (прибытие/отправление со сдвигом отставания,
    /// +2 с после неё, чтобы вью сразу увидело новую фазу) → каждые 15 минут → конец горизонта.
    static func timelineDates(from snapshot: WidgetSnapshot, now: Date) -> [Date] {
        let end = now.addingTimeInterval(horizon)
        var candidates: [Date] = [now, end]

        if let trip = snapshot.trip {
            for event in TripEngine.shiftedEvents(trip: trip, delay: snapshot.delay) {
                for shifted in [event.arrival, event.departure].compactMap({ $0 }) {
                    guard shifted > now, shifted <= end else { continue }
                    candidates.append(shifted)
                    candidates.append(shifted.addingTimeInterval(2))
                }
            }
        }

        var tickDate = now.addingTimeInterval(tick)
        while tickDate < end {
            candidates.append(tickDate)
            tickDate = tickDate.addingTimeInterval(tick)
        }

        // Сортировка + дедупликация с допуском 1 секунда.
        var dates: [Date] = []
        for date in candidates.sorted() {
            if let last = dates.last, date.timeIntervalSince(last) < 1 { continue }
            dates.append(date)
        }

        return Array(dates.prefix(maxEntries))
    }
}
