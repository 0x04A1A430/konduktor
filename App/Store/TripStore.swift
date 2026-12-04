import SwiftUI
import WidgetKit
import Combine
import Core

// MARK: - Demo flags

struct DemoFlags: Equatable {
    var demo: Bool = false
    var screen: String?
    var scrolled: Bool = false
}

// MARK: - Store

@MainActor
final class TripStore: ObservableObject {

    enum StatusKind: Equatable {
        case onTime
        case late(Int)
        case ahead(Int)
    }

    // MARK: Published state

    @Published private(set) var trip: Trip?
    @Published private(set) var runtime: TripRuntime?
    @Published private(set) var history: [TripRecord]
    @Published private(set) var delayMinutes: Int

    @Published var isShowingNewTrip: Bool
    @Published var isShowingDelaySheet: Bool
    @Published var selectedStationID: UUID?
    @Published var now: Date

    /// Последний завершённый рейс: источник для обратного рейса.
    /// Живёт до старта следующего рейса, на диск не пишется.
    /// `@Published`: EmptyTripView и кнопка «Обратный рейс» должны обновиться,
    /// когда рейс завершается или обратный рейс стартует.
    @Published private(set) var lastFinishedTrip: Trip? = nil

    // MARK: Dependencies

    var clock: TripClock
    let demoFlags: DemoFlags

    private let notifications: NotificationScheduling?
    private let persistence: TripPersistence
    private let disk: TripPersistenceStore?
    /// Долгая память станций: платформа и заметка переживают рейс.
    private let stationMemory: StationMemoryStore
    private var delay: Delay?
    private var timerCancellable: AnyCancellable?
    /// Подписка на изменения настроек уведомлений: лиды и тумблеры меняются
    /// в другом экране, и без пересборки очереди новое время не применялось.
    private var defaultsObserver: NSObjectProtocol?
    private var rescheduleWork: DispatchWorkItem?
    private var lastNotifSignature: String = ""

    // MARK: Init

    init(
        clock: TripClock = SystemClock(),
        notifications: NotificationScheduling? = nil,
        persistence: TripPersistence = .onDisk,
        demoFlags: DemoFlags = DemoFlags(),
        stationMemory: StationMemoryStore? = nil
    ) {
        self.clock = clock
        self.notifications = notifications
        self.persistence = persistence
        self.demoFlags = demoFlags
        self.stationMemory = stationMemory ?? StationMemoryStore.shared

        self.now = clock.now
        self.delayMinutes = 0
        self.history = []
        self.isShowingNewTrip = false
        self.isShowingDelaySheet = false
        self.selectedStationID = nil
        self.trip = nil
        self.runtime = nil
        self.delay = nil
        self.disk = persistence == .onDisk ? TripPersistenceStore() : nil

        if let disk = self.disk {
            self.history = disk.loadHistory()
            self.trip = disk.loadCurrentTrip()
        }

        recompute()
        startTimer()
        observeNotificationSettings()
    }

    deinit {
        timerCancellable?.cancel()
        if let defaultsObserver {
            NotificationCenter.default.removeObserver(defaultsObserver)
        }
    }

    // MARK: Bootstrap

    static func bootstrap() -> TripStore {
        var flags = DemoFlags()
        let args = ProcessInfo.processInfo.arguments
        var index = 0
        while index < args.count {
            switch args[index] {
            case "-demo":
                flags.demo = true
            case "-scrolled":
                flags.scrolled = true
            case "-screen":
                if index + 1 < args.count {
                    flags.screen = args[index + 1].lowercased()
                    index += 1
                }
            default:
                break
            }
            index += 1
        }

        if flags.demo {
            let store = TripStore(
                clock: FixedClock(now: DemoData.fixedNow),
                notifications: nil,
                persistence: .none,
                demoFlags: flags,
                // Демо-рейс не подмешивает настоящую память станций.
                stationMemory: StationMemoryStore(fileURL: nil)
            )
            store.history = DemoData.sampleHistory.enumerated().map { offset, trip in
                TripRecord(
                    trip: trip,
                    delayMinutes: offset == 0 ? 8 : 0,
                    endedAt: trip.lastArrival ?? trip.startDate
                )
            }
            store.loadDemoTrip()
            return store
        }

        return TripStore(
            clock: SystemClock(),
            notifications: NotificationService(),
            persistence: .onDisk,
            demoFlags: flags
        )
    }

