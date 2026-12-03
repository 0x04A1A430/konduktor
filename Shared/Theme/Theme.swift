import SwiftUI
import UIKit

// MARK: - Hex

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        let r = Double((hex >> 16) & 0xFF) / 255
        let g = Double((hex >> 8) & 0xFF) / 255
        let b = Double(hex & 0xFF) / 255
        self.init(.sRGB, red: r, green: g, blue: b, opacity: opacity)
    }
}

// MARK: - Adaptive color

/// Цвет, который сам переключается между светлой и тёмной схемой
/// (UIColor dynamic provider, iOS 13+, работает и в виджете).
func adaptiveColor(
    light: UInt32, lightAlpha: Double = 1,
    dark: UInt32, darkAlpha: Double = 1
) -> Color {
    Color(UIColor { traits in
        let isDark = traits.userInterfaceStyle == .dark
        let hex = isDark ? dark : light
        let alpha = isDark ? darkAlpha : lightAlpha
        return UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: CGFloat(alpha)
        )
    })
}

// MARK: - Shared defaults

/// Ключи `UserDefaults`, которые читает Shared-код: Widget-таргет собирает
/// `Shared/`, но не видит `App/Services/AppStorageKeys.swift`.
/// Держать в синхроне с `StorageKey.accentColor` и `StorageKey.glassEnabled`.
enum SharedDefaultsKey {
    /// App Group приложения: тот же контейнер, из которого читает виджет.
    static let appGroup = "group.ru.konduktor.app"

    /// Выбранная палитра акцента (`Theme.AccentChoice.rawValue`).
    static let accentColor = "display.accent"
    /// Пользовательский акцент, `#RRGGBB` (читается только при
    /// `display.accent == "custom"`).
    static let accentCustom = "display.accentCustom"
    /// Тумблер liquid glass (по умолчанию включён).
    static let glassEnabled = "display.glass"
    /// Тема интерфейса (`Theme.Appearance.rawValue`) — копируется ради виджета.
    static let appearance = "display.appearance"

    /// Единое хранилище для приложения, виджета и Live Activity.
    /// Без App Group (тесты, preview, сборка без entitlement) — `.standard`:
    /// приложение тогда не теряет выбор, а цвет в Live Activity всё равно
    /// приезжает в контенте (`ContentState.accentHex`), а не из группы.
    /// Кэш в статике: `Theme.Color.accent` читается на каждый рендер.
    private static let groupStore: UserDefaults = {
        UserDefaults(suiteName: appGroup) ?? .standard
    }()

    static var store: UserDefaults { groupStore }

    /// Переносит выбор из `.standard` в групповое хранилище.
    /// По умолчанию — только недостающие ключи; `overwrite` — после смены
    /// в настройках (настройки пишут в `.standard` через `@AppStorage`).
    static func syncFromStandard(overwrite: Bool = false) {
        let standard = UserDefaults.standard
        let group = store
        guard group !== standard else { return }

        for key in [accentColor, accentCustom, glassEnabled, appearance] {
            guard let value = standard.object(forKey: key) else { continue }
            if let current = group.object(forKey: key) {
                if !overwrite { continue }
                if (current as? NSObject)?.isEqual(value) == true { continue }
            }
            group.set(value, forKey: key)
        }
    }

    /// Значение из группового хранилища, если его нет — из `.standard`.
    static func object(forKey key: String) -> Any? {
        let group = store
        if let value = group.object(forKey: key) { return value }
        return UserDefaults.standard.object(forKey: key)
    }

    /// Строка из группового хранилища с откатом на `.standard`.
    static func string(forKey key: String) -> String? {
        object(forKey: key) as? String
    }

    /// Флаг из группового хранилища с откатом на `.standard`.
    static func bool(forKey key: String, default fallback: Bool) -> Bool {
        object(forKey: key) as? Bool ?? fallback
    }
}

// MARK: - Theme

/// v6 «Card-based · Material 3 · Liquid Glass».
/// Структура Material 3 (роли цвета, контейнеры поверхности, elevation без теней),
/// плотные метрики и тёмная схема по умолчанию. Карточка = `surfaceContainer`
/// + 1pt `outlineVariant` + r16. Стекло только у плавающих контролов на iOS 26.
/// Все цвета приложения живут только здесь.
enum Theme {

    enum Color {
        // MARK: Поверхности (M3 surfaceContainer*)

