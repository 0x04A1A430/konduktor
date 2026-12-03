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

// MARK: - Theme

/// v5 «Quiet Cards / Graphite & Lavender».
/// Спокойный графит, лавандовый акцент, мягкие карточки на фоне:
/// заливка = фон панели, 1pt волосяная граница, без теней и градиентов.
/// Все цвета приложения живут только здесь.
enum Theme {

    enum Color {
        // MARK: Базовые поверхности

        /// Фон экрана.
        static let bg = adaptiveColor(light: 0xF4F3F7, dark: 0x17181C)
        /// Заливка карточек и панелей (чуть светлее фона в тёмной схеме).
        static let bgSecondary = adaptiveColor(light: 0xFFFFFF, dark: 0x1D1E23)
        /// Приподнятая поверхность: поля, вложенные блоки, шторки.
        static let elevated = adaptiveColor(light: 0xF0EEF4, dark: 0x24252B)
        /// Выбранная строка / сегмент.
        static let selected = adaptiveColor(light: 0xE7E3F2, dark: 0x272530)
        /// Тихая нейтральная плашка: бейджи, нейтральные чипы.
        static let surfaceSubtle = adaptiveColor(light: 0xEFEDF4, dark: 0x21222A)
        /// Контур, 1pt: кнопки, поля, сегменты.
        static let border = adaptiveColor(light: 0xE5E2EA, dark: 0x303139)
        /// Волосяная граница карточек и разделители строк.
        static let borderSubtle = adaptiveColor(light: 0xECEAF0, dark: 0x292A30)
        /// Заливка полей ввода: белая в светлой, приподнятая в тёмной.
        static let field = adaptiveColor(light: 0xFFFFFF, dark: 0x24252B)
        /// «Утопленная» плашка-совместимость: дорожки сегментов, слоты.
        static let inset = adaptiveColor(light: 0xECEAF1, dark: 0x141519)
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
        /// Контур панелей.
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
        static let glowAccent = adaptiveColor(
            light: 0x8274B6, lightAlpha: 0.04,
            dark: 0xADA3DC, darkAlpha: 0.04
        )
        /// Оставлено для совместимости: плоский нейтральный тон.
        static let glowBlue = adaptiveColor(
            light: 0x5B5E60, lightAlpha: 0.03,
            dark: 0x9A9C9E, darkAlpha: 0.03
        )

        // MARK: Текст

        static let textPrimary = adaptiveColor(light: 0x24232A, dark: 0xF1F0F5)
        static let textSecondary = adaptiveColor(light: 0x77747F, dark: 0xAAA9B4)
        static let textTertiary = adaptiveColor(light: 0x96929E, dark: 0x777782)

        // MARK: Акцент

        /// Единственный акцент: спокойная лаванда.
        static let accent = adaptiveColor(light: 0x8274B6, dark: 0xADA3DC)
        /// Акцент под пальцем.
        static let accentPressed = adaptiveColor(light: 0x71629F, dark: 0x978BCB)
        /// Тихая акцентная заливка: чипы, выбранные строки.
        static let accentSubtle = adaptiveColor(light: 0xE7E3F2, dark: 0x302D3D)
        /// Акцент для текста и иконок на фоне.
        static let accentText = adaptiveColor(light: 0x625780, dark: 0xC6BDEB)
        /// Акцент в выключенном состоянии.
        static let accentDisabled = adaptiveColor(light: 0xB5AEC9, dark: 0x605C70)
        /// Нейтральный выключенный тон.
        static let disabled = adaptiveColor(light: 0xB5AEC9, dark: 0x3B3A45)
        /// Подпись на акцентной заливке.
        static let onAccent = adaptiveColor(light: 0xFFFFFF, dark: 0x1B1723)

        /// Акцентная «вода» — синоним accentSubtle (сплошная заливка).
        static let accentSoft = accentSubtle
        /// Синоним accentSubtle для заливок-подсветок.
        static let wash = accentSubtle
        /// Цвет полосы у текущей строки.
        static let bar = accent

        // MARK: Статусы

        static let ok = adaptiveColor(light: 0x3F7A5C, dark: 0x91BCA4)
        static let okSoft = adaptiveColor(
            light: 0x3F7A5C, lightAlpha: 0.12,
            dark: 0x91BCA4, darkAlpha: 0.12
        )
        static let warning = adaptiveColor(light: 0x8A6430, dark: 0xD5AE7D)
        static let warningSoft = adaptiveColor(
            light: 0x8A6430, lightAlpha: 0.12,
            dark: 0xD5AE7D, darkAlpha: 0.12
        )
        static let error = adaptiveColor(light: 0xA44850, dark: 0xD38D91)
        static let errorSoft = adaptiveColor(
            light: 0xA44850, lightAlpha: 0.12,
            dark: 0xD38D91, darkAlpha: 0.12
        )
        static let info = adaptiveColor(light: 0x3F6E96, dark: 0x9DBBD8)
        static let infoSoft = adaptiveColor(
            light: 0x3F6E96, lightAlpha: 0.12,
            dark: 0x9DBBD8, darkAlpha: 0.12
        )
        /// Старое имя ошибки.
        static let late = error
        static let lateSoft = errorSoft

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
        static let screen: CGFloat = 16
        /// Внутренние поля панели.
        static let card: CGFloat = 16
        /// Между смысловыми блоками.
        static let block: CGFloat = 12
        /// Между строками внутри блока.
        static let row: CGFloat = 12
        /// Зазор между панелями в столбце.
        static let gap: CGFloat = 12
        /// Зазор внутри плотной строки (иконка ↔ текст ↔ значение).
        static let inline: CGFloat = 8
    }

