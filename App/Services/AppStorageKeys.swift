import Foundation

/// Every `@AppStorage` / `UserDefaults` key used by the app.
enum StorageKey {
    static let leadArrival = "notif.arrival"
    static let leadDeparture = "notif.departure"

    static let showSeconds = "display.showSeconds"
    static let showDepartureTime = "display.showDepartureTime"

    /// Оформление: system / light / dark (`Theme.Appearance.rawValue`).
    static let appearance = "display.appearance"

    /// Contract: HintCard flag is `@AppStorage("hint.trip.widget")`.
    static let hintWidget = "hint.trip.widget"

    static let currentTrip = "storage.currentTrip"
    static let history = "storage.history"
}
