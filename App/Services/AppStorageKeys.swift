import Foundation

/// Every `@AppStorage` / `UserDefaults` key used by the app.
enum StorageKey {
    // MARK: Notifications

    static let leadArrival = "notif.arrival"
    static let leadDeparture = "notif.departure"

    /// Master switch for the notification block on the settings screen.
    static let notificationsEnabled = "notif.enabled"
    /// Notification sound / tactile feedback.
    static let notifSound = "notif.sound"
    static let notifHaptics = "notif.haptics"

    /// Персональные тумблеры видов уведомлений: до первого касания действует
    /// вид-дефолт из `NotificationKind.isEnabledByDefault` (прибытие/отправление/
    /// задержка — вкл; старт/финиш — выкл).
    static let notifArrivalEnabled = "notif.arrivalEnabled"
    static let notifDepartureEnabled = "notif.departureEnabled"
    static let notifDelayEnabled = "notif.delayEnabled"
    static let notifStartEnabled = "notif.startEnabled"
    static let notifFinishEnabled = "notif.finishEnabled"

    /// Флаг «Напомнить на этой станции» со StationSheet: `reminder.<stationUUID>`.
    static func stationReminderFlag(_ stationID: UUID) -> String {
        "reminder.\(stationID.uuidString)"
    }

    /// Задержка, запрошенная кнопкой «Задержка +5» на шторке (минуты).
    static let pendingDelayDelta = "pendingDelayDelta"

    // MARK: Display

    static let showSeconds = "display.showSeconds"
    static let showDepartureTime = "display.showDepartureTime"

    /// Режим показа времени (`TimeMode.rawValue`): по Москве / по местному / адаптивно.
    static let timeMode = "display.timeMode"

    /// Крупный таймер в герое (false → компактный).
    static let bigTimer = "display.bigTimer"
    /// Дополнительный тумблер Reduce Motion поверх системного.
    static let reduceAnimations = "display.reduceAnimations"
    /// 24-часовой формат времени.
    static let use24h = "display.use24h"

    /// Оформление: system / light / dark (`Theme.Appearance.rawValue`).
    static let appearance = "display.appearance"
    /// Палитра акцента (`Theme.AccentChoice.rawValue`, по умолчанию `amber`).
    /// Дублируется в `SharedDefaultsKey.accentColor` для Shared/Widget-кода.
    static let accentColor = "display.accent"
    /// HEX пользовательского акцента (`#RRGGBB`, по умолчанию янтарь).
    /// Читается только при `accentColor == "custom"`; дублируется в
    /// `SharedDefaultsKey.accentCustom`. Писать лучше через
    /// `Theme.AccentChoice.customHex` — он синхронизирует App Group.
    static let accentCustom = "display.accentCustom"
    /// Liquid glass (iOS 26+), по умолчанию включён.
    /// Дублируется в `SharedDefaultsKey.glassEnabled`.
    static let glassEnabled = "display.glass"

    // MARK: App

    /// Язык интерфейса (`AppLanguage.rawValue`); применяется после перезапуска.
    static let language = "app.language"
    /// Язык, который уже записан в `AppleLanguages` при последнем запуске.
    static let languageApplied = "app.language.applied"

    // MARK: Trip

    /// Показывать технические остановки в маршруте.
    static let showTechnical = "trip.showTechnical"
    /// Автопрокрутка к текущей станции.
    static let autoScroll = "trip.autoScroll"
    static let showMap = "trip.showMap"
    /// Live Activity и Dynamic Island: можно выключить целиком.
    static let liveActivityEnabled = "trip.liveActivity"
    /// Показывать содержимое в Dynamic Island (сам остров система не убирает).
    static let islandEnabled = "trip.island"
    /// Обозначения карты Apple (значки POI, дома) на карте маршрута.
    /// По умолчанию включены; пробки, компас и масштаб выключены всегда.
    static let mapLabels = "trip.mapLabels"
    /// Подтверждение завершения рейса.
    static let confirmEnd = "trip.confirmEnd"

    /// Оценка задержки по GPS (`DelayGPSPanel`). По умолчанию выключена:
    /// пока флаг снят, шит задержки не поднимает обновления локации.
    static let gpsDelayEnabled = "trip.gpsDelay"

    /// Contract: HintCard flag is `@AppStorage("hint.trip.widget")`.
    static let hintWidget = "hint.trip.widget"

    // MARK: Online

    /// Онлайн-график tutu.ru на экране нового рейса (`TutuScheduleService`).
    static let tutuEnabled = "online.tutuEnabled"

    /// Старый ключ РЖД: только для миграции в `tutuEnabled`, в UI не читается.
    static let rzdEnabledLegacy = "online.rzdEnabled"

    // MARK: Storage

    static let currentTrip = "storage.currentTrip"
    static let history = "storage.history"
    /// Память станций (`StationMemoryStore`, JSON `StationMemoryCodec`):
    /// файл в Application Support, а не в defaults.
    static let stationMemoryFile = "station-memory.json"
    /// Закреплённые расписания (`PinnedRoutesStore`, JSON `SavedRoutesCodec`).
    static let pinnedRoutes = "storage.pinnedRoutes"
}