        /// Фон экрана = surfaceContainerLowest / background.
        static let bg = adaptiveColor(light: 0xF5F4F7, dark: 0x141518)
        /// Карточки нижнего уровня = surfaceContainerLow.
        static let bgSecondary = adaptiveColor(light: 0xFBFAFD, dark: 0x1A1B1F)
        /// Контейнер поверхности (карточка по умолчанию) = surfaceContainer.
        static let elevated = adaptiveColor(light: 0xFAF9FC, dark: 0x1F2025)
        /// Выбранная строка / сегмент = surfaceContainerHigh.
        static let selected = adaptiveColor(light: 0xEFECF3, dark: 0x25262D)
        /// Самая заметная нейтральная плашка, состояние нажатия = surfaceContainerHighest.
        static let surfaceSubtle = adaptiveColor(light: 0xE7E4EC, dark: 0x2B2C34)
        /// Контур, 1pt: кнопки, поля, сегменты = outline.
        static let border = adaptiveColor(light: 0xDCD9E2, dark: 0x3A3C45)
        /// Волосяная граница карточек и разделители строк = outlineVariant.
        static let borderSubtle = adaptiveColor(light: 0xE8E5ED, dark: 0x282A31)
        /// Заливка полей ввода: белая в светлой, контейнер в тёмной.
        static let field = adaptiveColor(light: 0xFDFCFE, dark: 0x1E1F24)
        /// «Утопленная» плашка: дорожка сегментов, слоты, вложенные зоны.
        static let inset = adaptiveColor(light: 0xECE9F1, dark: 0x101113)
        /// Мягкая тень только у шторок и всплывающих подсказок.
        static let shadowSoft = adaptiveColor(
            light: 0x000000, lightAlpha: 0.08,
            dark: 0x000000, darkAlpha: 0.25
        )

        // MARK: Совместимость с прежними именами ролей

        /// Фон верх экрана = bg.
        static let bgTop = bg
        /// Низ экрана = bgSecondary.
        static let bgBottom = bgSecondary
        /// Панель = elevated.
        static let surface = elevated
        /// Выбранное = selected.
        static let surface2 = selected
        /// Карточка = bgSecondary.
        static let surface3 = bgSecondary
        /// Самая тихая линия = borderSubtle.
        static let surface4 = borderSubtle
        /// Вложенный блок на поверхности.
        static let raised = bgSecondary
        /// Шторка = elevated.
        static let sheet = elevated
        /// Контур панелей = border.
        static let outline = border
        /// Контур кнопок и полей.
        static let stroke = border
        /// Волосяная линия карточек.
        static let line = borderSubtle
        /// Разделитель строк.
        static let divider = borderSubtle
        /// Разделитель строк (старое имя).
        static let separator = borderSubtle
        /// Тонкая линия акцентной направляющей.
        static let borderStrong = border

        // MARK: Легаси-свечения (плоские тона, без градиентов)

        /// Оставлено для совместимости: плоский слабый акцент, не ореол.
        static var glowAccent: SwiftUI.Color { accent.opacity(0.04) }
        /// Оставлено для совместимости: плоский нейтральный тон.
        static let glowBlue = adaptiveColor(
            light: 0x5E6069, lightAlpha: 0.03,
            dark: 0xA7A9B4, darkAlpha: 0.03
        )

        // MARK: Текст

        static let textPrimary = adaptiveColor(light: 0x1B1C21, dark: 0xEDEBEF)
        static let textSecondary = adaptiveColor(light: 0x5E6069, dark: 0xA7A9B4)
        static let textTertiary = adaptiveColor(light: 0x8B8E99, dark: 0x71737E)

        // MARK: Акцент

        /// Выбранная пользователем палитра (по умолчанию янтарь).
        static var accentChoice: AccentChoice { AccentChoice.current }

        /// Основной акцент (primary) выбранной палитры.
        static var accent: SwiftUI.Color { accentChoice.dynamicColor }
        /// Акцент под пальцем (pressed primary).
        static var accentPressed: SwiftUI.Color { accentChoice.dynamicPressed }
        /// Тихая акцентная заливка: чипы, выбранные строки (primaryContainer).
        static var accentSubtle: SwiftUI.Color { accentChoice.dynamicSoft }
        /// Акцент для текста и иконок на фоне (onPrimaryContainer).
        static var accentText: SwiftUI.Color { accentChoice.dynamicInk }
        /// Акцент в выключенном состоянии.
        static var accentDisabled: SwiftUI.Color { accentChoice.dynamicDisabled }
        /// Нейтральный выключенный тон.
        static let disabled = adaptiveColor(light: 0xC7C5CD, dark: 0x3A3C44)
        /// Подпись на акцентной заливке (onPrimary).
        static var onAccent: SwiftUI.Color { accentChoice.dynamicOnFill }

