import Foundation

/// Событие маршрута после применения задержки.
public struct ShiftedEvent: Hashable, Sendable {
    public let index: Int
    public let arrival: Date?
    public let departure: Date?

    public init(index: Int, arrival: Date?, departure: Date?) {
        self.index = index
        self.arrival = arrival
        self.departure = departure
    }
}

public enum TripEngine {

    // MARK: - Shifted events

    /// Сдвигает только те события, которые произошли не раньше момента фиксации задержки,
    /// затем выравнивает последовательность, чтобы время не шло назад.
    public static func shiftedEvents(trip: Trip, delay: Delay?) -> [ShiftedEvent] {
        var result: [ShiftedEvent] = []
        result.reserveCapacity(trip.stations.count)

        var previous: Date?

        for (index, station) in trip.stations.enumerated() {
            var arrival = shift(station.arrival, delay: delay)

            if let arrivalValue = arrival, let previousValue = previous, arrivalValue < previousValue {
                arrival = previousValue
            }

            var departure = shift(station.departure, delay: delay)
            let floor = arrival ?? previous

            if let departureValue = departure, let floorValue = floor, departureValue < floorValue {
                departure = floorValue
            }

            // Стоянка ноль должна остаться нулевой.
            if let arrivalValue = arrival, let departureValue = departure,
               station.dwellMinutes == 0, departureValue != arrivalValue {
                departure = arrivalValue
            }

            result.append(ShiftedEvent(index: index, arrival: arrival, departure: departure))
            previous = departure ?? arrival ?? previous
        }

        return result
    }

    private static func shift(_ date: Date?, delay: Delay?) -> Date? {
        guard let date else { return nil }
        guard let delay else { return date }
        return delay.applied(to: date)
    }

    // MARK: - Evaluation

    public static func evaluate(trip: Trip, now: Date, delay: Delay?) -> TripRuntime {
        let events = shiftedEvents(trip: trip, delay: delay)

        var stations: [StationRuntime] = []
        stations.reserveCapacity(trip.stations.count)

        for (index, station) in trip.stations.enumerated() {
            let event = events[index]
            let isPassed: Bool
            if let departure = event.departure {
                isPassed = departure <= now
            } else if let arrival = event.arrival {
                isPassed = arrival <= now
            } else {
                isPassed = false
            }
            stations.append(
                StationRuntime(
                    station: station,
                    arrival: event.arrival,
                    departure: event.departure,
                    status: isPassed ? .passed : .upcoming
                )
            )
        }

        let firstDeparture = events.compactMap(\.departure).min() ?? events.compactMap(\.arrival).min()
        let lastEvent = events.compactMap { [$0.arrival, $0.departure].compactMap { $0 }.max() }.max()

        // Фаза
        let phase: TripPhase
        if let lastEvent, now >= lastEvent {
            phase = .finished
        } else if let firstDeparture, now < firstDeparture {
            phase = .beforeDeparture
        } else if let dwellingIndex = dwellingIndex(trip: trip, events: events, now: now) {
            phase = .dwelling(at: dwellingIndex)
        } else {
            let from = departedIndex(events: events, now: now) ?? 0
            phase = .inTransit(from: from)
        }

        // Следующее событие: ближайшее строго после now, отправление выигрывает при равенстве,
        // технические станции не дают событий прибытия.
        var nextEvent: UpcomingEvent?
        for (index, station) in trip.stations.enumerated() {
            guard !station.isTechnical else { continue }
            let event = events[index]
            if let arrival = event.arrival, arrival > now {
                if let current = nextEvent {
                    if arrival < current.date || (arrival == current.date && current.kind == .departure) {
                        nextEvent = UpcomingEvent(kind: .arrival, stationIndex: index, date: arrival)
                    }
                } else {
                    nextEvent = UpcomingEvent(kind: .arrival, stationIndex: index, date: arrival)
                }
            }
            if let departure = event.departure, departure > now {
                if let current = nextEvent {
                    if departure <= current.date {
                        nextEvent = UpcomingEvent(kind: .departure, stationIndex: index, date: departure)
                    }
                } else {
                    nextEvent = UpcomingEvent(kind: .departure, stationIndex: index, date: departure)
                }
            }
        }

        let countdown = nextEvent.map { $0.date.timeIntervalSince(now) }

        // Индексы
        var currentIndex: Int?
        var previousIndex: Int?
        var nextIndex: Int?

        if case let .dwelling(at) = phase {
            currentIndex = at
        } else if case let .inTransit(from) = phase {
            currentIndex = from
        }

        if let currentIndex {
            let passedIndices = trip.stations.indices.filter { $0 < currentIndex }
            previousIndex = passedIndices.last
        } else if case .finished = phase {
            currentIndex = trip.stations.indices.last
            previousIndex = trip.stations.indices.dropLast().last
        }

        if let nextEvent {
            nextIndex = nextEvent.stationIndex
        } else if case let .inTransit(from) = phase, trip.stations.indices.contains(from + 1) {
            nextIndex = from + 1
        }

        // Прогресс между предыдущим отправлением и следующим прибытием.
        let progress = progressValue(trip: trip, events: events, now: now, phase: phase)

        // Статусы: текущая станция помечается .current, если поезд стоит на ней.
        if let currentIndex, trip.stations.indices.contains(currentIndex),
           case .dwelling = phase {
            stations[currentIndex] = StationRuntime(
                station: stations[currentIndex].station,
                arrival: stations[currentIndex].arrival,
                departure: stations[currentIndex].departure,
                status: .current
            )
        }

        return TripRuntime(
            trip: trip,
            now: now,
            delay: delay,
            stations: stations,
            phase: phase,
            nextEvent: nextEvent,
            countdown: countdown,
            progress: progress,
            currentIndex: currentIndex,
            nextIndex: nextIndex,
            previousIndex: previousIndex
        )
    }

    // MARK: - Helpers

    private static func dwellingIndex(trip: Trip, events: [ShiftedEvent], now: Date) -> Int? {
        for (index, station) in trip.stations.enumerated() {
            guard !station.isTechnical else { continue }
            guard let arrival = events[index].arrival, let departure = events[index].departure else { continue }
            guard departure > arrival else { continue }
            if now >= arrival && now < departure {
                return index
            }
        }
        return nil
    }

    private static func departedIndex(events: [ShiftedEvent], now: Date) -> Int? {
        var result: Int?
        for (index, event) in events.enumerated() {
            if let departure = event.departure, departure <= now {
                result = index
            } else if let arrival = event.arrival, arrival <= now, event.departure == nil {
                result = index
            }
        }
        return result
    }

    private static func progressValue(trip: Trip, events: [ShiftedEvent], now: Date, phase: TripPhase) -> Double {
        switch phase {
        case .beforeDeparture:
            return 0
        case .finished:
            return 1
        default:
            break
        }

        var start: Date?
        var end: Date?

        for event in events {
            if let departure = event.departure, departure <= now {
                start = departure
            }
            if start != nil, end == nil, let arrival = event.arrival, arrival > now {
                end = arrival
            }
        }

        if end == nil {
            for event in events {
                if let departure = event.departure, departure > now {
                    end = departure
                    break
                }
            }
        }

        guard let start, let end else { return 0 }
        let total = end.timeIntervalSince(start)
        guard total > 0 else { return 1 }
        let value = now.timeIntervalSince(start) / total
        return min(max(value, 0), 1)
    }
}
