import Foundation

// MARK: - Cache maintenance

/// Еженедельная уборка кэшей, которые можно пересоздать.
///
/// **Файлы рейса и истории переживают любую уборку.** Они лежат в Application
/// Support / общем App Group контейнере (`TripPersistenceStore`), и этот тип
/// намеренно не знает ни одного пути туда: удаляются только URLCache, кэш
/// геометрии маршрутов и старые файлы во временной папке.
@MainActor
enum CacheMaintenance {

    enum DefaultsKey {
        /// Дата последней автоматической уборки.
        static let lastPurge = "cache.lastPurge"
    }

    /// Интервал автоматической уборки.
    private static let purgeInterval: TimeInterval = 7 * 24 * 60 * 60
    /// Насколько старым должен быть файл во временной папке, чтобы его удалили.
    private static let tempMaxAge: TimeInterval = 7 * 24 * 60 * 60

    /// Имена подпапок в `Caches`, которые держат геометрию маршрутов:
    /// `RouteGeometry` — текущий кэш `RouteGeometryLoader`/`RemoteGeometryProvider`,
    /// остальные — старые/альтернативные имена, чистим на всякий случай.
    private static let geometryDirectoryNames = ["RouteGeometry", "route-geometry", "geometry"]

    /// Автоматическая уборка выполняется не чаще одного раза за запуск.
    private static var didRunThisLaunch = false

    // MARK: Public API

    /// Дата последней уборки (автоматической или ручной), если она была.
    static func lastRunDate() -> Date? {
        UserDefaults.standard.object(forKey: DefaultsKey.lastPurge) as? Date
    }

    /// Убирает кэши, если с прошлой уборки прошло больше недели (или её не было).
    /// Повторный вызов в том же запуске ничего не делает.
    static func runIfNeeded(now: Date = Date()) {
        guard !didRunThisLaunch else { return }
        didRunThisLaunch = true

        guard shouldPurge(now: now) else { return }
        purge(now: now)
    }

    /// Безусловная уборка — для кнопки «Очистить кэш» в настройках.
    static func clearNow() {
        purge(now: Date())
    }

    // MARK: Internals

    private static func shouldPurge(now: Date) -> Bool {
        guard let last = lastRunDate() else { return true }
        return now.timeIntervalSince(last) > purgeInterval
    }

    private static func purge(now: Date) {
        URLCache.shared.removeAllCachedResponses()
        clearGeometryCaches()
        clearTemporaryDirectory()

        // Только после успешной уборки: иначе неудачный запуск отложил бы её на неделю.
        UserDefaults.standard.set(now, forKey: DefaultsKey.lastPurge)
    }

    private static func clearGeometryCaches() {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return
        }
        for name in geometryDirectoryNames {
            removeContents(of: caches.appendingPathComponent(name, isDirectory: true))
        }
    }

    /// Временная папка может быть большой: удаляем только то, что старше недели.
    private static func clearTemporaryDirectory() {
        let fileManager = FileManager.default
        let directory = fileManager.temporaryDirectory
        let cutoff = Date().addingTimeInterval(-tempMaxAge)

        guard let items = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.contentModificationDateKey, .isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return }

        for item in items {
            let values = try? item.resourceValues(forKeys: [.contentModificationDateKey])
            guard let modified = values?.contentModificationDate, modified < cutoff else { continue }
            try? fileManager.removeItem(at: item)
        }
    }

    private static func removeContents(of directory: URL) {
        let fileManager = FileManager.default
        guard let items = try? fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: []
        ) else { return }

        for item in items {
            try? fileManager.removeItem(at: item)
        }
    }
}
