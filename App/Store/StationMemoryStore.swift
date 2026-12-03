import Combine
import Core
import Foundation

// MARK: - StationMemoryStore

/// Долгая память станций: заметка и сторона платформы, привязанные к
/// названию станции, а не к рейсу.
///
/// Рейс живёт один раз, поэтому его собственные `note`/`platform` начинаются
/// с нуля (платформа — `.unknown`). Здесь же запоминается последнее, что
/// вожатый написал о станции, чтобы следующая поездка через неё сразу
/// показала платформу и заметку. Одна запись на имя (без учёта регистра и
/// лишних пробелов); файл — Application Support `station-memory.json`.
@MainActor
final class StationMemoryStore: ObservableObject {

    // MARK: Shared

    static let shared = StationMemoryStore()

    // MARK: State

    /// Все известные станции; отсортированы по нормализованному имени.
    @Published private(set) var entries: [StationMemoryEntry] = []

    // MARK: Dependencies

    private let fileURL: URL?
    private let now: () -> Date

    // MARK: Init

    /// - Parameters:
    ///   - fileURL: `nil` отключает диск (превью, демо-режим).
    ///   - now: источник времени; в Core `Date()` нет, сюда его передаёт приложение.
    init(
        fileURL: URL? = StationMemoryStore.makeFileURL(),
        now: @escaping () -> Date = { Date() }
    ) {
        self.fileURL = fileURL
        self.now = now
        self.entries = Self.load(from: fileURL)
    }

    // MARK: Queries

    /// Запись для станции: сравнение по имени без регистра и пробелов,
    /// при дублях побеждает самая свежая.
    func entry(for name: String) -> StationMemoryEntry? {
        let key = StationMemoryMerging.key(for: name)
        guard !key.isEmpty else { return nil }
        return entries
            .filter { StationMemoryMerging.key(for: $0.name) == key }
            .max { $0.updatedAt < $1.updatedAt }
    }

    // MARK: Mutations

    /// Сохраняет заметку; пустая строка стирает её из памяти.
    func setNote(_ note: String?, for name: String) {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = (trimmed?.isEmpty ?? true) ? nil : trimmed
        update(for: name) { entry in
            entry.note = value
        }
    }

    /// Сохраняет сторону платформы; `.unknown` стирает её из памяти.
    func setPlatform(_ platform: PlatformSide, for name: String) {
        let value: PlatformSide? = platform == .unknown ? nil : platform
        update(for: name) { entry in
            entry.platform = value
        }
    }

    // MARK: Upsert

    private func update(for name: String, _ change: (inout StationMemoryEntry) -> Void) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = StationMemoryMerging.key(for: trimmedName)
        guard !key.isEmpty else { return }

        let timestamp = now()
        let index = entries.firstIndex { StationMemoryMerging.key(for: $0.name) == key }
        var entry = index.map { entries[$0] }
            ?? StationMemoryEntry(name: trimmedName, updatedAt: timestamp)

        change(&entry)
        entry.name = trimmedName
        entry.updatedAt = timestamp

        if entry.note == nil && entry.platform == nil {
            // Держать пустую запись незачем: станция снова «неизвестна».
            if let index { entries.remove(at: index) }
        } else if let index {
            entries[index] = entry
        } else {
            entries.append(entry)
            entries.sort { StationMemoryMerging.key(for: $0.name) < StationMemoryMerging.key(for: $1.name) }
        }

        persist()
    }

    // MARK: Persistence

    nonisolated private static func makeFileURL() -> URL? {
        let manager = FileManager.default
        guard let base = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        if !manager.fileExists(atPath: base.path) {
            try? manager.createDirectory(at: base, withIntermediateDirectories: true)
        }
        return base.appendingPathComponent(StorageKey.stationMemoryFile)
    }

    nonisolated private static func load(from url: URL?) -> [StationMemoryEntry] {
        guard let url, let data = try? Data(contentsOf: url) else { return [] }
        guard let decoded = try? StationMemoryCodec.decode(data) else { return [] }

        // Дубли могли остаться от старых версий: оставляем самую свежую запись.
        var byKey: [String: StationMemoryEntry] = [:]
        for entry in decoded {
            let key = StationMemoryMerging.key(for: entry.name)
            guard !key.isEmpty else { continue }
            if let existing = byKey[key], existing.updatedAt >= entry.updatedAt { continue }
            byKey[key] = entry
        }
        return byKey.values.sorted {
            StationMemoryMerging.key(for: $0.name) < StationMemoryMerging.key(for: $1.name)
        }
    }

    private func persist() {
        guard let fileURL, let data = try? StationMemoryCodec.encode(entries) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
