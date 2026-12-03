import UIKit

/// Переключение иконки приложения под выбранный акцент.
///
/// Наборы `AppIcon<Accent>` лежат в `App/Assets.xcassets` и собираются
/// `Tools/make_icon.py`; имена совпадают с `Theme.AccentChoice.rawValue`.
/// Исключение — `.custom`: свой цвет перекрашивает интерфейс, а иконка
/// становится нейтрально-серой (`AppIconGrey`).
/// `CFBundleAlternateIcons` Xcode выводит сам из
/// `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES` в `project.yml`.
@MainActor
enum AppIconChanger {

    /// Имя альтернативного набора для акцента; `nil` — основная иконка.
    static func iconName(for choice: Theme.AccentChoice) -> String? {
        switch choice {
        case .amber: return nil
        case .lavender: return "AppIconLavender"
        case .teal: return "AppIconTeal"
        case .rose: return "AppIconRose"
        case .blue: return "AppIconBlue"
        case .green: return "AppIconGreen"
        case .custom: return "AppIconGrey"
        }
    }

    /// Устройство умеет альтернативные иконки.
    static var isSupported: Bool {
        UIApplication.shared.supportsAlternateIcons
    }

    /// Меняет иконку молча (без системного алерта).
    /// Тот же набор уже стоит — система не трогается.
    static func apply(_ choice: Theme.AccentChoice) {
        guard isSupported else { return }
        let target = iconName(for: choice)
        guard UIApplication.shared.alternateIconName != target else { return }
        UIApplication.shared.setAlternateIconName(target) { _ in }
    }
}
