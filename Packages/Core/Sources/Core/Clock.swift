import Foundation

/// Источник текущего времени. Единственное место, где Core читает системные часы.
public protocol TripClock {
    var now: Date { get }
}

/// Системные часы.
public struct SystemClock: TripClock {
    public init() {}

    public var now: Date { Date() }
}

/// Часы с зафиксированным временем (демо, тесты, превью).
public struct FixedClock: TripClock {
    public let now: Date

    public init(now: Date) {
        self.now = now
    }
}
