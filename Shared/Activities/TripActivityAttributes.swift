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
        /// Опоздание в минутах, 0 — по графику.
        public var delayMinutes: Int
        /// Прогресс рейса 0...1.
        public var progress: Double
        /// Подпись фазы: «В пути», «Стоянка», «До отправления», «Рейс завершён».
        public var phaseLabel: String
        /// Фаза кодом. Опциональна: активности, сохранённые прошлой версией
        /// приложения, декодируются без неё (`nil` → «ДО ПРИБЫТИЯ»).
        public var phase: Phase?
        /// Подпись фазы капсом на языке приложения: «ДО ПРИБЫТИЯ» / «TO ARRIVAL».
        /// Опциональна для обратной совместимости со старыми активностями.
        public var caption: String?

        public init(
            stationName: String,
            eventDate: Date,
            plannedDate: Date?,
            delayMinutes: Int,
            progress: Double,
            phaseLabel: String,
            phase: Phase? = nil,
            caption: String? = nil
        ) {
            self.stationName = stationName
            self.eventDate = eventDate
            self.plannedDate = plannedDate
            self.delayMinutes = delayMinutes
            self.progress = progress
            self.phaseLabel = phaseLabel
            self.phase = phase
            self.caption = caption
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
