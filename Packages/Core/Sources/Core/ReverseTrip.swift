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

// MARK: - Reverse train lookup

/// Настоящий обратный поезд из офлайн-графика: не зеркало завершённого рейса,
/// а отдельный поезд, чей маршрут идёт в обратную сторону.
///
/// Совпадение — по остановкам без учёта регистра и диакритики: концы маршрута
/// те же (`первая == последняя`, `последняя == первая`), а сами остановки идут
/// в обратном порядке. Настоящий обратный поезд может останавливаться чаще или
/// реже: 047Ж пропускает Милославское, а 047Й — нет, поэтому один список
/// остановок должен вкладываться в другой (точное совпадение — лучший случай).
///
/// Предпочитается поезд с теми же цифрами номера (047Ж → 047Й), но последний
/// вариант — любой обратный поезд из каталога.
public enum ReverseTripResolver {

    /// Шаблон настоящего обратного поезда или `nil`, если в каталоге такого нет.
    public static func reverseTemplate(
        of trip: Trip,
        in templates: [ScheduleTemplate]
    ) -> ScheduleTemplate? {
        let groups = candidateGroups(of: trip, in: templates)
        return (groups.preferred.isEmpty ? groups.others : groups.preferred).first?.template
    }

    /// Рейс настоящего обратного поезда, отправляющийся в ближайший день
    /// после `after`, либо `nil`, если обратного поезда нет или он не ходит
    /// в ближайшие 0…7 дней.
    public static func reverseTrip(
        of trip: Trip,
        after: Date,
        templates: [ScheduleTemplate],
        timeZone: TimeZone
    ) -> Trip? {
        let groups = candidateGroups(of: trip, in: templates)
        let candidates = groups.preferred.isEmpty ? groups.others : groups.preferred
        guard !candidates.isEmpty else { return nil }

        var best: (departure: Date, template: ScheduleTemplate)?
        for candidate in candidates {
            guard let departure = nextDeparture(
                of: candidate.template,
                after: after,
                timeZone: timeZone
            ) else { continue }
            if let best, best.departure <= departure { continue }
            best = (departure, candidate.template)
        }

        guard let best else { return nil }
        return TripBuilder.makeTrip(template: best.template, departure: best.departure)
    }

    // MARK: Candidates

    private struct Candidate {
        let template: ScheduleTemplate
        /// 0 — остановки совпадают точно, 1 — в обратном поезде есть лишние
        /// остановки, 2 — в обратном поезде не хватает остановок.
        let quality: Int
    }

    private static func candidateGroups(
        of trip: Trip,
        in templates: [ScheduleTemplate]
    ) -> (preferred: [Candidate], others: [Candidate]) {
        // Имена остановок в обратном порядке: первая обратного поезда —
        // последняя завершённого.
        let reversed = trip.stations.reversed().map { folded($0.name) }
        guard !reversed.isEmpty, !reversed.contains(where: { $0.isEmpty }) else {
            return ([], [])
        }

        var preferred: [Candidate] = []
        var others: [Candidate] = []
        for template in templates {
            let names = template.stops.map { folded($0.name) }
            guard let quality = reversalQuality(reversed, names) else { continue }
            let candidate = Candidate(template: template, quality: quality)
            if shareDigits(trip.trainNumber, template.trainNumber) {
                preferred.append(candidate)
            } else {
                others.append(candidate)
            }
        }

        return (ordered(preferred), ordered(others))
    }

    private static func ordered(_ candidates: [Candidate]) -> [Candidate] {
        candidates.sorted { lhs, rhs in
            if lhs.quality != rhs.quality { return lhs.quality < rhs.quality }
            if lhs.template.departureMinutes != rhs.template.departureMinutes {
                return lhs.template.departureMinutes < rhs.template.departureMinutes
            }
            return lhs.template.trainNumber < rhs.template.trainNumber
        }
    }

    /// `nil` — не обратный маршрут; иначе качество совпадения 0…2.
    private static func reversalQuality(
        _ reversed: [String],
        _ template: [String]
    ) -> Int? {
        guard
            !template.isEmpty,
            reversed.first == template.first,
            reversed.last == template.last
        else { return nil }

        if reversed.count == template.count {
            return reversed == template ? 0 : nil
        }
        if reversed.count < template.count {
            return isSubsequence(reversed, of: template) ? 1 : nil
        }
        return isSubsequence(template, of: reversed) ? 2 : nil
    }

    private static func isSubsequence(_ needle: [String], of haystack: [String]) -> Bool {
        guard !needle.isEmpty else { return false }
        var index = 0
        for name in haystack {
            if needle[index] == name { index += 1 }
            if index == needle.count { return true }
        }
        return false
    }

    // MARK: Departure

    /// Ближайшее отправление шаблона строго после `after`: его время суток
    /// (`departureMinutes`) в зоне первой остановки, дни 0…7 от `after`.
    private static func nextDeparture(
        of template: ScheduleTemplate,
        after: Date,
        timeZone: TimeZone
    ) -> Date? {
        guard let first = template.stops.first else { return nil }
        let firstZone = TimeZone(identifier: first.timeZoneID)
            ?? TimeZone(secondsFromGMT: 0)
            ?? .current
        let minutes = min(1439, max(0, template.departureMinutes))

        var dayCalendar = Calendar(identifier: .gregorian)
        dayCalendar.timeZone = timeZone
        dayCalendar.locale = Locale(identifier: "en_US_POSIX")

        var zoneCalendar = Calendar(identifier: .gregorian)
        zoneCalendar.timeZone = firstZone
        zoneCalendar.locale = Locale(identifier: "en_US_POSIX")

        for offset in 0...7 {
            guard let day = dayCalendar.date(byAdding: .day, value: offset, to: after) else {
                continue
            }
            var components = dayCalendar.dateComponents([.year, .month, .day], from: day)
            components.hour = minutes / 60
            components.minute = minutes % 60
            components.second = 0
            guard let departure = zoneCalendar.date(from: components) else { continue }
            if departure > after { return departure }
        }
        return nil
    }

    // MARK: Helpers

    private static func digits(of number: String) -> String {
        String(number.filter { $0.isNumber })
    }

    /// «047Ж» и «47Й» делят цифры 47.
    private static func shareDigits(_ lhs: String, _ rhs: String) -> Bool {
        let left = digits(of: lhs)
        let right = digits(of: rhs)
        guard !left.isEmpty, !right.isEmpty else { return false }
        return Int(left) == Int(right)
    }

    private static func folded(_ text: String) -> String {
        text
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
