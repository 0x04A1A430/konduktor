import Foundation
import Core

// MARK: - Mode

enum TripPersistence: Equatable {
    case none
    case onDisk
}

// MARK: - Disk store

/// Plain JSON files in Application Support. Every failure is non-fatal:
/// a missing or corrupt file reads as "no data".
struct TripPersistenceStore {

    enum FileName {
        static let currentTrip = "current-trip.json"
        static let history = "history.json"
        static let delay = "delay.json"
    }

    let directory: URL

    init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
            return
        }
        // Общий контейнер нужен виджетам: они читают current-trip.json и delay.json оттуда.
        if let group = FileManager.default.containerURL(
            forSecurityApplicationGroupIdentifier: "group.com.example.konduktor"
        ) {
            self.directory = group
            return
        }
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        self.directory = base.appendingPathComponent("Konduktor", isDirectory: true)
    }

    // MARK: Current trip

    func loadCurrentTrip() -> Trip? {
        guard let data = try? Data(contentsOf: url(FileName.currentTrip)) else { return nil }
        return try? TripCodec.decode(data)
    }

    func saveCurrentTrip(_ trip: Trip?) {
        guard let trip else {
            remove(FileName.currentTrip)
            return
        }
        guard let data = try? TripCodec.encode(trip) else { return }
        write(data, to: FileName.currentTrip)
    }

    // MARK: Delay

    func saveDelay(_ delay: Delay?) {
        guard let delay else {
            remove(FileName.delay)
            return
        }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(delay) else { return }
        write(data, to: FileName.delay)
    }

    // MARK: History

    func loadHistory() -> [TripRecord] {
        guard let data = try? Data(contentsOf: url(FileName.history)) else { return [] }
        guard let records = try? TripRecordsCodec.decode(data) else { return [] }
        return records
    }

    func saveHistory(_ records: [TripRecord]) {
        guard let data = try? TripRecordsCodec.encode(records) else { return }
        write(data, to: FileName.history)
    }

    // MARK: Cleanup

    func clear() {
        remove(FileName.currentTrip)
        remove(FileName.history)
        remove(FileName.delay)
    }

    // MARK: Files

    private func url(_ name: String) -> URL {
        directory.appendingPathComponent(name, isDirectory: false)
    }

    private func write(_ data: Data, to name: String) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url(name), options: .atomic)
        } catch {
            // Best effort: losing persistence is not worth crashing the trip.
        }
    }

    private func remove(_ name: String) {
        try? FileManager.default.removeItem(at: url(name))
    }
}
