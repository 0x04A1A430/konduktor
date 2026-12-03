import SwiftUI

@main
struct KonduktorApp: App {
    /// Только для быстрых действий с иконки (ярлыки из `project.yml`).
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    @StateObject private var store = TripStore.bootstrap()

    /// Закреплённые расписания — общий экземпляр для списка новых рейсов.
    @StateObject private var pinnedRoutes = PinnedRoutesStore.shared

    /// nil == следовать системной теме.
    @AppStorage(StorageKey.appearance) private var appearanceRaw = Theme.Appearance.system.rawValue

    /// Выбранный язык: он же задаёт локаль на текущую сессию.
    @AppStorage(StorageKey.language) private var languageRaw = AppLanguage.system.rawValue

    /// Палитра акцента: смена в настройках перерисовывает дерево через `.id`.
    @StateObject private var accentObserver = AccentObserver()

    init() {
        // App Group видит выбранный акцент/стекло/тему (виджет, Live Activity).
        SharedDefaultsKey.syncFromStandard()
        // Один раз за запуск: недельная уборка кэшей (рейс и история не трогаются).
        CacheMaintenance.runIfNeeded()
        // Язык пишется в AppleLanguages только при изменении — применится после рестарта.
        AppLanguage.applyFromDefaults()
    }

    var body: some Scene {
        WindowGroup {
            root
                .environmentObject(store)
                .environmentObject(pinnedRoutes)
                .preferredColorScheme(Theme.Appearance.apply(appearanceRaw))
        }
    }

    /// Даты и числа сразу идут выбранной локалью, текст — после рестарта.
    @ViewBuilder
    private var root: some View {
        let language = AppLanguage(rawValue: languageRaw) ?? .system
        if let locale = language.locale {
            RootView()
                .id(accentObserver.choice)
                .environment(\.locale, locale)
        } else {
            RootView()
                .id(accentObserver.choice)
        }
    }
}
