import SwiftUI
import UIKit

// MARK: - Shortcut types

/// Типы быстрых действий с иконки (должны совпадать с `UIApplicationShortcutItems`
/// в `project.yml`).
enum ShortcutType {
    static let newTrip = "konduktor.newTrip"
    static let history = "konduktor.history"
    static let reverse = "konduktor.reverse"
}

// MARK: - App delegate

/// Минимальный делегат: нужен только для быстрых действий с иконки.
/// SwiftUI-приложение без `SceneDelegate`, поэтому UIKit отдаёт действие сюда.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate {
    /// Действие, полученное до появления `RootView` (холодный старт или ранний вызов).
    /// `RootView` забирает его в `onAppear` / при возврате в `.active`.
    @MainActor static var pendingAction: String?

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // На сценовых приложениях ярлык приходит в connection options (сюда не попадает);
        // на всякий случай читаем классический ключ — для не-сценового запуска.
        if let item = launchOptions?[.shortcutItem] as? UIApplicationShortcutItem {
            AppDelegate.pendingAction = item.type
        }
        // Регистрация обязана случиться до возврата из этого метода: система
        // может стартовать приложение в фоне сразу ради BGAppRefresh.
        BackgroundRefresh.register()
        return true
    }

    func application(
        _ application: UIApplication,
        performActionFor shortcutItem: UIApplicationShortcutItem,
        completionHandler: @escaping (Bool) -> Void
    ) {
        AppDelegate.pendingAction = shortcutItem.type
        // Корень приложения уже жив: применяем сразу, не дожидаясь scenePhase.
        NotificationCenter.default.post(name: .konduktorQuickActionReceived, object: nil)
        completionHandler(true)
    }
}

// MARK: - Handling

@MainActor
enum QuickActions {
    /// Разбирает тип ярлыка и переводит его в состояние стора.
    static func handle(_ type: String?, store: TripStore) {
        guard let type else { return }
        switch type {
        case ShortcutType.newTrip:
            store.isShowingNewTrip = true
        case ShortcutType.history:
            NotificationCenter.default.post(name: .konduktorOpenHistory, object: nil)
        case ShortcutType.reverse:
            if store.canStartReverseTrip {
                store.startReverseTrip()
            } else {
                // Нет завершённого рейса — предлагаем начать новый.
                store.isShowingNewTrip = true
            }
        default:
            break
        }
    }

    /// Забирает отложенное действие и применяет его (или ничего не делает).
    static func consumePending(store: TripStore) {
        guard let type = AppDelegate.pendingAction else { return }
        AppDelegate.pendingAction = nil
        handle(type, store: store)
    }
}

extension Notification.Name {
    /// Делегат получил ярлык: `RootView` забирает `AppDelegate.pendingAction`.
    static let konduktorQuickActionReceived = Notification.Name("konduktor.quickActionReceived")
}
