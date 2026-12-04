//
//  TripActivityAttributes.swift
//  Konduktor — shared between App and Widget extension.
//  Single source of truth for the Live Activity attributes/state.
//
//  Availability note: the app deploys to iOS 16.0, ActivityKit exists on 16.1+,
//  and `ActivityContent` / `activity.update(_:)` are 16.2+. The type itself is
//  16.1, every use site lives inside `if #available(iOS 16.2, *)`.
//

#if canImport(ActivityKit) && !os(watchOS)

import ActivityKit
import Foundation

@available(iOS 16.1, *)
public struct TripActivityAttributes: ActivityAttributes {

    /// Остановка расписания, вшитая в атрибуты активности.
    ///
    /// В блокировке система приложение не будит (пуша нет), поэтому станция,
    /// фаза и полоса считаются виджетом по расписанию и текущему времени, а не
    /// берутся из последнего `ContentState`. Даты здесь — уже со сдвигом на
    /// опоздание: их даёт `TripRuntime.stations`, посчитанный движком.
    ///
    /// Кодирование компактное: короткие ключи и секунды от референсной даты
    /// целым числом (тот же момент, что `Date`, но без дробной части), чтобы
    /// длинный рейс с десятками остановок остался в пределах лимита ActivityKit.
    public struct Stop: Codable, Hashable, Sendable {
        public var name: String
        public var arrival: Date?
        public var departure: Date?
        public var isTechnical: Bool

        public init(
            name: String,
            arrival: Date? = nil,
            departure: Date? = nil,
            isTechnical: Bool = false
        ) {
            self.name = name
            self.arrival = arrival
            self.departure = departure
            self.isTechnical = isTechnical
        }

        private enum CodingKeys: String, CodingKey {
            case name = "n"
            case arrival = "a"
            case departure = "d"
            case isTechnical = "t"
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            name = try container.decode(String.self, forKey: .name)
            arrival = Self.date(from: try container.decodeIfPresent(Int.self, forKey: .arrival))
            departure = Self.date(from: try container.decodeIfPresent(Int.self, forKey: .departure))
            isTechnical = try container.decodeIfPresent(Bool.self, forKey: .isTechnical) ?? false
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(name, forKey: .name)
            try container.encodeIfPresent(Self.seconds(from: arrival), forKey: .arrival)
            try container.encodeIfPresent(Self.seconds(from: departure), forKey: .departure)
            if isTechnical { try container.encode(true, forKey: .isTechnical) }
        }

        fileprivate static func seconds(from date: Date?) -> Int? {
            date.map { Int($0.timeIntervalSinceReferenceDate.rounded()) }
        }

        fileprivate static func date(from seconds: Int?) -> Date? {
            seconds.map { Date(timeIntervalSinceReferenceDate: TimeInterval($0)) }
        }
    }

    public struct ContentState: Codable, Hashable {
        /// Фаза рейса для подписи на экране блокировки: «ДО ПРИБЫТИЯ» /
        /// «СТОЯНКА» / «РЕЙС ЗАВЕРШЁН». Код, а не строка: подпись локализует
        /// вью, а не сервис.
        public enum Phase: String, Codable, Hashable {
            case beforeDeparture
            case inTransit
            case dwelling
            case finished
        }