    enum Radius {
        static let xs: CGFloat = 3
        static let sm: CGFloat = 8
        static let md: CGFloat = 10
        static let lg: CGFloat = 12
        static let xl: CGFloat = 14
        /// Совместимость: xxl = крупная карточка.
        static let xxl: CGFloat = 20
        /// Панель.
        static let card: CGFloat = 20
        /// Герой-панель.
        static let hero: CGFloat = 22
        /// Вложенный блок.
        static let inner: CGFloat = 14
        static let button: CGFloat = 15
        /// Чипы — капсулы; квадратные бейджи — 10.
        static let chip: CGFloat = 999
        /// Поле ввода.
        static let field: CGFloat = 14
        static let sheet: CGFloat = 22
        static let dialog: CGFloat = 26
        static let full: CGFloat = 999
    }

    /// Метрики, которые нельзя выразить шрифтом: трекинг и высоты элементов.
    enum Metric {
        /// Трекинг мелких капс-подписей.
        static let captionTracking: CGFloat = 0.6
        /// Трекинг заголовков секций (капс-лейбл).
        static let sectionTracking: CGFloat = 0.6
        static let buttonHeight: CGFloat = 48
        static let fieldHeight: CGFloat = 46
        static let chipHeight: CGFloat = 26
        static let rowHeight: CGFloat = 44
        /// Строка настроек: 18pt иконка, контрол справа.
        static let settingsRow: CGFloat = 52
        static let settingsIconInset: CGFloat = 18
        static let floatingBarHeight: CGFloat = 64
        static let iconBadge: CGFloat = 32
        /// Расстояние между смысловыми секциями экрана.
        static let sectionGap: CGFloat = 16
        /// Тонкая вертикальная направляющая таймлайна в плотных списках.
        static let railWidth: CGFloat = 16
        /// Ширина колонки времени/метки в плотной строке.
        static let timeColumn: CGFloat = 44
        /// Высота плотной строки данных.
        static let denseRow: CGFloat = 40
        /// Высота строки маршрута.
        static let routeRowHeight: CGFloat = 48
        /// Внутреннее поле карточки.
        static let cardPadding: CGFloat = 16
        /// Волосяная линия: 0.5 намеренно, одинаково на 2x и 3x,
        /// без обращений к UIScreen (важно для Widget-таргета).
        static let hairline: CGFloat = 0.5
    }

    /// SF Pro, всё — `.system(size:weight:)` без rounded-дизайна.
    /// Цифры времени и данных — monospacedDigit.
    enum Typo {
        /// Главный таймер: 48 / 600 mono.
        static let hero = Font.system(size: 48, weight: .semibold).monospacedDigit()
        /// Тот же размер для крупного таймера на широких экранах.
        static let timerLarge = Font.system(size: 48, weight: .semibold).monospacedDigit()
        /// Компактный таймер: 30 / 600 mono.
        static let timerCompact = Font.system(size: 30, weight: .semibold).monospacedDigit()
        /// h1 28 / 600 — номер поезда, заголовки экранов.
        static let largeTitle = Font.system(size: 28, weight: .semibold)
        /// h2 22 / 600.
        static let title1 = Font.system(size: 22, weight: .semibold)
        /// h2 22 / 600.
        static let title = Font.system(size: 22, weight: .semibold)
        /// h3 17 / 600.
        static let headline = Font.system(size: 17, weight: .semibold)
        static let body = Font.system(size: 16, weight: .regular)
        static let callout = Font.system(size: 15, weight: .regular)
        static let subhead = Font.system(size: 14, weight: .regular)
        /// Заголовок секции предложением: 13 / 600.
        static let sectionTitle = Font.system(size: 13, weight: .semibold)
        static let footnote = Font.system(size: 13, weight: .regular)
        /// Мелкая капс-подпись: 11 / 500 (uppercase и трекинг вешает view).
        static let caption = Font.system(size: 11, weight: .medium)
        /// Мелкий текст без капса: 11 / 400.
        static let micro = Font.system(size: 11, weight: .regular)
        static let caption2 = Font.system(size: 10, weight: .regular)
        /// Время и данные: 15 / 600 mono.
        static let time = Font.system(size: 15, weight: .semibold).monospacedDigit()
        static let monoSmall = Font.system(size: 12, weight: .semibold).monospacedDigit()
        static let data = Font.system(size: 15, weight: .semibold).monospacedDigit()
        /// Подпись кнопок.
        static let button = Font.system(size: 16, weight: .semibold)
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

    /// Заливки поверхностей. Только плоскости, ни одного градиента.
    enum Fill {
        /// Карточка сливается с фоном: bgSecondary.
        static var card: SwiftUI.Color { Theme.Color.bgSecondary }

        /// Плоская база героя.
        static var heroBase: SwiftUI.Color { Theme.Color.bgSecondary }

        /// Герой — такая же ровная карточка, без ореола.
        static var hero: SwiftUI.Color { Theme.Color.bgSecondary }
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

    /// Карточка: bgSecondary, волосяная граница borderSubtle, r20, поле 16.
    /// Тень — только для шторок и диалогов (`elevated`).
    func cardStyle(elevated: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        return self
            .padding(Theme.Space.card)
            .background(shape.fill(Theme.Color.bgSecondary))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.borderSubtle, lineWidth: 1))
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
}
