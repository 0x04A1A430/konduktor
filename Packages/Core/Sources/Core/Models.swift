import Foundation

// MARK: - Platform side

public enum PlatformSide: String, Codable, Hashable, Sendable {
    case left
    case right
    case unknown
}

// MARK: - Coordinate

/// A WGS-84 coordinate pair carried by a station and by route paths.
///
/// `Station.coordinate` is optional: trips stored before coordinates existed
/// decode to `nil`, and the resolver falls back to `station_coords.json`.
public struct Coordinate: Codable, Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

// MARK: - Station

public struct Station: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var timeZoneID: String
    public var arrival: Date?
    public var departure: Date?
    public var platform: PlatformSide
    public var note: String?
    public var isTechnical: Bool
    /// Optional map position. Synthesized `Codable` decodes a missing key as
    /// `nil`, so JSON written before this field existed still loads.
    public var coordinate: Coordinate?

    public init(
        id: UUID = UUID(),
        name: String,
        timeZoneID: String,
        arrival: Date? = nil,
        departure: Date? = nil,
        platform: PlatformSide = .unknown,
        note: String? = nil,
        isTechnical: Bool = false,
        coordinate: Coordinate? = nil
    ) {
        self.id = id
        self.name = name
        self.timeZoneID = timeZoneID
        self.arrival = arrival
        self.departure = departure
        self.platform = platform
        self.note = note
        self.isTechnical = isTechnical
        self.coordinate = coordinate
    }

    public var timeZone: TimeZone {
        TimeZone(identifier: timeZoneID) ?? TimeZone(secondsFromGMT: 0) ?? .current
    }

    /// Стоянка в минутах, если известны оба времени.
    public var dwellMinutes: Int? {
        guard let arrival, let departure else { return nil }
        return Int((departure.timeIntervalSince(arrival) / 60).rounded())
    }

    public var shortZoneLabel: String {
        let seconds = timeZone.secondsFromGMT(for: arrival ?? departure ?? Date(timeIntervalSince1970: 0))
        let hours = seconds / 3600
        let minutes = abs(seconds % 3600) / 60
        let sign = hours >= 0 ? "+" : "−"
        if minutes == 0 {
            return "UTC\(sign)\(abs(hours))"
        }
        return "UTC\(sign)\(abs(hours)):\(String(format: "%02d", minutes))"
    }
}

// MARK: - Trip

public struct Trip: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var trainNumber: String
    public var startDate: Date
    public var stations: [Station]

    public init(
        id: UUID = UUID(),
        trainNumber: String,
        startDate: Date,
        stations: [Station]
    ) {
        self.id = id
        self.trainNumber = trainNumber
        self.startDate = startDate
        self.stations = stations
    }

    public var routeTitle: String {
        let names = stations.map(\.name).filter { !$0.isEmpty }
        guard let first = names.first, let last = names.last else { return "Маршрут" }
        if first == last { return first }
        return "\(first) → \(last)"
    }

    public var firstDeparture: Date? {
        stations.compactMap(\.departure).min() ?? stations.compactMap(\.arrival).min()
    }

    public var lastArrival: Date? {
        stations.compactMap(\.arrival).max() ?? stations.compactMap(\.departure).max()
    }
}

// MARK: - Delay

public struct Delay: Codable, Hashable, Sendable {
    public var minutes: Int
    public var recordedAt: Date

    public init(minutes: Int, recordedAt: Date) {
        self.minutes = minutes
        self.recordedAt = recordedAt
    }

    public var seconds: TimeInterval { TimeInterval(minutes * 60) }

    public func applied(to date: Date) -> Date {
        date >= recordedAt ? date.addingTimeInterval(seconds) : date
    }
}

// MARK: - Runtime

public enum StationStatus: Hashable, Sendable {
    case passed
    case current
    case upcoming
}

public struct StationRuntime: Identifiable, Sendable {
    public let station: Station
    public let arrival: Date?
    public let departure: Date?
    public let status: StationStatus

    public var id: UUID { station.id }
}

public enum TripPhase: Hashable, Sendable {
    case beforeDeparture
    case inTransit(from: Int)
    case dwelling(at: Int)
    case finished
}

public struct UpcomingEvent: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case arrival
        case departure
    }

    public let kind: Kind
    public let stationIndex: Int
    public let date: Date
}

public struct TripRuntime: Sendable {
    public let trip: Trip
    public let now: Date
    public let delay: Delay?
    public let stations: [StationRuntime]
    public let phase: TripPhase
    public let nextEvent: UpcomingEvent?
    public let countdown: TimeInterval?
    public let progress: Double
    public let currentIndex: Int?
    public let nextIndex: Int?
    public let previousIndex: Int?

    public var hasActiveTrip: Bool { !trip.stations.isEmpty }

    public var currentStation: Station? {
        guard let currentIndex, trip.stations.indices.contains(currentIndex) else { return nil }
        return trip.stations[currentIndex]
    }

    public var nextStation: Station? {
        guard let nextIndex, trip.stations.indices.contains(nextIndex) else { return nil }
        return trip.stations[nextIndex]
    }
}