    // MARK: Derived state

    var currentStation: Station? {
        runtime?.currentStation
    }

    var nextStation: Station? {
        runtime?.nextStation
    }

    var statusKind: StatusKind {
        if delayMinutes > 0 { return .late(delayMinutes) }
        if delayMinutes < 0 { return .ahead(-delayMinutes) }
        return .onTime
    }

    var statusText: String {
        TripFormat.signedMinutes(delayMinutes)
    }

    // MARK: Clock

    /// Recompute everything from the clock. Called by the one-second timer.
    func tick() {
        let current = clock.now
        guard current != now else { return }
        now = current
        recompute()
    }

    /// Recompute on demand (foreground, timer resume).
    func refresh() {
        now = clock.now
        recompute()
    }

    // MARK: Trip lifecycle

    func startTrip(_ trip: Trip) {
        // Известные станции получают запомненную платформу и заметку сразу;
        // значения самого рейса не перезаписываются.
        let merged = StationMemoryMerging.apply(memory: stationMemory.entries, to: trip)
        self.trip = merged
        self.delay = nil
        self.delayMinutes = 0
        disk?.saveDelay(nil)
        self.now = clock.now
        self.selectedStationID = nil
        self.isShowingNewTrip = false
        recompute()
        disk?.saveCurrentTrip(merged)
        notifications?.postTripStarted(trip: merged, next: nextStation, now: now)
        requestAuthorizationAndReschedule()
    }

    @discardableResult
    func endTrip() -> TripRecord? {
        guard let trip else { return nil }

        let finishedAt = clock.now
        let record = TripRecord(
            id: UUID(),
            trip: trip,
            delayMinutes: delayMinutes,
            endedAt: finishedAt
        )

        // Баннер «Рейс завершён» — до очистки состояния: сервису нужен сам рейс.
        notifications?.postTripFinished(
            trip: trip,
            stationCount: trip.stations.count,
            now: finishedAt
        )

        self.trip = nil
        self.runtime = nil
        self.delay = nil
        disk?.saveDelay(nil)
        self.delayMinutes = 0
        self.selectedStationID = nil
        self.isShowingDelaySheet = false
        lastFinishedTrip = trip

        history.insert(record, at: 0)
        persistAndReloadWidgets()
        disk?.saveHistory(history)
        notifications?.cancelAll()

        return record
    }

    // MARK: Reverse trip

    /// Обратный рейс по последнему завершённому: настоящий обратный поезд из
    /// графика, а если такого нет — зеркало рейса со станциями в обратном
    /// порядке и отправлением через `turnaround` после прибытия.
    var canStartReverseTrip: Bool {
        trip == nil && lastFinishedTrip != nil
    }

    func startReverseTrip(turnaround: TimeInterval = 30 * 60) {
        guard let finished = lastFinishedTrip else { return }
        let reverse = ReverseTripResolver.reverseTrip(
            of: finished,
            after: clock.now,
            templates: ScheduleCatalog.all,
            timeZone: .current
        ) ?? TripReversal.reversed(finished, turnaround: turnaround)
        lastFinishedTrip = nil
        // `startTrip` уже накладывает память станций на обратный рейс.
        startTrip(reverse)
    }

    func setDelay(_ minutes: Int) {
        now = clock.now
        let previousMinutes = delayMinutes
        delay = Delay(minutes: minutes, recordedAt: now)
        delayMinutes = minutes
        isShowingDelaySheet = false
        recompute()
        disk?.saveDelay(delay)
        WidgetCenter.shared.reloadAllTimelines()
        rescheduleInBackground()

        if let trip, let currentDelay = delay, previousMinutes != minutes {
            notifications?.postDelayChanged(
                trip: trip,
                previousMinutes: previousMinutes,
                delay: currentDelay,
                now: now
            )
        }
    }

    // MARK: Stations

    func updateStation(id: UUID, note: String? = nil, platform: PlatformSide? = nil) {
        guard let current = trip, let index = current.stations.firstIndex(where: { $0.id == id }) else { return }
        var updated = current

        if let note {
            updated.stations[index].note = note.isEmpty ? nil : note
        }
        if let platform {
            updated.stations[index].platform = platform
        }

        self.trip = updated
        recompute()
        persistAndReloadWidgets()
        // Заметка/платформа меняют тело напоминания — перепланируем с теми же упреждениями.
        rescheduleInBackground()
    }

