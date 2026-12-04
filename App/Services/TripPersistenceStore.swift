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
        if let group = AppGroup.containerURL {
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
        do {
            return try TripCodec.decodeVersioned(data)
        } catch {
            quarantine(FileName.currentTrip)
            return nil
        }
    }

    func saveCurrentTrip(_ trip: Trip?) {
        guard let trip else {
            remove(FileName.currentTrip)
            return
        }
        guard let data = try? TripCodec.encodeVersioned(trip) else { return }
        write(data, to: FileName.currentTrip)
    }

    // MARK: Delay

    /// Читает опоздание, записанное приложением: фоновая задача (BGAppRefresh)
    /// и виджет считают рейс по тому же файлу, что и основной процесс.
    func loadDelay() -> Delay? {
        guard let data = try? Data(contentsOf: url(FileName.delay)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(Delay.self, from: data)
    }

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
        do {
            return try TripRecordsCodec.decodeVersioned(data)
        } catch {
            quarantine(FileName.history)
            return []
        }
    }

    func saveHistory(_ records: [TripRecord]) {
        guard let data = try? TripRecordsCodec.encodeVersioned(records) else { return }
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

    /// Уводит нечитаемый файл в `<name>.bak`: данные на диске остаются,
    /// приложение стартует пустым и не падает.
    private func quarantine(_ name: String) {
        let manager = FileManager.default
        let backup = url(name + ".bak")
        try? manager.removeItem(at: backup)
        try? manager.moveItem(at: url(name), to: backup)
    }
}