        /// Станция, к которой едет поезд (или текущая на стоянке).
        public var stationName: String
        /// Время события (прибытие/отправление) с учётом опоздания.
        public var eventDate: Date
        /// Время события по графику, если есть опоздание.
        public var plannedDate: Date?
        /// Момент, после которого данные активности считаются устаревшими
        /// (это `eventDate` события, а не `staleDate` у `ActivityContent`).
        /// Если телефон долго не разблокировали, приложение не успело
        /// переслать следующую станцию — вью показывает «ОБНОВИТЕ ПРИЛОЖЕНИЕ»
        /// и гасит станцию, вместо того чтобы выдавать старую за текущую.
        /// Опциональна: активность старой версии декодируется без неё (nil —
        /// данные никогда не считаются устаревшими).
        public var staleAfter: Date?
        /// Опоздание в минутах, 0 — по графику.
        public var delayMinutes: Int
        /// Прогресс рейса 0...1 на момент сборки контента.
        public var progress: Double
        /// Поезд стоит на станции: полоса показывает стоянку и ползёт назад.
        public var isDwelling: Bool
        /// Остаток стоянки 1 → 0 на момент сборки контента. `nil` — не стоим
        /// или у стоянки нет расписания. Запасное значение: живое вьюха
        /// считает сама по `segmentStart`/`segmentEnd`.
        public var dwellProgress: Double?
        /// Окно, в котором едет полоса: в пути — от прошлого отправления до
        /// следующего прибытия, на стоянке — от прибытия до отправления.
        /// Две даты нужны, чтобы полоса двигалась сама: в блокировке система
        /// не будит приложение, и новое состояние приходит редко.
        public var segmentStart: Date?
        public var segmentEnd: Date?
        /// Подпись фазы: «В пути», «Стоянка», «До отправления», «Рейс завершён».
        public var phaseLabel: String
        /// Фаза кодом. Опциональна: активности, сохранённые прошлой версией
        /// приложения, декодируются без неё (`nil` → «ДО ПРИБЫТИЯ»).
        public var phase: Phase?
        /// Подпись фазы капсом на языке приложения: «ДО ПРИБЫТИЯ» / «TO ARRIVAL».
        /// Опциональна для обратной совместимости со старыми активностями.
        public var caption: String?
        /// Номер поезда для первой строки баннера («016А»). Опционален: старая
        /// активность декодируется без него, и номер просто не рисуется.
        public var trainNumber: String?
        /// Остаток пути в километрах для третьей строки баннера. `nil` — геометрия
        /// маршрута недоступна, расстояние не показываем.
        public var remainingKilometres: Int?

        /// Акцент рейса (`#RRGGBB`, тёмная схема — её и видят экран блокировки
        /// и Dynamic Island). Едет в самом контенте, а не читается из App Group:
        /// переподписанный ipa без entitlement группы не видит, и
        /// `Theme.Color.accent` молча откатывался бы к янтарю.
        /// При декодировании отсутствие ключа = янтарь (см. `init(from:)`).
        public var accentHex: String
        /// Цвет подписи/иконки на акцентной заливке (`onPrimary`), тёмная схема.
        public var onAccentHex: String

        /// Дефолты для активностей, начатых версией без этих ключей: янтарь.
        public static let legacyAccentHex = "#E3B267"
        public static let legacyOnAccentHex = "#241703"

        public init(
            stationName: String,
            eventDate: Date,
            plannedDate: Date?,
            staleAfter: Date? = nil,
            delayMinutes: Int,
            progress: Double,
            isDwelling: Bool = false,
            dwellProgress: Double? = nil,
            segmentStart: Date? = nil,
            segmentEnd: Date? = nil,
            phaseLabel: String,
            phase: Phase? = nil,
            caption: String? = nil,
            trainNumber: String? = nil,
            remainingKilometres: Int? = nil,
            accentHex: String = ContentState.legacyAccentHex,
            onAccentHex: String = ContentState.legacyOnAccentHex
        ) {
            self.stationName = stationName
            self.eventDate = eventDate
            self.plannedDate = plannedDate
            self.staleAfter = staleAfter
            self.delayMinutes = delayMinutes
            self.progress = progress
            self.isDwelling = isDwelling
            self.dwellProgress = dwellProgress
            self.segmentStart = segmentStart
            self.segmentEnd = segmentEnd
            self.phaseLabel = phaseLabel
            self.phase = phase
            self.caption = caption
            self.trainNumber = trainNumber
            self.remainingKilometres = remainingKilometres
            self.accentHex = accentHex
            self.onAccentHex = onAccentHex
        }

        private enum CodingKeys: String, CodingKey {
            case stationName
            case eventDate
            case plannedDate
            case staleAfter
            case delayMinutes
            case progress
            case isDwelling
            case dwellProgress
            case segmentStart
            case segmentEnd
            case phaseLabel
            case phase
            case caption
            case trainNumber
            case remainingKilometres
            case accentHex
            case onAccentHex
        }