        /// Акцентная «вода» — синоним accentSubtle (сплошная заливка).
        static var accentSoft: SwiftUI.Color { accentSubtle }
        /// Синоним accentSubtle для заливок-подсветок.
        static var wash: SwiftUI.Color { accentSubtle }
        /// Цвет полосы у текущей строки.
        static var bar: SwiftUI.Color { accent }

        // MARK: Статусы

        static let ok = adaptiveColor(light: 0x2F7A55, dark: 0x8FC6A5)
        static let okSoft = adaptiveColor(
            light: 0x2F7A55, lightAlpha: 0.12,
            dark: 0x8FC6A5, darkAlpha: 0.12
        )
        static let warning = adaptiveColor(light: 0x8A6430, dark: 0xD9B07A)
        static let warningSoft = adaptiveColor(
            light: 0x8A6430, lightAlpha: 0.12,
            dark: 0xD9B07A, darkAlpha: 0.12
        )
        static let error = adaptiveColor(light: 0xA8443F, dark: 0xDE938C)
        static let errorSoft = adaptiveColor(
            light: 0xA8443F, lightAlpha: 0.12,
            dark: 0xDE938C, darkAlpha: 0.12
        )
        static let info = adaptiveColor(light: 0x3F6E96, dark: 0x9DBBD8)
        static let infoSoft = adaptiveColor(
            light: 0x3F6E96, lightAlpha: 0.12,
            dark: 0x9DBBD8, darkAlpha: 0.12
        )
        /// Старое имя ошибки.
        static let late = error
        static let lateSoft = errorSoft

        // MARK: Роли M3 (алиасы, имена экранов не менялись)

        /// primary = accent: акцент выбранной палитры.
        static var primary: SwiftUI.Color { accent }
        /// Текст и иконки на primary.
        static var onPrimary: SwiftUI.Color { onAccent }
        /// primaryContainer: акцент 16% — тональные кнопки, выбранные чипы.
        static var primaryContainer: SwiftUI.Color { accentSubtle }
        /// Текст на primaryContainer.
        static var onPrimaryContainer: SwiftUI.Color { accentText }

        /// secondary: нейтральный поддерживающий тон.
        static let secondary = textSecondary
        static let onSecondary = bgSecondary
        static let secondaryContainer = surfaceSubtle
        static let onSecondaryContainer = textPrimary

        /// tertiary: самый тихий нейтральный тон.
        static let tertiary = textTertiary
        static let onTertiary = bgSecondary
        static let tertiaryContainer = surfaceSubtle
        static let onTertiaryContainer = textSecondary

        /// Контейнеры поверхности (M3): от фона к самой заметной плашке.
        static let surfaceContainerLowest = bg
        static let surfaceContainerLow = bgSecondary
        static let surfaceContainer = elevated
        static let surfaceContainerHigh = selected
        static let surfaceContainerHighest = surfaceSubtle

        /// Контур 1pt всех карточек и полей.
        static let outlineVariant = borderSubtle
        /// Контейнер ошибки: красный 12%.
        static let errorContainer = errorSoft
        static var onError: SwiftUI.Color { onAccent }

        // MARK: Тени (только шторки и диалоги)

        /// Основная мягкая тень: black .08 светлая, .25 тёмная.
        static let elevatedShadow = shadowSoft
        /// Плотная тень у кромки.
        static let elevatedShadowTight = adaptiveColor(
            light: 0x000000, lightAlpha: 0.04,
            dark: 0x000000, darkAlpha: 0.14
        )

        /// Совместимость: у героя больше нет тени.
        static let heroShadow = adaptiveColor(
            light: 0x000000, lightAlpha: 0,
            dark: 0x000000, darkAlpha: 0
        )
    }

    enum Space {
        /// Шаг сетки.
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 10
        static let l: CGFloat = 12
        static let xl: CGFloat = 16
        static let xxl: CGFloat = 20
        static let xxxl: CGFloat = 24
        /// Боковое поле страницы.
        static let screen: CGFloat = 14
        /// Внутренние поля карточки.
        static let card: CGFloat = 12
        /// Между смысловыми блоками.
        static let block: CGFloat = 10
        /// Между строками внутри блока.
        static let row: CGFloat = 10
        /// Зазор между карточками в столбце.
        static let gap: CGFloat = 8
        /// Зазор внутри плотной строки (иконка ↔ текст ↔ значение).
        static let inline: CGFloat = 6
    }

