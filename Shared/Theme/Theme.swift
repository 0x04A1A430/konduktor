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

/// Две согласованные семьи: графитовая тёмная и тёплая светлая.
/// Один акцент — приглушённый янтарь. Все цвета приложения живут только здесь.
enum Theme {

    enum Color {
        // Фон
        static let bgTop = adaptiveColor(light: 0xF4F3F1, dark: 0x232323)
        static let bgBottom = adaptiveColor(light: 0xEAE7E2, dark: 0x161616)

        // Свечения: янтарный ореол + очень слабый тёплый нейтральный свет.
        static let glowAccent = adaptiveColor(
            light: 0xB07A28, lightAlpha: 0.05,
            dark: 0xE3B267, darkAlpha: 0.07
        )
        static let glowBlue = adaptiveColor(
            light: 0x8A8578, lightAlpha: 0.04,
            dark: 0xE8DCC8, darkAlpha: 0.04
        )

        // Поверхности
        static let surface = adaptiveColor(light: 0xFFFFFF, dark: 0x2E2E2E)
        static let surface2 = adaptiveColor(light: 0xFAFAF8, dark: 0x383838)
        static let surface3 = adaptiveColor(light: 0xF0EFEC, dark: 0x424242)
        static let sheet = adaptiveColor(light: 0xFBFBF9, dark: 0x262626)

        // Линии: белый на тёмном, чёрный на светлом.
        static let stroke = adaptiveColor(
            light: 0x000000, lightAlpha: 0.09,
            dark: 0xFFFFFF, darkAlpha: 0.10
        )
        static let separator = adaptiveColor(
            light: 0x000000, lightAlpha: 0.06,
            dark: 0xFFFFFF, darkAlpha: 0.07
        )

        // Текст
        static let textPrimary = adaptiveColor(light: 0x1B1B1A, dark: 0xF3F3F2)
        static let textSecondary = adaptiveColor(light: 0x5E5E5B, dark: 0xA6A6A4)
        static let textTertiary = adaptiveColor(light: 0x8C8C88, dark: 0x71716F)

        // Единственный акцент: приглушённый янтарь.
        // На светлом он темнее, чтобы текст читался и подпись на заливке оставалась контрастной.
        static let accent = adaptiveColor(light: 0x96631A, dark: 0xE3B267)
        static let accentSoft = adaptiveColor(
            light: 0x96631A, lightAlpha: 0.12,
            dark: 0xE3B267, darkAlpha: 0.14
        )
        static let onAccent = adaptiveColor(light: 0xFFF8EC, dark: 0x241A08)

        // Статусы
        static let ok = adaptiveColor(light: 0x2E7D57, dark: 0x7BC79B)
        static let okSoft = adaptiveColor(
            light: 0x2E7D57, lightAlpha: 0.12,
            dark: 0x7BC79B, darkAlpha: 0.14
        )
        static let late = adaptiveColor(light: 0xB23B36, dark: 0xE08A84)
        static let lateSoft = adaptiveColor(
            light: 0xB23B36, lightAlpha: 0.12,
            dark: 0xE08A84, darkAlpha: 0.14
        )

        /// Тень карточек и героя: тяжёлая в темноте, лёгкая на светлом.
        static let heroShadow = adaptiveColor(
            light: 0x000000, lightAlpha: 0.12,
            dark: 0x000000, darkAlpha: 0.35
        )
    }

    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
        static let xl: CGFloat = 20
        static let xxl: CGFloat = 24
        static let xxxl: CGFloat = 32
        static let screen: CGFloat = 20
    }

    enum Radius {
        static let card: CGFloat = 20
        static let hero: CGFloat = 28
        static let inner: CGFloat = 14
        static let button: CGFloat = 18
        static let chip: CGFloat = 999
    }

    enum Typo {
        static let hero = Font.system(size: 64, weight: .semibold, design: .rounded).monospacedDigit()
        static let largeTitle = Font.system(size: 34, weight: .bold)
        static let title = Font.system(size: 22, weight: .semibold)
        static let headline = Font.system(size: 17, weight: .semibold)
        static let body = Font.system(size: 17, weight: .regular)
        static let subhead = Font.system(size: 15, weight: .regular)
        static let footnote = Font.system(size: 13, weight: .regular)
        static let caption = Font.system(size: 12, weight: .semibold)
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

    /// Служебные оттенки для градиентов (не входят в публичный набор токенов).
    fileprivate enum CardPalette {
        /// Верх карточки: на тёмном — лёгкий подъём к surface2, на светлом — без изменений.
        static let cardTop = adaptiveColor(
            light: 0xFFFFFF, lightAlpha: 0,
            dark: 0x383838, darkAlpha: 0.40
        )
        /// Низ карточки: на тёмном — прозрачный, на светлом — чуть тёплая бумага.
        static let cardBottom = adaptiveColor(
            light: 0xE8E5DF, lightAlpha: 0.45,
            dark: 0x383838, darkAlpha: 0
        )
    }

    /// Общие градиенты, чтобы карточки не выглядели плоскими.
    enum Fill {
        /// Мягкий вертикальный подъём: surface → surface2 на 40% (в тёмной схеме).
        static var card: LinearGradient {
            LinearGradient(
                colors: [CardPalette.cardTop, CardPalette.cardBottom],
                startPoint: .top,
                endPoint: .bottom
            )
        }

        /// Диагональ для крупных поверхностей (герой).
        static var hero: LinearGradient {
            LinearGradient(
                colors: [
                    Theme.Color.surface2.opacity(0.55),
                    Theme.Color.surface3.opacity(0.35),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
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
                .offset(x: 150, y: -300)
            glow(Theme.Color.glowBlue)
                .offset(x: -160, y: 340)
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
            endRadius: 260
        )
        .frame(width: 520, height: 520)
    }
}

// MARK: - Modifiers

extension View {
    func screenBackground() -> some View {
        background(ScreenBackground())
    }

    /// Карточка: surface + еле заметный вертикальный градиент,
    /// волосяная рамка и (опционально) мягкая тень под текущую схему.
    func cardStyle(elevated: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        return self
            .padding(Theme.Space.l)
            .background(
                ZStack {
                    shape.fill(Theme.Color.surface)
                    shape.fill(Theme.Fill.card)
                }
            )
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.stroke, lineWidth: 1))
            .shadow(
                color: elevated ? Theme.Color.heroShadow : .clear,
                radius: elevated ? 26 : 0,
                x: 0,
                y: elevated ? 12 : 0
            )
    }

    func sectionHeader() -> some View {
        self
            .font(Theme.Typo.caption)
            .textCase(.uppercase)
            .tracking(1.0)
            .foregroundStyle(Theme.Color.textTertiary)
            .padding(.top, Theme.Space.xxl)
            .padding(.bottom, Theme.Space.s)
            .padding(.leading, Theme.Space.xs)
    }
}
