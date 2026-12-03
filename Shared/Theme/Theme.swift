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

/// Плоская тональная система: графитовая тёмная и тёплая бумажная светлая.
/// Роли поверхностей — как в FlClash: page → card → block → inset → sheet.
/// Один акцент — приглушённый янтарь. Все цвета приложения живут только здесь.
enum Theme {

    enum Color {
        // MARK: Фон (page)

        /// Основной фон экрана.
        static let bgTop = adaptiveColor(light: 0xFBF9F9, dark: 0x121315)
        /// Тот же фон, затемнённый на 2 % — только чтобы низ экрана чуть «садился».
        static let bgBottom = adaptiveColor(light: 0xF6F4F4, dark: 0x111214)

        // MARK: Свечения

        /// Янтарный ореол — единственный декоративный элемент (герой, фон).
        static let glowAccent = adaptiveColor(
            light: 0xB07A28, lightAlpha: 0.05,
            dark: 0xE3B267, darkAlpha: 0.07
        )
        /// Очень слабый тёплый нейтральный свет (совместимость с прошлой темой).
        static let glowBlue = adaptiveColor(
            light: 0x8A8578, lightAlpha: 0.04,
            dark: 0xE8DCC8, darkAlpha: 0.04
        )

        // MARK: Поверхности

        /// card — карточка на фоне.
        static let surface = adaptiveColor(light: 0xFBF9F9, dark: 0x242627)
        /// block — вложенный блок внутри карточки.
        static let surface2 = adaptiveColor(light: 0xEEEDEF, dark: 0x313334)
        /// inset — поле ввода, «утопленная» плашка.
        static let surface3 = adaptiveColor(light: 0xE3E2E4, dark: 0x3F4042)
        /// high — самый высокий тон поверхности (ховер/выделение внутри inset).
        static let surface4 = adaptiveColor(light: 0xD9D8DB, dark: 0x4A4B4E)
        /// sheet — шторка снизу.
        static let sheet = adaptiveColor(light: 0xFFFFFF, dark: 0x1B1D1E)

        // MARK: Линии

        /// Волосяной контур карточек и блоков (onSurface @ 14 %).
        static let outline = adaptiveColor(
            light: 0x171C21, lightAlpha: 0.14,
            dark: 0xF4F7FC, darkAlpha: 0.14
        )
        /// Контур кнопок и полей: белый на тёмном, чёрный на светлом.
        static let stroke = adaptiveColor(
            light: 0x000000, lightAlpha: 0.08,
            dark: 0xFFFFFF, darkAlpha: 0.10
        )
        /// Разделитель строк внутри сгруппированного списка.
        static let separator = adaptiveColor(
            light: 0x000000, lightAlpha: 0.06,
            dark: 0xFFFFFF, darkAlpha: 0.07
        )

        // MARK: Текст

        static let textPrimary = adaptiveColor(light: 0x171C21, dark: 0xF4F7FC)
        static let textSecondary = adaptiveColor(light: 0x3E4851, dark: 0xBEC8D2)
        static let textTertiary = adaptiveColor(light: 0x6E7882, dark: 0x88929C)

        // MARK: Акцент

        /// Единственный акцент: приглушённый янтарь.
        /// На светлом он темнее, чтобы текст читался и подпись на заливке оставалась контрастной.
        static let accent = adaptiveColor(light: 0x96631A, dark: 0xE3B267)
        static let accentSoft = adaptiveColor(
            light: 0x96631A, lightAlpha: 0.12,
            dark: 0xE3B267, darkAlpha: 0.16
        )
        static let onAccent = adaptiveColor(light: 0xFFF8EC, dark: 0x241A08)

        // MARK: Статусы

        static let ok = adaptiveColor(light: 0x2E7D57, dark: 0x7BC79B)
        static let okSoft = adaptiveColor(
            light: 0x2E7D57, lightAlpha: 0.14,
            dark: 0x7BC79B, darkAlpha: 0.14
        )
        static let late = adaptiveColor(light: 0xB23B36, dark: 0xE08A84)
        static let lateSoft = adaptiveColor(
            light: 0xB23B36, lightAlpha: 0.14,
            dark: 0xE08A84, darkAlpha: 0.14
        )

        // MARK: Тени (e1)

        /// Основная тень поднятых поверхностей: большая и мягкая.
        static let elevatedShadow = adaptiveColor(
            light: 0x000000, lightAlpha: 0.06,
            dark: 0x000000, darkAlpha: 0.55
        )
        /// Вторая, плотная тень у самой кромки — «прижимает» элемент к фону.
        static let elevatedShadowTight = adaptiveColor(
            light: 0x000000, lightAlpha: 0.08,
            dark: 0x000000, darkAlpha: 0.35
        )