    enum Radius {
        static let xs: CGFloat = 3
        /// Чипы и мелкие бейджи.
        static let sm: CGFloat = 8
        /// Дорожка сегментов.
        static let md: CGFloat = 10
        static let lg: CGFloat = 12
        /// Кнопки и тональные контролы.
        static let xl: CGFloat = 14
        /// Крупная карточка.
        static let xxl: CGFloat = 20
        /// Карточка / панель.
        static let card: CGFloat = 16
        /// Герой-панель и шторка.
        static let hero: CGFloat = 20
        /// Вложенный блок.
        static let inner: CGFloat = 12
        static let button: CGFloat = 14
        /// Чип статуса.
        static let chip: CGFloat = 8
        /// Поле ввода.
        static let field: CGFloat = 12
        static let sheet: CGFloat = 20
        static let dialog: CGFloat = 24
        static let full: CGFloat = 999
    }

    /// Метрики, которые нельзя выразить шрифтом: трекинг и высоты элементов.
    enum Metric {
        /// Трекинг мелких капс-подписей.
        static let captionTracking: CGFloat = 0.6
        /// Трекинг заголовков секций (капс-лейбл).
        static let sectionTracking: CGFloat = 0.6
        static let buttonHeight: CGFloat = 44
        static let fieldHeight: CGFloat = 44
        static let chipHeight: CGFloat = 26
        /// Строка списка.
        static let rowHeight: CGFloat = 48
        /// Строка настроек: 18pt иконка, контрол справа.
        static let settingsRow: CGFloat = 48
        static let settingsIconInset: CGFloat = 18
        static let floatingBarHeight: CGFloat = 60
        static let iconBadge: CGFloat = 28
        /// Расстояние между смысловыми секциями экрана.
        static let sectionGap: CGFloat = 12
        /// Тонкая вертикальная направляющая таймлайна в плотных списках.
        static let railWidth: CGFloat = 16
        /// Ширина колонки времени/метки в плотной строке.
        static let timeColumn: CGFloat = 44
        /// Высота плотной строки данных.
        static let denseRow: CGFloat = 40
        /// Высота строки маршрута.
        static let routeRowHeight: CGFloat = 48
        /// Внутреннее поле карточки.
        static let cardPadding: CGFloat = 12
        /// Высота дорожки сегментированного контрола.
        static let segmentHeight: CGFloat = 32
        /// Поперечник плавающего контрола (кнопка карты, пилюля таймера).
        static let controlDiameter: CGFloat = 40
        /// Волосяная линия: 0.5 намеренно, одинаково на 2x и 3x,
        /// без обращений к UIScreen (важно для Widget-таргета).
        static let hairline: CGFloat = 0.5
    }

    /// SF Pro, всё — `.system(size:weight:)` без rounded-дизайна.
    /// Цифры времени и данных — monospacedDigit.
    enum Typo {
        /// Главный таймер: 46 / 600 mono.
        static let hero = Font.system(size: 54, weight: .semibold).monospacedDigit()
        /// Тот же размер для крупного таймера на широких экранах.
        static let timerLarge = Font.system(size: 54, weight: .semibold).monospacedDigit()
        /// Компактный таймер: 28 / 600 mono.
        static let timerCompact = Font.system(size: 34, weight: .semibold).monospacedDigit()
        /// h1 26 / 600 — номер поезда, заголовки экранов.
        static let largeTitle = Font.system(size: 26, weight: .semibold)
        /// h2 20 / 600.
        static let title1 = Font.system(size: 20, weight: .semibold)
        /// h2 20 / 600.
        static let title = Font.system(size: 20, weight: .semibold)
        /// h3 16 / 600.
        static let headline = Font.system(size: 16, weight: .semibold)
        static let body = Font.system(size: 14, weight: .regular)
        static let callout = Font.system(size: 13, weight: .regular)
        static let subhead = Font.system(size: 13, weight: .regular)
        /// Заголовок секции предложением: 13 / 600.
        static let sectionTitle = Font.system(size: 13, weight: .semibold)
        static let footnote = Font.system(size: 12, weight: .regular)
        /// Мелкая капс-подпись: 11 / 500 (uppercase и трекинг вешает view).
        static let caption = Font.system(size: 11, weight: .medium)
        /// Мелкий текст без капса: 10 / 400.
        static let micro = Font.system(size: 10, weight: .regular)
        static let caption2 = Font.system(size: 10, weight: .regular)
        /// Время и данные: 13 / 600 mono.
        static let time = Font.system(size: 13, weight: .semibold).monospacedDigit()
        static let monoSmall = Font.system(size: 11, weight: .semibold).monospacedDigit()
        /// Табличное число: 13 / 600 mono.
        static let data = Font.system(size: 13, weight: .semibold).monospacedDigit()
        /// Подпись кнопок: 14 / 600.
        static let button = Font.system(size: 14, weight: .semibold)
    }

