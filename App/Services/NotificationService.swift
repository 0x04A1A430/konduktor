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
            content.title = item.stationName
            content.body = item.body
            content.sound = soundEnabled ? .default : nil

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
        let id: String
        let fireDate: Date
        let stationName: String
        let body: String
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
                        body: "Прибытие в \(TripFormat.clock(eventDate, in: station.timeZone))"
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
                        body: "Отправление в \(TripFormat.clock(eventDate, in: station.timeZone))"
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
