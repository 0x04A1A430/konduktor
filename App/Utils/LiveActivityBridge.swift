//
//  LiveActivityBridge.swift
//  Konduktor — thin, non-throwing facade the store/UI calls after state changes.
//
//  Integration: `TripStore.refresh()` (and `endTrip()`, `setDelay(_:)`) should call
//  `LiveActivityBridge.sync(runtime: runtime, delayMinutes: delayMinutes)`.
//

import Foundation
import Core

struct LiveActivityBridge {

    /// Синхронизирует Live Activity с текущим рантаймом.
    /// - `runtime == nil` (рейса нет) — активность закрывается.
    /// - завершённый рейс — активность закрывается.
    /// - активный рейс — старт или обновление (не чаще одного раза в 30 с).
    @MainActor
    static func sync(runtime: TripRuntime?, delayMinutes: Int) {
        #if canImport(ActivityKit) && !os(watchOS)
        let service = LiveActivityService.shared
        guard let runtime else {
            service.end()
            return
        }
        service.startOrUpdate(runtime: runtime, delayMinutes: delayMinutes)
        #endif
    }
}