    /// Настройка темы в приложении.
    enum Appearance: String, CaseIterable, Identifiable {
        case system
        case light
        case dark

        var id: String { rawValue }

        var title: String {
            switch self {
            case .system: return "Системная"
            case .light: return "Светлая"
            case .dark: return "Тёмная"
            }
        }

        var colorScheme: ColorScheme? {
            switch self {
            case .system: return nil
            case .light: return .light
            case .dark: return .dark
            }
        }

        /// Значение из хранилища ("system"/"light"/"dark") → схема.
        static func apply(_ raw: String) -> ColorScheme? {
            Appearance(rawValue: raw)?.colorScheme
        }
    }

    /// Палитра акцента. Выбирается в настройках и живёт в `UserDefaults`
    /// (`display.accent`); всё семейство `Theme.Color.accent*` читает её.
    /// Пары подобраны под M3 primary: насыщенный тон в светлой схеме,
    /// светлый — в тёмной.
    enum AccentChoice: String, CaseIterable, Identifiable {
        case amber
        case lavender
        case teal
        case rose
        case blue
        case green
        /// Пользовательский цвет: вся палитра выводится из `customHex`.
        case custom

        var id: String { rawValue }

        var title: String {
            switch self {
            case .amber: return "Янтарный"
            case .lavender: return "Лавандовый"
            case .teal: return "Бирюзовый"
            case .rose: return "Розовый"
            case .blue: return "Синий"
            case .green: return "Зелёный"
            case .custom: return "Свой цвет"
            }
        }

        /// Значение из хранилища; янтарь, если ничего не выбрано.
        /// `"custom"` → `.custom` (цвет берётся из `customHex`).
        static var current: AccentChoice {
            let raw = SharedDefaultsKey.string(forKey: SharedDefaultsKey.accentColor) ?? ""
            return AccentChoice(rawValue: raw) ?? .amber
        }

        // MARK: Свой цвет

        /// Янтарь — значение по умолчанию для `.custom`.
        static let customDefaultHex = "#E3B267"

        /// HEX пользовательского акцента, `#RRGGBB`. Читает и пишет App Group
        /// (его видят виджет и Live Activity). Сеттер синхронизирует `.standard`
        /// → группу и полагается на `UserDefaults.didChangeNotification`:
        /// `AccentObserver` ловит его, перерисовывает дерево и обновляет
        /// виджет + Dynamic Island. Невалидная строка → янтарь.
        static var customHex: String {
            get {
                let raw = SharedDefaultsKey.string(forKey: SharedDefaultsKey.accentCustom) ?? ""
                return normalizedHex(raw) ?? customDefaultHex
            }
            set {
                let value = normalizedHex(newValue) ?? customDefaultHex
                SharedDefaultsKey.syncFromStandard()
                UserDefaults.standard.set(value, forKey: SharedDefaultsKey.accentCustom)
                SharedDefaultsKey.store.set(value, forKey: SharedDefaultsKey.accentCustom)
            }
        }

        /// Цвет из строки `#RRGGBB` (принимает и `RRGGBB`, и `#RGB`);
        /// `nil` — строка не похожа на HEX.
        static func color(fromHex hex: String) -> SwiftUI.Color? {
            guard let value = rgbValue(fromHex: hex) else { return nil }
            return SwiftUI.Color(hex: value)
        }

        /// `#RRGGBB` в верхнем регистре; `nil` — не HEX.
        static func normalizedHex(_ raw: String) -> String? {
            guard let value = rgbValue(fromHex: raw) else { return nil }
            return hex(value)
        }

        /// `#RGB` / `#RRGGBB` → 0xRRGGBB.
        static func rgbValue(fromHex hex: String) -> UInt32? {
            var body = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if body.hasPrefix("#") { body.removeFirst() }
            if body.count == 3 {
                body = body.map { "\($0)\($0)" }.joined()
            }
            guard body.count == 6, let value = UInt32(body, radix: 16) else { return nil }
            return value
        }

