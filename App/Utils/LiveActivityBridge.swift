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

    /// Перекрашивает уже показанную Live Activity после смены палитры акцента.
    ///
    /// Синхронизирует тот же рантайм, что последним пришёл в `sync` (сервис
    /// держит его у себя), пересобирает контент и отправляет его в активность —
    /// баннер на экране блокировки и Dynamic Island перерисуются и прочитают
    /// актуальный акцент из App Group. 30-секундный троттлинг не применяется.
    /// Ничего не делает, если активности нет; ошибки не пробрасываются.
    /// Снимает активность немедленно — переключатель в настройках должен
    /// срабатывать сразу, а не ждать следующего события рейса.
    @MainActor
    static func end() {
        #if canImport(ActivityKit) && !os(watchOS)
        LiveActivityService.shared.end()
        #endif
    }

    @MainActor
    static func refreshAppearance() {
        #if canImport(ActivityKit) && !os(watchOS)
        LiveActivityService.shared.refreshAppearance()
        #endif
    }
}
