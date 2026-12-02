import Foundation

// MARK: - Config

/// Global, mutable configuration of the data layer.
///
/// `Config.shared` is the instance the app mutates at launch (for example when a
/// remote base URL is known); providers receive the values they need explicitly.
public struct Config: Sendable {
    /// Base URL of the remote schedule service. `nil` until the backend exists.
    public var remoteBaseURL: URL?

    public init() {
        self.remoteBaseURL = nil
    }

    public static let shared = Config()
}

// MARK: - Errors

public enum ScheduleError: Error, Equatable {
    /// Remote schedule loading is not available yet.
    case notImplemented
    /// The provider answered but the payload was unusable (missing resource, empty list, ...).
    case badResponse
    /// The payload did not decode into the expected shape.
    case decoding
}

// MARK: - Provider contract

public protocol ScheduleProvider: Sendable {
    func fetchTrip(trainNumber: String, date: Date) async throws -> Trip
}

// MARK: - Manual provider

/// Wraps a trip the user entered by hand; always returns it.
public struct ManualProvider: ScheduleProvider {
    public let trip: Trip

    public init(trip: Trip) {
        self.trip = trip
    }

    public func fetchTrip(trainNumber: String, date: Date) async throws -> Trip {
        trip
    }
}

// MARK: - Mock provider

/// Serves the bundled `mock_schedule.json` resource.
///
/// The resource is a demo timetable: `{ "trips": [ ... ] }`. Lookup is deliberately
/// loose — see `matches(_:trainNumber:date:)`.
public struct MockProvider: ScheduleProvider {
    public init() {}

    public func fetchTrip(trainNumber: String, date: Date) async throws -> Trip {
        let trips = try Self.loadTrips()
        guard !trips.isEmpty else { throw ScheduleError.badResponse }

        if let exact = trips.first(where: { Self.matches($0, trainNumber: trainNumber, date: date) }) {
            return exact
        }
        if let sameTrain = trips.first(where: {
            Self.normalizedTrainNumber($0.trainNumber) == Self.normalizedTrainNumber(trainNumber)
        }) {
            return sameTrain
        }
        return trips[0]
    }

    // MARK: Loading

    private struct Payload: Decodable {
        let trips: [Trip]
    }

    private static func loadTrips() throws -> [Trip] {
        guard let url = Bundle.module.url(forResource: "mock_schedule", withExtension: "json") else {
            throw ScheduleError.badResponse
        }
        guard let data = try? Data(contentsOf: url) else {
            throw ScheduleError.badResponse
        }

        let plain = JSONDecoder()
        let iso = JSONDecoder()
        iso.dateDecodingStrategy = .iso8601

        if let payload = try? plain.decode(Payload.self, from: data) { return payload.trips }
        if let trips = try? plain.decode([Trip].self, from: data) { return trips }
        if let payload = try? iso.decode(Payload.self, from: data) { return payload.trips }
        if let trips = try? iso.decode([Trip].self, from: data) { return trips }

        throw ScheduleError.decoding
    }

    // MARK: Loose matching

    /// Same train number and a start date within one calendar day of `date`.
    private static func matches(_ trip: Trip, trainNumber: String, date: Date) -> Bool {
        guard normalizedTrainNumber(trip.trainNumber) == normalizedTrainNumber(trainNumber) else { return false }
        return dayDistance(trip.startDate, date) <= 1
    }

    /// "016А", "016a", "16 А", "016A" (Latin A) all normalise to "16А".
    private static func normalizedTrainNumber(_ raw: String) -> String {
        let latinToCyrillic: [Character: Character] = [
            "A": "А", "B": "В", "C": "С", "E": "Е", "H": "Н",
            "K": "К", "M": "М", "O": "О", "P": "Р", "T": "Т",
            "X": "Х", "Y": "У",
        ]
        let cleaned: [Character] = raw.uppercased().compactMap { (character: Character) -> Character? in
            guard character.isLetter || character.isNumber else { return nil }
            return latinToCyrillic[character] ?? character
        }
        let digits = String(cleaned.filter { $0.isNumber }).drop(while: { $0 == "0" })
        let letters = String(cleaned.filter { $0.isLetter })
        return String(digits) + letters
    }

    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Moscow") ?? TimeZone(secondsFromGMT: 3 * 3600) ?? .current
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }()

    private static func dayDistance(_ lhs: Date, _ rhs: Date) -> Int {
        let start = calendar.startOfDay(for: lhs)
        let end = calendar.startOfDay(for: rhs)
        return abs(calendar.dateComponents([.day], from: start, to: end).day ?? 0)
    }
}

// MARK: - Remote provider

/// Placeholder for the future backend. Stores the base URL and always reports
/// `ScheduleError.notImplemented` so callers can fall back to manual entry.
public struct RemoteProvider: ScheduleProvider {
    public let baseURL: URL

    public init(baseURL: URL) {
        self.baseURL = baseURL
    }

    public func fetchTrip(trainNumber: String, date: Date) async throws -> Trip {
        throw ScheduleError.notImplemented
    }
}
