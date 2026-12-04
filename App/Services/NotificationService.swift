import Foundation
import UIKit
import UserNotifications
import Core

// MARK: - Kind

/// Вид уведомления: своя категория (кнопки на шторке), срочность, приоритет
/// в сводке iOS и собственный текст.
enum NotificationKind: String {
    case arrivalLead = "arrival"
    case departureLead = "departure"
    case delayChanged = "delay"
    case tripStarted = "start"
    case tripFinished = "finish"
    case stationReminder = "station"

    /// Категория = набор действий под уведомлением.
    var categoryIdentifier: String {
        switch self {
        case .arrivalLead: return "trip.arrival"
        case .departureLead: return "trip.departure"
        case .delayChanged: return "trip.delay"
        case .tripStarted: return "trip.start"
        case .tripFinished: return "trip.finish"
        case .stationReminder: return "trip.station"
        }
    }

    /// Все баннеры рейса — обычные (`.active`): `timeSensitive` пробивает
    /// «Фокусирование», требует entitlement и ощущается навязчивым.
    var interruptionLevel: UNNotificationInterruptionLevel {
        .active
    }

    /// Чем выше, тем выше уведомление в сводке iOS.
    var relevanceScore: Double {
        switch self {
        case .arrivalLead: return 0.7
        case .departureLead: return 0.6
        case .stationReminder: return 0.5
        case .delayChanged: return 0.4
        case .tripStarted: return 0.2
        case .tripFinished: return 0.2
        }
    }

    /// Ключ персональной настройки вида. `nil` — видом управляет флаг станции.
    var settingKey: String? {
        switch self {
        case .arrivalLead: return StorageKey.notifArrivalEnabled
        case .departureLead: return StorageKey.notifDepartureEnabled
        case .delayChanged: return StorageKey.notifDelayEnabled
        case .tripStarted: return StorageKey.notifStartEnabled
        case .tripFinished: return StorageKey.notifFinishEnabled
        case .stationReminder: return nil
        }
    }

    /// Состояние на чистой установке: ядро ценности включено, служебные
    /// баннеры (старт/финиш) — выключены, пока пользователь сам не включит.
    var isEnabledByDefault: Bool {
        switch self {
        case .arrivalLead, .departureLead, .delayChanged: return true
        case .tripStarted, .tripFinished, .stationReminder: return false
        }
    }

    /// `nil` в UserDefaults = пользователь ещё не трогал тумблер → вид-дефолт.
    var isEnabled: Bool {
        guard let key = settingKey else { return isEnabledByDefault }
        if let stored = UserDefaults.standard.object(forKey: key) as? Bool {
            return stored
        }
        return isEnabledByDefault
    }
}

// MARK: - Actions

/// Идентификаторы кнопок на шторке. На новых категориях остался только
/// `openTrip`; остальные — легаси: старые доставленные уведомления несут их
/// и должны продолжать работать в `didReceive`.
enum NotificationActionID {
    static let openTrip = "OPEN_TRIP"
    static let snooze5 = "SNOOZE_5"
    static let delayPlus5 = "DELAY_PLUS_5"
    static let muteTrip = "MUTE_TRIP"
}

extension Notification.Name {
    /// Тап по уведомлению рейса: UI открывает текущий рейс.
    static let konduktorOpenTrip = Notification.Name("konduktor.openTrip")
    /// Кнопка «Задержка +5»: `pendingDelayDelta` уже записан в UserDefaults.
    static let konduktorDelayDelta = Notification.Name("konduktor.delayDelta")
}

// MARK: - Protocol

/// Store/notification seam. `NotificationService` is the shipping implementation.
@MainActor
protocol NotificationScheduling {
    func requestAuthorization() async -> Bool
    func reschedule(trip: Trip, delay: Delay?, now: Date, leadArrival: Int, leadDeparture: Int) async
    func cancelAll()
    /// Показывает «Задержка изменилась» сразу, если значение сдвинулось на 5 минут и больше.
    func postDelayChanged(trip: Trip, previousMinutes: Int, delay: Delay, now: Date)
    /// Показывает «Рейс начат».
    func postTripStarted(trip: Trip, next: Station?, now: Date)
    /// Показывает «Рейс завершён» и снимает ожидающие уведомления рейса.
    func postTripFinished(trip: Trip, stationCount: Int, now: Date)
}