        /// Производная палитра `.custom` из одного HEX.
        ///
        /// - `base`      — сам цвет;
        /// - `pressed`   — затемнён на 12 % (каждый канал × 0.88);
        /// - `textDark`  — 70 % к белому: c + (1 − c) × 0.70 (тёмная схема);
        /// - `textLight` — 30 % к чёрному: c × 0.70 (светлая схема);
        /// - `ink`       — чёрный или белый по WCAG-яркости базы
        ///                 (чёрный, если L > 0.179 — порог контраста 4.5:1);
        /// - `disabled`  — 40 % к собственной серости
        ///                 (luma = 0.2126R + 0.7152G + 0.0722B).
        ///
        /// База, pressed и disabled одинаковы в обеих схемах: пользователь
        /// выбирает один цвет, а не пару; от схемы зависит только текст.
        private struct CustomTones {
            let base: UInt32
            let pressed: UInt32
            let ink: UInt32
            let textLight: UInt32
            let textDark: UInt32
            let disabled: UInt32
        }

        private static var customTones: CustomTones {
            let value = rgbValue(fromHex: customHex) ?? 0xE3B267
            let r = Double((value >> 16) & 0xFF) / 255
            let g = Double((value >> 8) & 0xFF) / 255
            let b = Double(value & 0xFF) / 255

            func pack(_ r: Double, _ g: Double, _ b: Double) -> UInt32 {
                func channel(_ c: Double) -> UInt32 {
                    UInt32((min(max(c, 0), 1) * 255).rounded())
                }
                return (channel(r) << 16) | (channel(g) << 8) | channel(b)
            }

            let luma = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let luminance = 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
            let ink: UInt32 = luminance > 0.179 ? 0x000000 : 0xFFFFFF

            return CustomTones(
                base: value,
                pressed: pack(r * 0.88, g * 0.88, b * 0.88),
                ink: ink,
                textLight: pack(r * 0.70, g * 0.70, b * 0.70),
                textDark: pack(
                    r + (1 - r) * 0.70,
                    g + (1 - g) * 0.70,
                    b + (1 - b) * 0.70
                ),
                disabled: pack(
                    r + (luma - r) * 0.40,
                    g + (luma - g) * 0.40,
                    b + (luma - b) * 0.40
                )
            )
        }

        /// Линеаризация sRGB для WCAG-яркости.
        private static func linear(_ channel: Double) -> Double {
            channel <= 0.03928
                ? channel / 12.92
                : pow((channel + 0.055) / 1.055, 2.4)
        }

        // MARK: Палитра

        /// (светлая схема, тёмная схема)
        private var tone: (light: UInt32, dark: UInt32) {
            switch self {
            case .amber: return (0x96631A, 0xE3B267)
            case .lavender: return (0x6B4C9A, 0xBBA4F0)
            case .teal: return (0x1F6F6B, 0x6FD3CB)
            case .rose: return (0xA33B5C, 0xC2556F)
            case .blue: return (0x3B4C9E, 0x5F78C8)
            case .green: return (0x3F6B4A, 0x8FC49B)
            case .custom:
                let tones = Self.customTones
                return (tones.base, tones.base)
            }
        }

        private var pressedTone: (light: UInt32, dark: UInt32) {
            switch self {
            case .amber: return (0x7E5215, 0xEEC079)
            case .lavender: return (0x593D84, 0xC9B6F5)
            case .teal: return (0x175B58, 0x8ADFD8)
            case .rose: return (0x8B2F4C, 0xCB5F7A)
            case .blue: return (0x2F3D82, 0x6B84D0)
            case .green: return (0x355B3F, 0x9ED1A9)
            case .custom:
                let tones = Self.customTones
                return (tones.pressed, tones.pressed)
            }
        }

        private var textTone: (light: UInt32, dark: UInt32) {
            switch self {
            case .amber: return (0x7C4E12, 0xEFCB92)
            case .lavender: return (0x523A78, 0xD6C7FA)
            case .teal: return (0x155250, 0xA5E8E2)
            case .rose: return (0x7C2A45, 0xF8C6D4)
            case .blue: return (0x2B3873, 0xC6D1F9)
            case .green: return (0x30573B, 0xA9D6B3)
            case .custom:
                let tones = Self.customTones
                return (tones.textLight, tones.textDark)
            }
        }

        private var onFillTone: (light: UInt32, dark: UInt32) {
            switch self {
            case .amber: return (0xFFFDF8, 0x241703)
            case .lavender: return (0xFFFBFF, 0x1D1233)
            case .teal: return (0xF6FFFE, 0x0A2422)
            case .rose: return (0xFFF9FB, 0xFFF9FB)
            case .blue: return (0xF9FAFF, 0xF9FAFF)
            case .green: return (0xF7FCF8, 0x102414)
            case .custom:
                let ink = Self.customTones.ink
                return (ink, ink)
            }
        }