        /// Ручное декодирование: активность, записанная прошлой версией, не
        /// содержит цветовых ключей. Она должна расшифроваться и дорисоваться,
        /// а не уронить обновление и не оборвать показ.
        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            stationName = try container.decode(String.self, forKey: .stationName)
            eventDate = try container.decode(Date.self, forKey: .eventDate)
            plannedDate = try container.decodeIfPresent(Date.self, forKey: .plannedDate)
            staleAfter = try container.decodeIfPresent(Date.self, forKey: .staleAfter)
            delayMinutes = try container.decode(Int.self, forKey: .delayMinutes)
            progress = try container.decode(Double.self, forKey: .progress)
            isDwelling = try container.decodeIfPresent(Bool.self, forKey: .isDwelling) ?? false
            dwellProgress = try container.decodeIfPresent(Double.self, forKey: .dwellProgress)
            segmentStart = try container.decodeIfPresent(Date.self, forKey: .segmentStart)
            segmentEnd = try container.decodeIfPresent(Date.self, forKey: .segmentEnd)
            phaseLabel = try container.decode(String.self, forKey: .phaseLabel)
            phase = try container.decodeIfPresent(Phase.self, forKey: .phase)
            caption = try container.decodeIfPresent(String.self, forKey: .caption)
            trainNumber = try container.decodeIfPresent(String.self, forKey: .trainNumber)
            remainingKilometres = try container.decodeIfPresent(Int.self, forKey: .remainingKilometres)
            accentHex = try container.decodeIfPresent(String.self, forKey: .accentHex)
                ?? Self.legacyAccentHex
            onAccentHex = try container.decodeIfPresent(String.self, forKey: .onAccentHex)
                ?? Self.legacyOnAccentHex
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(stationName, forKey: .stationName)
            try container.encode(eventDate, forKey: .eventDate)
            try container.encodeIfPresent(plannedDate, forKey: .plannedDate)
            try container.encodeIfPresent(staleAfter, forKey: .staleAfter)
            try container.encode(delayMinutes, forKey: .delayMinutes)
            try container.encode(progress, forKey: .progress)
            try container.encode(isDwelling, forKey: .isDwelling)
            try container.encodeIfPresent(dwellProgress, forKey: .dwellProgress)
            try container.encodeIfPresent(segmentStart, forKey: .segmentStart)
            try container.encodeIfPresent(segmentEnd, forKey: .segmentEnd)
            try container.encode(phaseLabel, forKey: .phaseLabel)
            try container.encodeIfPresent(phase, forKey: .phase)
            try container.encodeIfPresent(caption, forKey: .caption)
            try container.encodeIfPresent(trainNumber, forKey: .trainNumber)
            try container.encodeIfPresent(remainingKilometres, forKey: .remainingKilometres)
            try container.encode(accentHex, forKey: .accentHex)
            try container.encode(onAccentHex, forKey: .onAccentHex)
        }
    }

    /// Состояние рейса, посчитанное по вшитому расписанию и текущему времени.
    public struct DerivedState: Equatable, Sendable {
        /// Станция подписи: текущая на стоянке, следующая в пути.
        public let stationName: String
        /// Время ближайшего события: отправление на стоянке, прибытие в пути.
        public let eventDate: Date
        public let phase: ContentState.Phase
        /// Доля полосы 0...1 на момент расчёта.
        public let progress: Double
        public let isDwelling: Bool
    }

    public var trainNumber: String
    public var routeTitle: String
    /// Начало рейса по расписанию. Нужно только как якорь расписания; сами
    /// остановки уже несут абсолютные даты.
    public var startDate: Date
    /// Расписание всего рейса, включая технические остановки. Пусто в
    /// активности, начатой прошлой версией приложения, — тогда вью показывает
    /// «ОБНОВИТЕ ПРИЛОЖЕНИЕ».
    public var stops: [Stop]

    public init(trainNumber: String, routeTitle: String, startDate: Date = .distantPast, stops: [Stop] = []) {
        self.trainNumber = trainNumber
        self.routeTitle = routeTitle
        self.startDate = startDate
        self.stops = stops
    }

    private enum CodingKeys: String, CodingKey {
        case trainNumber
        case routeTitle
        case startDate
        case stops
    }

    /// Ручное декодирование: активность прошлой версии не содержит расписания
    /// и должна расшифроваться (`stops` = [] → «ОБНОВИТЕ ПРИЛОЖЕНИЕ»), а не
    /// уронить восстановление активности.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        trainNumber = try container.decode(String.self, forKey: .trainNumber)
        routeTitle = try container.decode(String.self, forKey: .routeTitle)
        startDate = Stop.date(
            from: try container.decodeIfPresent(Int.self, forKey: .startDate)
        ) ?? .distantPast
        stops = try container.decodeIfPresent([Stop].self, forKey: .stops) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(trainNumber, forKey: .trainNumber)
        try container.encode(routeTitle, forKey: .routeTitle)
        try container.encodeIfPresent(Stop.seconds(from: startDate), forKey: .startDate)
        try container.encode(stops, forKey: .stops)
    }

    /// Совпадает ли расписание: активность переиспользуем, когда поезд тот же
    /// и границы остановок не сдвинулись. Сравнивать целиком нельзя —
    /// `ActivityAttributes` не `Equatable`.
    public func matches(_ other: TripActivityAttributes) -> Bool {
        guard trainNumber == other.trainNumber,
              routeTitle == other.routeTitle,
              stops.count == other.stops.count else { return false }
        guard let a = stops.first, let b = other.stops.first,
              let ay = stops.last, let by = other.stops.last else { return true }
        return a.name == b.name && a.arrival == b.arrival && a.departure == b.departure
            && ay.name == by.name && ay.arrival == by.arrival && ay.departure == by.departure
    }

    // MARK: - Derived state

    /// Текущее состояние рейса на момент `date`. `nil` — расписания в
    /// активности нет (её начала прошлая версия приложения).
    ///
    /// Правила повторяют `TripEngine.evaluate`: технические станции не дают
    /// событий для подписи, но их времена участвуют в границах полосы.
    public func derivedState(at date: Date) -> DerivedState? {
        guard !stops.isEmpty else { return nil }

        let arrivals = stops.compactMap(\.arrival)
        let departures = stops.compactMap(\.departure)
        guard let lastEvent = (arrivals + departures).max() else { return nil }

        // Рейс закончился: полоса полная, станция — последняя не-техническая.
        if date >= lastEvent {
            return DerivedState(
                stationName: lastNamedStopName,
                eventDate: lastEvent,
                phase: .finished,
                progress: 1,
                isDwelling: false
            )
        }

        if let firstDeparture = departures.min(),
           date < firstDeparture,
           let next = nextEvent(after: date) {
            return DerivedState(
                stationName: next.stop.name,
                eventDate: next.date,
                phase: .beforeDeparture,
                progress: 0,
                isDwelling: false
            )
        }

        if let index = dwellingIndex(at: date) {
            let stop = stops[index]
            let departure = stop.departure ?? date
            var progress: Double = 0
            if let arrival = stop.arrival, departure > arrival {
                let total = departure.timeIntervalSince(arrival)
                progress = min(max(1 - date.timeIntervalSince(arrival) / total, 0), 1)
            }
            return DerivedState(
                stationName: stop.name,
                eventDate: departure,
                phase: .dwelling,
                progress: progress,
                isDwelling: true
            )
        }

        guard let next = nextEvent(after: date) else {
            return DerivedState(
                stationName: lastNamedStopName,
                eventDate: lastEvent,
                phase: .finished,
                progress: 1,
                isDwelling: false
            )
        }

        // В пути: от последнего отправления до ближайшего прибытия (если
        // прибытия впереди нет — до ближайшего отправления).
        let start = departures.filter { $0 <= date }.max()
        let end = arrivals.filter { $0 > date }.min()
            ?? departures.filter { $0 > date }.min()
            ?? next.date
        var progress: Double = 0
        if let start, end > start {
            progress = min(max(date.timeIntervalSince(start) / end.timeIntervalSince(start), 0), 1)
        }
        return DerivedState(
            stationName: next.stop.name,
            eventDate: next.date,
            phase: .inTransit,
            progress: progress,
            isDwelling: false
        )
    }

    /// Имя последней не-технической остановки — станция на финише.
    private var lastNamedStopName: String {
        stops.last(where: { !$0.isTechnical })?.name ?? routeTitle
    }

    /// Ближайшее событие строго после `date` у не-технических остановок.
    /// При равенстве выигрывает отправление — как в `TripEngine`.
    private func nextEvent(after date: Date) -> (stop: Stop, date: Date)? {
        var best: (stop: Stop, date: Date)?
        for stop in stops where !stop.isTechnical {
            if let arrival = stop.arrival, arrival > date {
                if let current = best {
                    if arrival < current.date { best = (stop, arrival) }
                } else {
                    best = (stop, arrival)
                }
            }
            if let departure = stop.departure, departure > date {
                if let current = best {
                    if departure <= current.date { best = (stop, departure) }
                } else {
                    best = (stop, departure)
                }
            }
        }
        return best
    }

    /// Остановка, на которой поезд стоит прямо сейчас: `date` между её
    /// прибытием и отправлением. Технические станции не считаются.
    private func dwellingIndex(at date: Date) -> Int? {
        for (index, stop) in stops.enumerated() where !stop.isTechnical {
            guard let arrival = stop.arrival, let departure = stop.departure else { continue }
            guard departure > arrival else { continue }
            if date >= arrival && date < departure { return index }
        }
        return nil
    }
}

#endif