// MARK: - Service

@MainActor
final class NotificationService: NSObject, UNUserNotificationCenterDelegate, NotificationScheduling {

    /// All notifications owned by the app start with this prefix.
    static let identifierPrefix = "trip-"

    /// Hard product cap: сколько ожидающих запросов держим в iOS одновременно.
    /// Очередь не одноразовая: после каждого сработавшего баннера `NotificationPlanner`
    /// и добор (`armRefill`) ставят следующее окно из `cap` событий.
    static let maxScheduledEvents = 12

    /// Fire dates closer than this are dropped: UNTimeIntervalNotificationTrigger needs > 0.
    static let minimumLead: TimeInterval = 1

    /// «Спокойствие»: не больше одного баннера на рейс в этом окне.
    static let minimumPostInterval: TimeInterval = 90

    /// Время последнего показа баннера по рейсу (только main actor).
    private var lastPosted: [UUID: Date] = [:]

    /// Вход последнего планирования. По нему добор пересобирает очередь без
    /// участия UI: `TripStore` тикает каждую секунду, но не пересобирает уведомления.
    private struct PlanInputs {
        let trip: Trip
        let delay: Delay?
        let leadArrival: Int
        let leadDeparture: Int
    }

    private var lastInputs: PlanInputs?

    /// Ожидающий добор очереди: просыпается в `plan.refreshAt`.
    private var refillTask: Task<Void, Never>?

    /// С какими датами мы сами поставили запросы. Пересчёт дат у `UNNotificationRequest`
    /// не читается, поэтому сдвиг (задержка, новые лиды) виден только по этой карте.
    private var scheduledDates: [String: Date] = [:]

    /// Возврат приложения на передний план: очередь сдвигаем сразу.
    private var activeObserver: NSObjectProtocol?

    /// Часы для добора. Инъекция, чтобы планирование не зависело от `Date()`
    /// в тестах; в приложении — системное время.
    private let clock: () -> Date

    /// Сдвиг для кнопки «Ещё 5 минут».
    static let snoozeInterval: TimeInterval = 5 * 60