        private var disabledTone: (light: UInt32, dark: UInt32) {
            switch self {
            case .amber: return (0xC7A97C, 0x6B5B44)
            case .lavender: return (0xB6A6D2, 0x5B4C7A)
            case .teal: return (0x9AC4C1, 0x3F5D5A)
            case .rose: return (0xD2A2B1, 0x6B4150)
            case .blue: return (0xA6AFD2, 0x4A5580)
            case .green: return (0xA2BEAA, 0x4E6B57)
            case .custom:
                let disabled = Self.customTones.disabled
                return (disabled, disabled)
            }
        }

        private static func resolve(
            _ pair: (light: UInt32, dark: UInt32),
            _ scheme: ColorScheme
        ) -> SwiftUI.Color {
            SwiftUI.Color(hex: scheme == .dark ? pair.dark : pair.light)
        }

        // MARK: Цвета для конкретной схемы

        /// Основной тон (primary).
        func color(for scheme: ColorScheme) -> SwiftUI.Color {
            Self.resolve(tone, scheme)
        }

        /// Тон под пальцем (pressed primary).
        func pressed(for scheme: ColorScheme) -> SwiftUI.Color {
            Self.resolve(pressedTone, scheme)
        }

        /// 16% основного тона (у `.custom` — 12%, как задано для своего цвета):
        /// тональные кнопки, выбранные чипы (primaryContainer).
        func soft(for scheme: ColorScheme) -> SwiftUI.Color {
            color(for: scheme).opacity(self == .custom ? 0.12 : 0.16)
        }

        /// Читаемый текст на сплошной акцентной заливке (onPrimary).
        func ink(for scheme: ColorScheme) -> SwiftUI.Color {
            Self.resolve(onFillTone, scheme)
        }

        /// Читаемый текст на 16% подложке (onPrimaryContainer).
        func text(for scheme: ColorScheme) -> SwiftUI.Color {
            Self.resolve(textTone, scheme)
        }

        /// Выключенный акцент.
        func disabled(for scheme: ColorScheme) -> SwiftUI.Color {
            Self.resolve(disabledTone, scheme)
        }

        // MARK: Динамические цвета для `Theme.Color` (сами следят за схемой)

        var dynamicColor: SwiftUI.Color {
            adaptiveColor(light: tone.light, dark: tone.dark)
        }

        var dynamicPressed: SwiftUI.Color {
            adaptiveColor(light: pressedTone.light, dark: pressedTone.dark)
        }

        /// 16% заливки; в светлой схеме чуть тише — как было у янтаря.
        /// У `.custom` — 12% в обеих схемах.
        var dynamicSoft: SwiftUI.Color {
            if self == .custom {
                return adaptiveColor(
                    light: tone.light, lightAlpha: 0.12,
                    dark: tone.dark, darkAlpha: 0.12
                )
            }
            return adaptiveColor(
                light: tone.light, lightAlpha: 0.14,
                dark: tone.dark, darkAlpha: 0.16
            )
        }

        /// Текст на акцентной заливке (onPrimary).
        var dynamicOnFill: SwiftUI.Color {
            adaptiveColor(light: onFillTone.light, dark: onFillTone.dark)
        }

        /// Текст на 16% подложке (onPrimaryContainer).
        var dynamicInk: SwiftUI.Color {
            adaptiveColor(light: textTone.light, dark: textTone.dark)
        }

        var dynamicDisabled: SwiftUI.Color {
            adaptiveColor(light: disabledTone.light, dark: disabledTone.dark)
        }

        // MARK: API выбора (светлая / тёмная схема)

        /// Основной тон в тёмной схеме.
        var color: SwiftUI.Color { SwiftUI.Color(hex: tone.dark) }

        /// Основной тон в светлой схеме.
        var lightColor: SwiftUI.Color { SwiftUI.Color(hex: tone.light) }

        /// Подпись на акцентной заливке: тёмная краска у светлых тонов
        /// (янтарь/лаванда/бирюза), белая — у розового и синего.
        var onColor: SwiftUI.Color {
            adaptiveColor(light: onFillTone.light, dark: onFillTone.dark)
        }

        // MARK: HEX для контента Live Activity

        /// Основной тон в тёмной схеме строкой `#RRGGBB`. Экран блокировки и
        /// Dynamic Island всегда тёмные, поэтому в контент едет именно `dark`.
        /// Строка, а не цвет: контент сериализуется ActivityKit и должен
        /// читаться в расширении без App Group.
        var colorHex: String { Self.hex(tone.dark) }

        /// Подпись на акцентной заливке в тёмной схеме, `#RRGGBB`.
        var onColorHex: String { Self.hex(onFillTone.dark) }

