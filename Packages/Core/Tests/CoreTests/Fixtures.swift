import Foundation
@testable import Core

/// Fixed, deterministic fixtures. No `Date()`, no I/O, no network.
enum Fx {
    /// 2026-12-03 09:00 Europe/Moscow == 06:00Z
    static let t0: TimeInterval = 1_796_277_600

    static func d(_ seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: seconds)
    }

    static func station(
        _ name: String,
        zone: String,
        arrival: TimeInterval? = nil,
        departure: TimeInterval? = nil,
        platform: PlatformSide = .unknown,
        note: String? = nil,
        technical: Bool = false
    ) -> Station {
        Station(
            name: name,
            timeZoneID: zone,
            arrival: arrival.map(d),
            departure: departure.map(d),
            platform: platform,
            note: note,
            isTechnical: technical
        )
    }

    /// Москва-Павелецкая → Рязань-1 (стоянка 5 мин) → Саратов-1.
    /// dep t0 / arr t0+1h, dep t0+1h05 / arr t0+2h30.
    static var baseTrip: Trip {
        Trip(
            trainNumber: "016А",
            startDate: d(t0),
            stations: [
                station("Москва-Павелецкая", zone: "Europe/Moscow", departure: t0),
                station("Рязань-1", zone: "Europe/Moscow", arrival: t0 + 3600, departure: t0 + 3900),
                station("Саратов-1", zone: "Europe/Saratov", arrival: t0 + 9000),
            ]
        )
    }
}
