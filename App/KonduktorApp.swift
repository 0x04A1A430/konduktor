import SwiftUI

@main
struct KonduktorApp: App {
    @StateObject private var store = TripStore.bootstrap()

    /// Закреплённые расписания — общий экземпляр для списка новых рейсов.
    @StateObject private var pinnedRoutes = PinnedRoutesStore.shared

    /// nil == следовать системной теме.
    @AppStorage(StorageKey.appearance) private var appearanceRaw = Theme.Appearance.system.rawValue

    init() {
        // Один раз за запуск: недельная уборка кэшей (рейс и история не трогаются).
        CacheMaintenance.runIfNeeded()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(pinnedRoutes)
                .preferredColorScheme(Theme.Appearance.apply(appearanceRaw))
        }
    }
}
