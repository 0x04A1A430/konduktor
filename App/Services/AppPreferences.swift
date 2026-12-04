import Combine
import Foundation
import SwiftUI
import WidgetKit

// MARK: - Accent

/// Палитра акцента выбирается в настройках и живёт в `UserDefaults`
/// (`StorageKey.accentColor`; пользовательский цвет — `StorageKey.accentCustom`).
/// Само определение — в Shared (`Theme.AccentChoice`), чтобы его видел и
/// Widget-таргет.
typealias AccentChoice = Theme.AccentChoice

// MARK: - Language

/// Язык интерфейса. Пишется в `AppleLanguages`, поэтому применяется
/// только после перезапуска приложения.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case ru
    case en

    var id: String { rawValue }

    /// Заголовок строки настроек (ключ каталога локализации).
    var title: String {
        switch self {
        case .system: return "Системный"
        case .ru: return "Русский"
        case .en: return "English"
        }
    }


    /// Код для `AppleLanguages`; nil — следовать системе.
    var code: String? {
        switch self {
        case .system: return nil
        case .ru: return "ru"
        case .en: return "en"
        }
    }

    /// Локаль для форматирования дат/чисел в текущей сессии.
    var locale: Locale? {
        switch self {
        case .system: return nil
        case .ru: return Locale(identifier: "ru_RU")
        case .en: return Locale(identifier: "en_US")
        }
    }

    /// Сохранённый выбор (не обязательно тот, на котором запущен процесс).
    static var current: AppLanguage {
        let raw = UserDefaults.standard.string(forKey: StorageKey.language) ?? ""
        return AppLanguage(rawValue: raw) ?? .system
    }

    /// Немедленно пишет выбор из настроек (применится после перезапуска).
    func apply() {
        let defaults = UserDefaults.standard
        defaults.set(rawValue, forKey: StorageKey.language)
        Self.write(self, to: defaults)
    }

    /// Записывает выбор в `AppleLanguages`, если он изменился с прошлого запуска.
    /// Живой переключатель не пытаемся делать: язык применится после рестарта.
    static func applyFromDefaults() {
        let defaults = UserDefaults.standard
        let language = AppLanguage(
            rawValue: defaults.string(forKey: StorageKey.language) ?? ""
        ) ?? .system

        guard defaults.string(forKey: StorageKey.languageApplied) != language.rawValue else {
            return
        }

        write(language, to: defaults)
    }

    /// Выбран язык, отличный от языка запущенного процесса → нужен перезапуск.
    static var needsRestartHint: Bool {
        guard let code = current.code else { return false }
        let running = (Locale.preferredLanguages.first ?? "").lowercased()
        return !running.hasPrefix(code)
    }

    /// `AppleLanguages` + отметка «уже применено».
    private static func write(_ language: AppLanguage, to defaults: UserDefaults) {
        if let code = language.code {
            defaults.set([code], forKey: "AppleLanguages")
        } else {
            defaults.removeObject(forKey: "AppleLanguages")
        }
        defaults.set(language.rawValue, forKey: StorageKey.languageApplied)
    }
}

// MARK: - Accent observer

/// Следит за сменой палитры акцента. `Theme.Color.accent*` читают групповое
/// хранилище (`SharedDefaultsKey.store`) при каждом обращении, но SwiftUI о
/// ключе не знает: `KonduktorApp` вешает `.id(observer.identity)` на `RootView`,
/// чтобы всё дерево перерисовалось после выбора в настройках.
/// Настройки пишут в `.standard` через `@AppStorage`, поэтому наблюдатель
/// сначала переносит выбор в App Group — его же читают виджет и Live Activity.
final class AccentObserver: ObservableObject {
    @Published private(set) var choice: Theme.AccentChoice
    /// HEX пользовательского цвета (`Theme.AccentChoice.customHex`).
    /// Меняется вместе с выбором `.custom`, чтобы `.id` перерисовал дерево.
    /// Последнее известное состояние тумблера Live Activity.
    private var liveActivityEnabled = true

    @Published private(set) var customHex: String

    /// Значение для `.id(...)`: у `.custom` `rawValue` не меняется при смене
    /// цвета, поэтому в идентичность входит и HEX.
    var identity: String {
        choice == .custom ? "custom:\(customHex)" : choice.rawValue
    }

    private var token: NSObjectProtocol?

    init() {
        // `.standard` — источник в приложении (настройки пишут только туда),
        // поэтому на старте выбор переносится в App Group поверх старого.
        SharedDefaultsKey.syncFromStandard(overwrite: true)
        choice = Theme.AccentChoice.current
        customHex = Theme.AccentChoice.customHex
        // object: nil — ловим и `.standard` (настройки), и запись в App Group.
        token = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            SharedDefaultsKey.syncFromStandard(overwrite: true)
            let next = Theme.AccentChoice.current
            let nextHex = Theme.AccentChoice.customHex
            if next != self.choice || nextHex != self.customHex {
                self.choice = next
                self.customHex = nextHex
                // Домашний виджет перерисуется сразу, не ждём timeline.
                WidgetCenter.shared.reloadAllTimelines()
                // Уже показанная Live Activity сама не перерисуется: отправляем
                // ей свежий контент, чтобы баннер и Dynamic Island взяли новый
                // акцент. Тихий вызов: нет активности — ничего не происходит.
                LiveActivityBridge.refreshAppearance()
            }

            // Тумблеры в «Внешнем виде»: выключили Live Activity — снимаем
            // активность сразу; включили обратно — возвращаем её из последнего
            // состояния рейса.
            let liveOn = (UserDefaults.standard.object(forKey: StorageKey.liveActivityEnabled) as? Bool) ?? true
            if liveOn != self.liveActivityEnabled {
                self.liveActivityEnabled = liveOn
                if liveOn {
                    LiveActivityBridge.refreshAppearance()
                } else {
                    LiveActivityBridge.end()
                }
            }
        }
    }

    deinit {
        if let token {
            NotificationCenter.default.removeObserver(token)
        }
    }
}