    func addStation(_ station: Station) {
        guard let current = trip else { return }
        var updated = current
        updated.stations.append(station)
        // Добавленная вручную станция тоже подхватывает память по имени.
        updated = StationMemoryMerging.apply(memory: stationMemory.entries, to: updated)
        self.trip = updated
        recompute()
        persistAndReloadWidgets()
    }

    func removeStation(id: UUID) {
        guard let current = trip else { return }
        var updated = current
        updated.stations.removeAll { $0.id == id }
        self.trip = updated
        recompute()
        persistAndReloadWidgets()
    }

    func moveStation(from: IndexSet, to: Int) {
        guard let current = trip else { return }
        var updated = current
        updated.stations.move(fromOffsets: from, toOffset: to)
        self.trip = updated
        recompute()
        persistAndReloadWidgets()
    }

    // MARK: History

    func deleteHistory(at offsets: IndexSet) {
        history.remove(atOffsets: offsets)
        disk?.saveHistory(history)
    }

    // MARK: Demo

    func loadDemoTrip() {
        let trip = DemoData.trip016A
        self.trip = trip
        self.now = clock.now
        self.delay = Delay(minutes: 12, recordedAt: DemoData.fixedNow.addingTimeInterval(-5 * 60))
        self.delayMinutes = 12
        self.selectedStationID = nil
        recompute()
        persistAndReloadWidgets()
    }

    // MARK: Engine

    private func recompute() {
        guard let trip else {
            runtime = nil
            LiveActivityBridge.sync(runtime: nil, delayMinutes: 0)
            return
        }
        let evaluated = TripEngine.evaluate(trip: trip, now: now, delay: delay)
        runtime = evaluated
        LiveActivityBridge.sync(runtime: evaluated, delayMinutes: delayMinutes)
    }

    /// Сохраняет текущее состояние на диск и просит виджеты перечитаться.
    private func persistAndReloadWidgets() {
        disk?.saveCurrentTrip(trip)
        disk?.saveDelay(delay)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func startTimer() {
        timerCancellable = Timer
            .publish(every: 1, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                Task { @MainActor in
                    self?.tick()
                }
            }
    }

    // MARK: Notifications

    /// Настройки уведомлений живут в `UserDefaults` и меняются на другом экране.
    /// Ловим изменение и один раз (с задержкой) пересобираем очередь.
    private func observeNotificationSettings() {
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            guard self.notificationsSettingsSignature() != self.lastNotifSignature else { return }
            self.lastNotifSignature = self.notificationsSettingsSignature()

            self.rescheduleWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.rescheduleInBackground()
            }
            self.rescheduleWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
        }
    }

    /// Всё, что влияет на очередь: мастер, лиды, пять видов.
    private func notificationsSettingsSignature() -> String {
        let keys = [
            StorageKey.notificationsEnabled,
            StorageKey.leadArrival,
            StorageKey.leadDeparture,
            StorageKey.notifArrivalEnabled,
            StorageKey.notifDepartureEnabled,
            StorageKey.notifDelayEnabled,
            StorageKey.notifStartEnabled,
            StorageKey.notifFinishEnabled
        ]
        return keys.map { "\($0)=\(UserDefaults.standard.object(forKey: $0).map { "\($0)" } ?? "-")" }
            .joined(separator: "|")
    }

    private func requestAuthorizationAndReschedule() {
        Task { [weak self] in
            guard let self else { return }
            _ = await self.notifications?.requestAuthorization()
            await self.rescheduleNotifications()
        }
    }

    private func rescheduleInBackground() {
        Task { [weak self] in
            guard let self else { return }
            await self.rescheduleNotifications()
        }
    }

    private func rescheduleNotifications() async {
        guard let notifications, let trip else { return }
        await notifications.reschedule(
            trip: trip,
            delay: delay,
            now: now,
            leadArrival: Self.leadMinutes(for: StorageKey.leadArrival, fallback: 10),
            leadDeparture: Self.leadMinutes(for: StorageKey.leadDeparture, fallback: 5)
        )
    }

    private static func leadMinutes(for key: String, fallback: Int) -> Int {
        guard let value = UserDefaults.standard.object(forKey: key) as? Int else { return fallback }
        return max(0, value)
    }
}
