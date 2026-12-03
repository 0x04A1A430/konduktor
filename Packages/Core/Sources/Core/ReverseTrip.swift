import Foundation

/// Turning a trip around: the same run in the opposite direction.
///
/// The reversed trip is the original timetable mirrored around the end of the
/// run. The new first departure is the original last event plus `turnaround`,
/// every station keeps its distance to the end of the route (so every leg and
/// every dwell is preserved), and the stations appear in reverse order.
public enum TripReversal {

    /// Time held at the destination before the return run, 30 minutes.
    public static let defaultTurnaround: TimeInterval = 30 * 60

    /// Reverses `trip`.
    ///
    /// Stations come back in reverse order with arrival and departure swapped:
    /// the new arrival at index `i` is the old departure of station
    /// `count - 1 - i`, the new departure is the old arrival. Dates are mirrored
    /// so that
    ///
    ///     new time = (old last event + turnaround) + (old last event − old time)
    ///
    /// which makes the new first departure exactly `old last event + turnaround`
    /// while keeping the run duration and every dwell unchanged.
    ///
    /// The result is normalised the way ``TripBuilder`` builds trips: the first
    /// station has a departure only, the last has an arrival only. The train
    /// number, platform sides, notes, technical flags and coordinates are kept;
    /// the trip and its stations get fresh identifiers.
    ///
    /// An empty trip reverses to an empty trip.
    public static func reversed(_ trip: Trip, turnaround: TimeInterval = 30 * 60) -> Trip {
        guard let lastEvent = lastEvent(of: trip.stations) else {
            return Trip(
                trainNumber: trip.trainNumber,
                startDate: trip.startDate,
                stations: []
            )
        }

        let pivot = lastEvent.addingTimeInterval(turnaround)

        func mirrored(_ date: Date?) -> Date? {
            guard let date else { return nil }
            return pivot.addingTimeInterval(lastEvent.timeIntervalSince(date))
        }

        var stations: [Station] = []
        stations.reserveCapacity(trip.stations.count)
        for source in trip.stations.reversed() {
            stations.append(
                Station(
                    name: source.name,
                    timeZoneID: source.timeZoneID,
                    arrival: mirrored(source.departure),
                    departure: mirrored(source.arrival),
                    platform: source.platform,
                    note: source.note,
                    isTechnical: source.isTechnical,
                    coordinate: source.coordinate
                )
            )
        }

        // First station departs only, last station arrives only.
        stations[0].arrival = nil
        if stations.count > 1 {
            stations[stations.count - 1].departure = nil
        } else if stations[0].departure == nil {
            // A one-station trip still needs a departure to be usable; the
            // source may have carried a departure where the reversal looks for
            // an arrival.
            let source = trip.stations[0]
            stations[0].departure = mirrored(source.departure ?? source.arrival)
        }

        return Trip(
            trainNumber: trip.trainNumber,
            startDate: stations[0].departure ?? pivot,
            stations: stations
        )
    }

    /// `true` when the last event of the trip, delay included, has passed.
    ///
    /// Uses the same shifted timeline as ``TripEngine``, so a delay moves the
    /// finish exactly as it moves the countdown. An empty trip is never
    /// finished.
    public static func isFinished(_ trip: Trip, now: Date, delay: Delay?) -> Bool {
        guard !trip.stations.isEmpty else { return false }
        let events = TripEngine.shiftedEvents(trip: trip, delay: delay)
        let last = events
            .compactMap { [$0.arrival, $0.departure].compactMap { $0 }.max() }
            .max()
        guard let last else { return false }
        return now >= last
    }

    // MARK: - Helpers

    /// Latest arrival or departure across all stations.
    private static func lastEvent(of stations: [Station]) -> Date? {
        var last: Date?
        for station in stations {
            for date in [station.arrival, station.departure] {
                guard let date else { continue }
                if let current = last {
                    last = max(current, date)
                } else {
                    last = date
                }
            }
        }
        return last
    }
}