        /// Совместимость: герой по-прежнему пользуется этим именем.
        static let heroShadow = elevatedShadow
    }

    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24
        static let xxxl: CGFloat = 32
        /// Боковое поле страницы.
        static let screen: CGFloat = 16
        /// Внутренние поля карточки.
        static let card: CGFloat = 18
        /// Зазор между карточками в столбце.
        static let gap: CGFloat = 8
    }

    enum Radius {
        static let xs: CGFloat = 4
        static let sm: CGFloat = 8
        static let md: CGFloat = 16
        static let lg: CGFloat = 20
        static let xl: CGFloat = 24
        static let xxl: CGFloat = 28
        static let card: CGFloat = 28
        static let hero: CGFloat = 34
        static let inner: CGFloat = 16
        static let button: CGFloat = 999
        static let chip: CGFloat = 8
        static let sheet: CGFloat = 28
        static let dialog: CGFloat = 34
        static let full: CGFloat = 999
    }

    /// Метрики, которые нельзя выразить шрифтом: трекинг и высоты элементов.
    enum Metric {
        static let captionTracking: CGFloat = 0.4
        static let sectionTracking: CGFloat = 0.2
        static let buttonHeight: CGFloat = 56
        static let chipHeight: CGFloat = 28
        static let rowHeight: CGFloat = 52
        static let floatingBarHeight: CGFloat = 62
        static let iconBadge: CGFloat = 40
    }

    enum Typo {
        /// Таймер прибытия — самая крупная цифра продукта.
        static let hero = Font.system(size: 64, weight: .semibold, design: .rounded).monospacedDigit()
        static let largeTitle = Font.system(size: 34, weight: .bold)
        /// Новый уровень между largeTitle и title (крупные заголовки экранов).
        static let title1 = Font.system(size: 28, weight: .bold)
        static let title = Font.system(size: 22, weight: .bold)
        static let headline = Font.system(size: 17, weight: .semibold)
        static let body = Font.system(size: 17, weight: .regular)
        static let callout = Font.system(size: 16, weight: .regular)
        static let subhead = Font.system(size: 15, weight: .regular)
        static let footnote = Font.system(size: 13, weight: .regular)
        static let caption = Font.system(size: 12, weight: .semibold)
        static let caption2 = Font.system(size: 11, weight: .regular)
        static let time = Font.system(size: 15, weight: .semibold).monospacedDigit()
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

    /// Заливки поверхностей. Карточки плоские (никаких градиентов);
    /// у героя единственный градиент — янтарный ореол поверх surface2.
    enum Fill {
        /// Плоская карточка.
        static var card: SwiftUI.Color { Theme.Color.surface }

        /// База героя: вложенный блок, на который кладётся `heroGlow`.
        static var heroBase: SwiftUI.Color { Theme.Color.surface2 }

        /// Радиальный янтарный ореол (~8 %) для героя.
        static var hero: RadialGradient {
            RadialGradient(
                stops: [
                    .init(color: Theme.Color.accent.opacity(0.10), location: 0),
                    .init(color: Theme.Color.accent.opacity(0.05), location: 0.45),
                    .init(color: Theme.Color.accent.opacity(0), location: 1),
                ],
                center: UnitPoint(x: 0.22, y: 0.05),
                startRadius: 0,
                endRadius: 300
            )
        }
    }
}

// MARK: - Background

struct ScreenBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Theme.Color.bgTop, Theme.Color.bgBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            glow(Theme.Color.glowAccent)
                .offset(x: 160, y: -320)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func glow(_ color: Color) -> some View {
        RadialGradient(
            stops: [
                .init(color: color, location: 0),
                .init(color: color.opacity(0.45), location: 0.5),
                .init(color: color.opacity(0), location: 1),
            ],
            center: .center,
            startRadius: 0,
            endRadius: 240
        )
        .frame(width: 480, height: 480)
    }
}

// MARK: - Modifiers

extension View {
    func screenBackground() -> some View {
        background(ScreenBackground())
    }

    /// Карточка: плоский surface, волосяной контур, непрерывный радиус 28.
    /// `elevated` добавляет единственную тень e1 (герой, плавающие элементы).
    func cardStyle(elevated: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        return self
            .padding(Theme.Space.card)
            .background(shape.fill(Theme.Color.surface))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.outline, lineWidth: 1))
            .shadow(
                color: elevated ? Theme.Color.elevatedShadow : .clear,
                radius: 28,
                x: 0,
                y: 10
            )
            .shadow(
                color: elevated ? Theme.Color.elevatedShadowTight : .clear,
                radius: 2,
                x: 0,
                y: 1
            )
    }

    /// Заголовок секции: 13 regular secondary, обычный регистр, отступ сверху 24.
    func sectionHeader() -> some View {
        self
            .font(Theme.Typo.footnote)
            .textCase(nil)
            .tracking(Theme.Metric.sectionTracking)
            .foregroundStyle(Theme.Color.textSecondary)
            .padding(.top, Theme.Space.xxl)
            .padding(.bottom, Theme.Space.s)
            .padding(.leading, Theme.Space.xs)
    }
}