        /// Страховка от пустой строки в контенте: невалидный HEX → янтарь.
        static func hex(_ value: UInt32) -> String {
            String(format: "#%06X", value)
        }
    }

    /// Заливки поверхностей. Только плоскости, ни одного градиента.
    enum Fill {
        /// Карточка: контейнер поверхности.
        static var card: SwiftUI.Color { Theme.Color.surfaceContainer }

        /// Плоская база героя.
        static var heroBase: SwiftUI.Color { Theme.Color.surfaceContainer }

        /// Герой — такая же ровная карточка, без ореола.
        static var hero: SwiftUI.Color { Theme.Color.surfaceContainer }
    }

    // MARK: - Liquid Glass (только плавающее стекло iOS 26)

    /// Стекло разрешено M3 только там, где контрол «парит» над контентом:
    /// сегментированные контролы, полоска-грабер шторки, кнопки на карте.
    /// Карточки, строки, поля и тело шторки стекла не получают никогда.
    enum Glass {
        /// Фон плавающего контрола: `glassEffect` на iOS 26,
        /// ниже — surfaceContainer + 1pt outlineVariant.
        static func controls<S: InsettableShape>(
            in shape: S,
            interactive: Bool = true
        ) -> GlassControlsModifier<S> {
            GlassControlsModifier(shape: shape, interactive: interactive)
        }

        /// Полоска-грабер шторки: стеклянная капсула 36×5.
        static func grabber(width: CGFloat = 36) -> GlassGrabber {
            GlassGrabber(width: width)
        }
    }
}

// MARK: - Glass controls

/// Плавающий контрол. iOS 26 — `.glassEffect(.regular, in:)` через `glassSurface`,
/// младше — плоская поверхность `surfaceContainer` + 1pt `outlineVariant`.
struct GlassControlsModifier<S: InsettableShape>: ViewModifier {
    let shape: S
    var interactive: Bool = true

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        if Platform.isGlass && !reduceTransparency {
            content.glassSurface(in: shape, interactive: interactive)
        } else {
            content
                .background(shape.fill(Theme.Color.surfaceContainer))
                .overlay(shape.strokeBorder(Theme.Color.outlineVariant, lineWidth: 1))
        }
    }
}

/// Полоска-грабер шторки. Стекло только на iOS 26, иначе outlineVariant.
struct GlassGrabber: View {
    var width: CGFloat = 36

    private enum Metrics {
        static let height: CGFloat = 5
        static let top: CGFloat = 6
        static let radius: CGFloat = 3
    }

    var body: some View {
        Capsule(style: .continuous)
            .fill(Theme.Color.outlineVariant)
            .frame(width: width, height: Metrics.height)
            .modifier(
                Theme.Glass.controls(
                    in: Capsule(style: .continuous),
                    interactive: false
                )
            )
            .padding(.top, Metrics.top)
            .accessibilityHidden(true)
    }
}

// MARK: - Background

/// Ровный фон экрана: один тон, без градиента и свечения.
struct ScreenBackground: View {
    var body: some View {
        Theme.Color.bgTop
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

// MARK: - Modifiers

extension View {
    func screenBackground() -> some View {
        background(ScreenBackground())
    }

    /// Карточка: surfaceContainer, 1pt outlineVariant, r16, поле 12.
    /// `elevated` поднимает до surfaceContainerHigh и добавляет мягкую тень
    /// (только шторки и диалоги).
    func cardStyle(elevated: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        return self
            .padding(Theme.Space.card)
            .background(
                shape.fill(
                    elevated ? Theme.Color.surfaceContainerHigh : Theme.Color.surfaceContainer
                )
            )
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.outlineVariant, lineWidth: 1))
            .shadow(
                color: elevated ? Theme.Color.shadowSoft : .clear,
                radius: 24,
                x: 0,
                y: 10
            )
    }

    /// Заголовок секции: 13 / 600, textSecondary, без капса.
    /// Волосяную линию под ним рисует экран.
    func sectionHeader() -> some View {
        self
            .font(Theme.Typo.sectionTitle)
            .foregroundStyle(Theme.Color.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, Theme.Space.xxl)
            .padding(.bottom, Theme.Space.s)
    }

    /// Плавающий контрол: стекло на iOS 26, иначе surfaceContainer + outlineVariant.
    func glassControls<S: InsettableShape>(
        in shape: S,
        interactive: Bool = true
    ) -> some View {
        modifier(Theme.Glass.controls(in: shape, interactive: interactive))
    }
}
