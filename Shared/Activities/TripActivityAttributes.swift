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

    public var trainNumber: String
    public var routeTitle: String

    public init(trainNumber: String, routeTitle: String) {
        self.trainNumber = trainNumber
        self.routeTitle = routeTitle
    }
}

#endif