    init(clock: @escaping () -> Date = { Date() }) {
        self.clock = clock
        super.init()

        UNUserNotificationCenter.current().delegate = self
        // Старт приложения: категории должны быть на месте до первого показа.
        Self.registerCategories()
        // В фоне процесс спит — очередь добираем на возврате в приложение.
        activeObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refillFromLastInputs()
            }
        }
    }

    // MARK: Authorization

    func requestAuthorization() async -> Bool {
        Self.registerCategories()

        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()

        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        case .notDetermined:
            do {
                return try await center.requestAuthorization(options: [.alert, .sound, .badge])
            } catch {
                return false
            }
        @unknown default:
            return false
        }
    }

    // MARK: Reschedule

    func reschedule(trip: Trip, delay: Delay?, now: Date, leadArrival: Int, leadDeparture: Int) async {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()

        // Denied / not yet asked: stay silent, keep whatever is pending untouched.
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            break
        default:
            stopRefilling()
            return
        }

        // Мастер-тумблер выключен: гасим то, что уже стоит в очереди.
        guard Self.masterEnabled else {
            stopRefilling()
            await Self.removeNotifications(prefix: Self.identifierPrefix, center: center)
            return
        }

        let candidates = Self.plannedNotifications(
            trip: trip,
            delay: delay,
            now: now,
            leadArrival: leadArrival,
            leadDeparture: leadDeparture
        )
        // Лимит и порядок — в чистом планировщике ядра: он же говорит, когда
        // окно из `maxScheduledEvents` снова надо добрать.
        let plan = NotificationPlanner.plan(
            candidates: candidates.map { NotificationCandidate(id: $0.id, fireDate: $0.fireDate) },
            now: now,
            cap: Self.maxScheduledEvents,
            minimumLead: Self.minimumLead
        )
        let plannedIDs = Set(plan.events.map(\.id))
        let planned = candidates.filter { plannedIDs.contains($0.id) }
        let desiredIDs = Set(planned.map(\.id))

        let pending = await center.pendingNotificationRequests()
        let pendingIDs = Set(pending.map(\.identifier))

        let stale = pendingIDs
            .subtracting(desiredIDs)
            .filter { $0.hasPrefix(Self.identifierPrefix) }
        if !stale.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: Array(stale))
        }

        for item in planned {
            // Уже стоит и дата та же — не трогаем. Дату запроса из прошлого запуска
            // прочитать нельзя, поэтому неизвестную не переставляем.
            if let known = scheduledDates[item.id] {
                if abs(known.timeIntervalSince(item.fireDate)) < 1 {
                    continue
                }
            } else if pendingIDs.contains(item.id) {
                continue
            }

            let content = Self.content(for: item)

            let interval = max(item.fireDate.timeIntervalSince(now), Self.minimumLead)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let request = UNNotificationRequest(identifier: item.id, content: content, trigger: trigger)
            // Тот же идентификатор заменяет старый запрос — дата сдвигается без дубля.
            try? await center.add(request)
            scheduledDates[item.id] = item.fireDate
        }

        scheduledDates = scheduledDates.filter { desiredIDs.contains($0.key) }

        // Рейс ещё не кончился: запоминаем вход и ставим добор на момент первого баннера.
        lastInputs = PlanInputs(
            trip: trip,
            delay: delay,
            leadArrival: leadArrival,
            leadDeparture: leadDeparture
        )
        armRefill(for: plan)
    }

    // MARK: Refill

    /// Гасит добор и забывает вход планирования — очередь больше не поддерживается.
    private func stopRefilling() {
        refillTask?.cancel()
        refillTask = nil
        lastInputs = nil
        scheduledDates.removeAll()
    }

    /// Ставит добор очереди на `plan.refreshAt` — момент, когда первый баннер
    /// батча уже сработал и окно из `cap` событий надо сдвинуть на следующее.
    /// Пока приложение живо, длинный рейс не упирается в лимит в 12 событий.
    private func armRefill(for plan: NotificationPlan) {
        refillTask?.cancel()
        refillTask = nil

        guard let refreshAt = plan.refreshAt else { return }
        // Клампим: битая дата в рейсе не должна переполнить наносекунды.
        let interval = min(
            max(refreshAt.timeIntervalSince(clock()), Self.minimumLead),
            30.0 * 24 * 60 * 60
        )
        refillTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            } catch {
                // Отмена (`cancelAll`, новый план) — добор не нужен.
                return
            }
            guard let self else { return }
            await self.refillFromLastInputs()
        }
    }

    private func refillFromLastInputs() async {
        guard let inputs = lastInputs else { return }
        await reschedule(
            trip: inputs.trip,
            delay: inputs.delay,
            now: clock(),
            leadArrival: inputs.leadArrival,
            leadDeparture: inputs.leadDeparture
        )
    }

    // MARK: Immediate posts

    /// Бюджет «спокойствия»: не больше одного баннера рейса в `minimumPostInterval`.
    /// Прибытие/отправление не лимитируются — это ядро продукта (и они плановые).
    /// Уже стоящие в очереди уведомления не трогаем: отброшенный пост просто не показывается.
    private func mayPost(tripID: UUID, kind: NotificationKind, now: Date) -> Bool {
        switch kind {
        case .arrivalLead, .departureLead:
            return true
        default:
            break
        }

        // Чистим записи, которые уже не могут никого заблокировать.
        lastPosted = lastPosted.filter { now.timeIntervalSince($0.value) < Self.minimumPostInterval * 2 }

        if let last = lastPosted[tripID], now.timeIntervalSince(last) < Self.minimumPostInterval {
            return false
        }
        lastPosted[tripID] = now
        return true
    }

    func postDelayChanged(trip: Trip, previousMinutes: Int, delay: Delay, now: Date) {
        guard Self.masterEnabled, NotificationKind.delayChanged.isEnabled else { return }

        let change = delay.minutes - previousMinutes
        // Меньше 5 минут — шум: показываем только заметный сдвиг.
        guard abs(change) >= 5 else { return }
        guard let upcoming = Self.nextArrival(trip: trip, delay: delay, now: now) else { return }
        guard mayPost(tripID: trip.id, kind: .delayChanged, now: now) else { return }

        // Оба фрагмента — строки: интерполяция функций остаётся %@, а не %lld.
        let deltaText = TripFormat.signedMinutes(change)
        let clockText = TripFormat.clock(upcoming.date, in: upcoming.station.timeZone)
        let body = String(localized: "\(deltaText) · новое прибытие в \(clockText)")

        let content = Self.makeContent(
            kind: .delayChanged,
            title: String(localized: "Задержка изменилась"),
            subtitle: nil,
            body: body,
            trip: trip,
            station: upcoming.station
        )
        // Без триггера: показываем сразу, очередь рейса не трогаем.
        let identifier = "\(Self.identifierPrefix)\(trip.id.uuidString)-delay-\(Int(now.timeIntervalSince1970))"
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }

    func postTripStarted(trip: Trip, next: Station?, now: Date) {
        guard Self.masterEnabled, NotificationKind.tripStarted.isEnabled else { return }
        guard mayPost(tripID: trip.id, kind: .tripStarted, now: now) else { return }
        guard let firstStation = trip.stations.first, let lastStation = trip.stations.last else { return }

        let nextStation = next ?? trip.stations.first { $0.arrival != nil || $0.departure != nil }
        let nextName = nextStation?.name ?? lastStation.name
        let nextClock: String
        if let nextStation, let date = nextStation.arrival ?? nextStation.departure {
            nextClock = TripFormat.clock(date, in: nextStation.timeZone)
        } else {
            nextClock = "--:--"
        }

        let body = String(
            localized: "\(trip.trainNumber) · \(firstStation.name) → \(lastStation.name) · следующая \(nextName) в \(nextClock)"
        )
        let content = Self.makeContent(
            kind: .tripStarted,
            title: String(localized: "Рейс начат"),
            subtitle: nil,
            body: body,
            trip: trip,
            station: nextStation ?? firstStation
        )
        let identifier = "\(Self.identifierPrefix)\(trip.id.uuidString)-start-\(Int(now.timeIntervalSince1970))"
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }

    func postTripFinished(trip: Trip, stationCount: Int, now: Date) {
        // Рейс кончился: добирать больше нечего, даже если сам баннер выключен.
        stopRefilling()

        let center = UNUserNotificationCenter.current()
        let prefix = Self.tripPrefix(tripID: trip.id)
        var request: UNNotificationRequest?

        if Self.masterEnabled, NotificationKind.tripFinished.isEnabled,
           mayPost(tripID: trip.id, kind: .tripFinished, now: now),
           let firstStation = trip.stations.first, let lastStation = trip.stations.last {
            let body = String(
                localized: "\(trip.trainNumber) · \(firstStation.name) → \(lastStation.name) · \(stationCount) станций в истории"
            )
            let content = Self.makeContent(
                kind: .tripFinished,
                title: String(localized: "Рейс завершён"),
                subtitle: nil,
                body: body,
                trip: trip,
                station: lastStation
            )
            let identifier = "\(Self.identifierPrefix)\(trip.id.uuidString)-finish-\(Int(now.timeIntervalSince1970))"
            request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        }

        // Финиш снимает всё, что ещё висело по рейсу, даже если сам баннер выключен.
        Task {
            await Self.removeNotifications(prefix: prefix, center: center)
            if let request {
                try? await center.add(request)
            }
        }
    }

    // MARK: Cancel

    func cancelAll() {
        stopRefilling()
        Task { await Self.removeNotifications(prefix: Self.identifierPrefix) }
    }

    // MARK: Categories

    /// Регистрирует категории с действиями. Вызывается из `init` (старт приложения)
    /// и из `requestAuthorization`.
    static func registerCategories() {
        UNUserNotificationCenter.current().setNotificationCategories(makeCategories())
    }

    static func makeCategories() -> Set<UNNotificationCategory> {
        let openTrip = UNNotificationAction(
            identifier: NotificationActionID.openTrip,
            title: String(localized: "Открыть рейс"),
            options: [.foreground]
        )

        func category(_ kind: NotificationKind) -> UNNotificationCategory {
            UNNotificationCategory(
                identifier: kind.categoryIdentifier,
                actions: [openTrip],
                intentIdentifiers: [],
                options: []
            )
        }

        return [
            category(.arrivalLead),
            category(.departureLead),
            category(.delayChanged),
            category(.tripStarted),
            category(.tripFinished),
            category(.stationReminder)
        ]
    }

    // MARK: Actions

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let request = response.notification.request
        let info = request.content.userInfo
        let tripID = info["tripID"] as? String

        switch response.actionIdentifier {
        case NotificationActionID.openTrip, UNNotificationDefaultActionIdentifier:
            // Приложение открылось само: экрану остаётся перейти к рейсу.
            NotificationCenter.default.post(name: .konduktorOpenTrip, object: nil, userInfo: info)

        case NotificationActionID.snooze5:
            Self.snooze(request: request, center: center)

        case NotificationActionID.delayPlus5:
            UserDefaults.standard.set(5, forKey: StorageKey.pendingDelayDelta)
            NotificationCenter.default.post(name: .konduktorDelayDelta, object: nil, userInfo: ["delta": 5])

        case NotificationActionID.muteTrip:
            if let tripID {
                let prefix = "\(Self.identifierPrefix)\(tripID)-"
                Task { await Self.removeNotifications(prefix: prefix, center: center) }
            }

        default:
            break
        }

        completionHandler()
    }

    // MARK: Foreground presentation

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler(Self.soundEnabled ? [.banner, .sound] : [.banner])
    }

    // MARK: Planning

    struct PlannedNotification {
        let id: String
        let fireDate: Date
        let kind: NotificationKind
        let trip: Trip
        let station: Station
        /// «21:19» — время события в поясе станции.
        let clock: String
        /// Сколько минут остаётся до события в момент срабатывания.
        let minutes: Int
    }

    /// Текст тела для планируемых видов: «Прибытие в 21:19 · через 41 мин»,
    /// «Отправление в 21:19 · через 41 мин» или заметка станции.
    static func body(for item: PlannedNotification) -> String {
        switch item.kind {
        case .arrivalLead:
            return String(localized: "Прибытие в \(item.clock) · через \(item.minutes) мин")
        case .departureLead:
            return String(localized: "Отправление в \(item.clock) · через \(item.minutes) мин")
        case .stationReminder:
            return item.station.note ?? ""
        default:
            return ""
        }
    }

    static func plannedNotifications(
        trip: Trip,
        delay: Delay?,
        now: Date,
        leadArrival: Int,
        leadDeparture: Int
    ) -> [PlannedNotification] {
        var items: [PlannedNotification] = []

        for station in trip.stations {
            if let arrival = station.arrival {
                let eventDate = delay?.applied(to: arrival) ?? arrival
                let fireDate = eventDate.addingTimeInterval(-Double(leadArrival) * 60)
                items.append(
                    PlannedNotification(
                        id: identifier(trip: trip, station: station, kind: "arr"),
                        fireDate: fireDate,
                        kind: .arrivalLead,
                        trip: trip,
                        station: station,
                        clock: TripFormat.clock(eventDate, in: station.timeZone),
                        minutes: leadArrival
                    )
                )
            }

            if let departure = station.departure {
                let eventDate = delay?.applied(to: departure) ?? departure
                let arrivalDate = station.arrival.map { delay?.applied(to: $0) ?? $0 }
                var fireDate = eventDate.addingTimeInterval(-Double(leadDeparture) * 60)
                // Стоянка короче упреждения: обещать «через 5 минут», когда до
                // отправления две, нельзя — ставим сигнал на прибытие.
                if let arrivalDate, fireDate < arrivalDate {
                    fireDate = arrivalDate
                }
                let actualMinutes = max(
                    0,
                    Int((eventDate.timeIntervalSince(fireDate) / 60).rounded())
                )
                items.append(
                    PlannedNotification(
                        id: identifier(trip: trip, station: station, kind: "dep"),
                        fireDate: fireDate,
                        kind: .departureLead,
                        trip: trip,
                        station: station,
                        clock: TripFormat.clock(eventDate, in: station.timeZone),
                        minutes: actualMinutes
                    )
                )
            }

            // Заметка + включённый тумблер станции: напоминание идёт тем же
            // упреждением, что и прибытие.
            if let note = station.note, !note.isEmpty,
               stationReminderEnabled(station.id),
               let base = station.arrival ?? station.departure {
                let eventDate = delay?.applied(to: base) ?? base
                let fireDate = eventDate.addingTimeInterval(-Double(leadArrival) * 60)
                items.append(
                    PlannedNotification(
                        id: identifier(trip: trip, station: station, kind: "rem"),
                        fireDate: fireDate,
                        kind: .stationReminder,
                        trip: trip,
                        station: station,
                        clock: TripFormat.clock(eventDate, in: station.timeZone),
                        minutes: leadArrival
                    )
                )
            }
        }

        // Порядок и лимит — забота `NotificationPlanner`: здесь отдаём всё будущее,
        // включая события за пределами текущего окна из `maxScheduledEvents`.
        return items
            .filter { $0.kind.isEnabled }
            .sorted {
                if $0.fireDate != $1.fireDate {
                    return $0.fireDate < $1.fireDate
                }
                return $0.id < $1.id
            }
    }

    // MARK: Content

    static func content(for item: PlannedNotification) -> UNMutableNotificationContent {
        let title: String
        let subtitle: String?

        switch item.kind {
        case .arrivalLead:
            title = String(localized: "\(item.trip.trainNumber) · прибытие")
            subtitle = String(localized: "\(item.station.name) · \(item.trip.routeTitle)")
        case .departureLead:
            title = String(localized: "\(item.trip.trainNumber) · отправление")
            subtitle = nil
        case .stationReminder:
            title = String(localized: "Напоминание · \(item.station.name)")
            subtitle = nil
        default:
            title = String(localized: "\(item.trip.trainNumber) · прибытие")
            subtitle = nil
        }

        return makeContent(
            kind: item.kind,
            title: title,
            subtitle: subtitle,
            body: body(for: item),
            trip: item.trip,
            station: item.station
        )
    }

    /// Общая обвязка: группировка, категория, приоритет, userInfo.
    static func makeContent(
        kind: NotificationKind,
        title: String,
        subtitle: String?,
        body: String,
        trip: Trip,
        station: Station?
    ) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        if let subtitle, !subtitle.isEmpty {
            content.subtitle = subtitle
        }
        content.body = body
        content.sound = sound(for: kind)
        content.categoryIdentifier = kind.categoryIdentifier
        // Все баннеры рейса — в одну группу.
        content.threadIdentifier = "trip-\(trip.id.uuidString)"
        content.summaryArgument = trip.trainNumber
        content.targetContentIdentifier = station?.id.uuidString
        content.interruptionLevel = kind.interruptionLevel
        content.relevanceScore = kind.relevanceScore
        content.userInfo = userInfo(tripID: trip.id, stationID: station?.id, kind: kind)
        return content
    }

    static func userInfo(tripID: UUID, stationID: UUID?, kind: NotificationKind) -> [AnyHashable: Any] {
        [
            "tripID": tripID.uuidString,
            "stationID": stationID?.uuidString ?? "",
            "kind": kind.rawValue
        ]
    }

    // MARK: Settings

    static var masterEnabled: Bool {
        UserDefaults.standard.object(forKey: StorageKey.notificationsEnabled) as? Bool ?? true
    }

    static var soundEnabled: Bool {
        UserDefaults.standard.object(forKey: StorageKey.notifSound) as? Bool ?? true
    }

    /// Звук по виду уведомления: выбор пользователя из `NotificationSoundCatalog`
    /// (ключ `notif.sound.<kind>`). Выключенный тумблер `notif.sound` даёт `nil` —
    /// уведомление приходит молча, как и вариант «Без звука».
    static func sound(for kind: NotificationKind) -> UNNotificationSound? {
        guard soundEnabled else { return nil }
        return NotificationSoundCatalog.sound(for: NotificationSoundCatalog.optionID(for: kind))
    }

    /// Флаг «Напомнить на этой станции» из StationSheet. Ключ `reminder.<uuid>`,
    /// по умолчанию выключен.
    static func stationReminderEnabled(_ id: UUID) -> Bool {
        UserDefaults.standard.object(forKey: StorageKey.stationReminderFlag(id)) as? Bool ?? false
    }

    // MARK: Remove

    /// `trip-<uuid>-` — всё, что относится к одному рейсу.
    static func tripPrefix(tripID: UUID) -> String {
        "\(identifierPrefix)\(tripID.uuidString)-"
    }

    /// Сколько живёт доставленное уведомление в центре уведомлений.
    ///
    /// iOS не умеет удалять доставленное уведомление по таймеру: это может
    /// сделать только приложение. Поэтому чистим старые при каждом возврате
    /// в приложение — на экране блокировки висят только свежие.
    static let deliveredLifetime: TimeInterval = 7 * 60

    /// Убирает доставленные уведомления рейса старше `deliveredLifetime`.
    static func purgeOldDelivered(
        now: Date = Date(),
        center: UNUserNotificationCenter = .current()
    ) async {
        let delivered = await center.deliveredNotifications()
        guard !delivered.isEmpty else { return }
        let cutoff = now.addingTimeInterval(-deliveredLifetime)
        let stale = delivered.filter { item in
            item.request.identifier.hasPrefix(identifierPrefix) && item.date < cutoff
        }
        guard !stale.isEmpty else { return }
        center.removeDeliveredNotifications(withIdentifiers: stale.map(\.request.identifier))
    }

    static func removeNotifications(prefix: String, center: UNUserNotificationCenter = .current()) async {
        let pending = await center.pendingNotificationRequests()
        let pendingIDs = pending.map(\.identifier).filter { $0.hasPrefix(prefix) }
        if !pendingIDs.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: pendingIDs)
        }

        let delivered = await center.deliveredNotifications()
        let deliveredIDs = delivered.map(\.request.identifier).filter { $0.hasPrefix(prefix) }
        if !deliveredIDs.isEmpty {
            center.removeDeliveredNotifications(withIdentifiers: deliveredIDs)
        }
    }

    /// «Ещё 5 минут»: та же нотификация, тот же идентификатор, сдвиг на 5 минут.
    private static func snooze(request: UNNotificationRequest, center: UNUserNotificationCenter) {
        let content = request.content.mutableCopy() as? UNMutableNotificationContent
            ?? UNMutableNotificationContent()
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: snoozeInterval, repeats: false)
        center.add(UNNotificationRequest(identifier: request.identifier, content: content, trigger: trigger))
    }

    // MARK: Sort keys

    /// Ближайшее прибытие после `now` (с учётом задержки) и его станция.
    /// Нужно для текста «новое прибытие в HH:mm».
    static func nextArrival(trip: Trip, delay: Delay?, now: Date) -> (date: Date, station: Station)? {
        let upcoming = trip.stations
            .compactMap { station -> (date: Date, station: Station)? in
                guard let arrival = station.arrival else { return nil }
                let date = delay?.applied(to: arrival) ?? arrival
                return date > now ? (date, station) : nil
            }
            .min { $0.date < $1.date }

        if let upcoming {
            return upcoming
        }

        guard let last = trip.stations.last(where: { $0.arrival != nil }), let arrival = last.arrival else {
            return nil
        }
        return (delay?.applied(to: arrival) ?? arrival, last)
    }

    private static func identifier(trip: Trip, station: Station, kind: String) -> String {
        "\(identifierPrefix)\(trip.id.uuidString)-\(station.id.uuidString)-\(kind)"
    }
}
