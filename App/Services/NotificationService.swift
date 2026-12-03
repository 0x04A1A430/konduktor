import Foundation
import UserNotifications
import Core

// MARK: - Protocol

/// Store/notification seam. `NotificationService` is the shipping implementation.
@MainActor
protocol NotificationScheduling {
    func requestAuthorization() async -> Bool
    func reschedule(trip: Trip, delay: Delay?, now: Date, leadArrival: Int, leadDeparture: Int) async
    func cancelAll()
}

// MARK: - Service

@MainActor
final class NotificationService: NSObject, UNUserNotificationCenterDelegate, NotificationScheduling {

    /// All notifications owned by the app start with this prefix.
    static let identifierPrefix = "trip-"

    /// Hard product cap from the spec (§ notifications: 64). Scheduling the next 24 is enough
    /// for a full route and keeps the pending queue small.
    static let maxScheduledEvents = 24

    /// Fire dates closer than this are dropped: UNTimeIntervalNotificationTrigger needs > 0.
    static let minimumLead: TimeInterval = 1

    override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
    }

    // MARK: Authorization

    func requestAuthorization() async -> Bool {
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
            return
        }

        let planned = Self.plannedNotifications(
            trip: trip,
            delay: delay,
            now: now,
            leadArrival: leadArrival,
            leadDeparture: leadDeparture
        )
        let desiredIDs = Set(planned.map(\.id))

        let pending = await center.pendingNotificationRequests()
        let pendingIDs = Set(pending.map(\.identifier))

        let stale = pendingIDs
            .subtracting(desiredIDs)
            .filter { $0.hasPrefix(Self.identifierPrefix) }
        if !stale.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: Array(stale))
        }

        let soundEnabled = UserDefaults.standard.object(forKey: StorageKey.notifSound) as? Bool ?? true

        for item in planned where !pendingIDs.contains(item.id) {
            let content = UNMutableNotificationContent()
            // «016А · до Ртищево-1»
            content.title = "\(item.trainNumber) · до \(item.stationName)"
            content.body = Self.body(for: item)
            content.sound = soundEnabled ? .default : nil
            // Все уведомления рейса собираются в одну группу и переиспользуют
            // категорию приложения.
            content.threadIdentifier = "trip"
            content.categoryIdentifier = "trip"
            // iOS 15+: пробивает «Фокусирование», если пользователь разрешил срочные.
            content.interruptionLevel = .timeSensitive

            let interval = max(item.fireDate.timeIntervalSince(now), Self.minimumLead)
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
            let request = UNNotificationRequest(identifier: item.id, content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    // MARK: Cancel

    func cancelAll() {
        let center = UNUserNotificationCenter.current()
        let prefix = Self.identifierPrefix

        center.getPendingNotificationRequests { requests in
            let ids = requests.map(\.identifier).filter { $0.hasPrefix(prefix) }
            if !ids.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: ids)
            }
        }

        center.getDeliveredNotifications { delivered in
            let ids = delivered.map(\.request.identifier).filter { $0.hasPrefix(prefix) }
            if !ids.isEmpty {
                center.removeDeliveredNotifications(withIdentifiers: ids)
            }
        }
    }

    // MARK: Foreground presentation

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        let soundEnabled = UserDefaults.standard.object(forKey: StorageKey.notifSound) as? Bool ?? true
        completionHandler(soundEnabled ? [.banner, .sound] : [.banner])
    }

    // MARK: Planning

    struct PlannedNotification {
        /// Событие, к которому относится уведомление.
        enum Kind {
            case arrival
            case departure
        }

        let id: String
        let fireDate: Date
        let stationName: String
        let trainNumber: String
        /// «21:19» — время события в поясе станции.
        let clock: String
        /// Сколько минут остаётся до события в момент срабатывания.
        let minutes: Int
        let kind: Kind
    }

    /// Текст уведомления: «Прибытие в 21:19 · через 41 мин» /
    /// «Отправление в 21:19 · через 41 мин». Заголовок собирается отдельно.
    static func body(for item: PlannedNotification) -> String {
        switch item.kind {
        case .arrival:
            return "Прибытие в \(item.clock) · через \(item.minutes) мин"
        case .departure:
            return "Отправление в \(item.clock) · через \(item.minutes) мин"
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
                        stationName: station.name,
                        trainNumber: trip.trainNumber,
                        clock: TripFormat.clock(eventDate, in: station.timeZone),
                        minutes: leadArrival,
                        kind: .arrival
                    )
                )
            }

            if let departure = station.departure {
                let eventDate = delay?.applied(to: departure) ?? departure
                let fireDate = eventDate.addingTimeInterval(-Double(leadDeparture) * 60)
                items.append(
                    PlannedNotification(
                        id: identifier(trip: trip, station: station, kind: "dep"),
                        fireDate: fireDate,
                        stationName: station.name,
                        trainNumber: trip.trainNumber,
                        clock: TripFormat.clock(eventDate, in: station.timeZone),
                        minutes: leadDeparture,
                        kind: .departure
                    )
                )
            }
        }

        let threshold = now.addingTimeInterval(minimumLead)
        let upcoming = items
            .filter { $0.fireDate > threshold }
            .sorted { $0.fireDate < $1.fireDate }

        return Array(upcoming.prefix(maxScheduledEvents))
    }

    private static func identifier(trip: Trip, station: Station, kind: String) -> String {
        "\(identifierPrefix)\(trip.id.uuidString)-\(station.id.uuidString)-\(kind)"
    }
}
