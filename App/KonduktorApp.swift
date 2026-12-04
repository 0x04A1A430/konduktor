import ActivityKit
import SwiftUI

@main
struct KonduktorApp: App {
    /// Только для быстрых действий с иконки (ярлыки из `project.yml`).
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @StateObject private var store: TripStore

    /// Учёт вагона: живёт рядом с рейсом и хранит отметки по его `id`.
    @StateObject private var checks: ChecklistStore

    /// Закреплённые расписания — общий экземпляр для списка новых рейсов.
    @StateObject private var pinnedRoutes = PinnedRoutesStore.shared

    /// Память станций: общий экземпляр, его же читает `TripStore` при старте рейса.
    @StateObject private var stationMemory = StationMemoryStore.shared

    /// nil == следовать системной теме.
    @AppStorage(StorageKey.appearance) private var appearanceRaw = Theme.Appearance.system.rawValue

    /// Выбранный язык: он же задаёт локаль на текущую сессию.
    @AppStorage(StorageKey.language) private var languageRaw = AppLanguage.system.rawValue

    /// Палитра акцента: смена в настройках перерисовывает дерево через `.id`.
    @StateObject private var accentObserver = AccentObserver()

    init() {
        let trips = TripStore.bootstrap()
        _store = StateObject(wrappedValue: trips)
        // Демо-рейс не пишет отметки на диск: он живёт только в памяти.
        _checks = StateObject(
            wrappedValue: ChecklistStore(trips: trips, persistence: !trips.demoFlags.demo)
        )

        // App Group видит выбранный акцент/стекло/тему (виджет, Live Activity).
        SharedDefaultsKey.syncFromStandard()
        // Один раз за запуск: недельная уборка кэшей (рейс и история не трогаются).
        CacheMaintenance.runIfNeeded()
        // Активность прошлой сборки держит старую вёрстку в острове: раз на
        // новую сборку гасим все, иначе обновлённый layout не появится.
        Self.endActivitiesOncePerBuild()
        // Язык пишется в AppleLanguages только при изменении — применится после рестарта.
        AppLanguage.applyFromDefaults()
    }

    var body: some Scene {
        WindowGroup {
            root
                .environmentObject(store)
                .environmentObject(checks)
                .environmentObject(pinnedRoutes)
                .environmentObject(stationMemory)
                .preferredColorScheme(Theme.Appearance.apply(appearanceRaw))
        }
    }

    /// Гасит активности, оставшиеся от прошлой сборки: в блокировке система
    /// переиспользует их вёрстку, и остров остаётся широким со старой
    /// раскладкой. Один раз на номер сборки.
    private static func endActivitiesOncePerBuild() {
        guard #available(iOS 16.2, *) else { return }
        let version = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
        let key = "la.endedForBuild"
        guard UserDefaults.standard.string(forKey: key) != version else { return }
        Task {
            for activity in Activity<TripActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            UserDefaults.standard.set(version, forKey: key)
        }
    }

    /// Даты и числа сразу идут выбранной локалью, текст — после рестарта.
    @ViewBuilder
    private var root: some View {
        let language = AppLanguage(rawValue: languageRaw) ?? .system
        if let locale = language.locale {
            RootView()
                .id(accentObserver.identity)
                .environment(\.locale, locale)
        } else {
            RootView()
                .id(accentObserver.identity)
        }
    }
}
