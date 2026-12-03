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

/// v4 «Ночной диспетчер»: плоские тона, одна сетка, тонкие линии.
/// Никаких градиентов и ореолов — только ровные заливки и hairline.
/// Все цвета приложения живут только здесь.
enum Theme {

    enum Color {
        // MARK: Базовые роли

        /// Фон экрана (ink в тёмной, paper в светлой).
        static let bg = adaptiveColor(light: 0xF2F0E9, dark: 0x101112)
        /// Панель на фоне.
        static let surface = adaptiveColor(light: 0xFBFAF5, dark: 0x17181A)
        /// Поднятая поверхность: шторки, чипы-плитки, вложенные блоки.
        static let raised = adaptiveColor(light: 0xFFFFFF, dark: 0x1F2124)
        /// «Утопленная» плашка: поля, слоты, нижняя кромка экрана.
        static let inset = adaptiveColor(light: 0xE7E4DA, dark: 0x0B0C0D)
        /// Контур панелей и полей, 1pt.
        static let line = adaptiveColor(light: 0xD9D5CA, dark: 0x2A2D30)
        /// Разделитель строк внутри панели.
        static let divider = adaptiveColor(light: 0xE3DFD5, dark: 0x202326)

        // MARK: Совместимость с прежними именами ролей

        /// Фон верх экрана = bg.
        static let bgTop = bg
        /// Низ экрана = inset (плоский, без градиента).
        static let bgBottom = inset
        /// raised.
        static let surface2 = raised
        /// inset.
        static let surface3 = inset
        /// line — самый «громкий» тон поверхности.
        static let surface4 = line
        /// Шторка = raised (в светлой — чистый белый).
        static let sheet = raised
        /// Контур панелей.
        static let outline = line
        /// Контур кнопок и полей.
        static let stroke = line
        /// Разделитель строк.
        static let separator = divider

        // MARK: Легаси-свечения (плоские тона, без градиентов)

        /// Оставлено для совместимости: плоский слабый акцент, не ореол.
        static let glowAccent = adaptiveColor(
            light: 0xA9621A, lightAlpha: 0.05,
            dark: 0xF2A33C, darkAlpha: 0.05
        )
        /// Оставлено для совместимости: плоский нейтральный тон.
        static let glowBlue = adaptiveColor(
            light: 0x5B5E60, lightAlpha: 0.04,
            dark: 0x9A9C9E, darkAlpha: 0.04
        )

        // MARK: Текст

        static let textPrimary = adaptiveColor(light: 0x17181A, dark: 0xF1F0EC)
        static let textSecondary = adaptiveColor(light: 0x5B5E60, dark: 0x9A9C9E)
        static let textTertiary = adaptiveColor(light: 0x8E9193, dark: 0x66696B)

        // MARK: Акцент

        /// Единственный акцент: сигнальный янтарь.
        static let accent = adaptiveColor(light: 0xA9621A, dark: 0xF2A33C)
        /// Подпись на акцентной заливке.
        static let onAccent = adaptiveColor(light: 0xFFF6E8, dark: 0x1B1204)
        /// Акцентная «вода» 12 % — заливка чипов и текущей строки.
        static let accentSoft = adaptiveColor(
            light: 0xA9621A, lightAlpha: 0.12,
            dark: 0xF2A33C, darkAlpha: 0.12
        )
        /// Синоним accentSoft для заливок-подсветок.
        static let wash = accentSoft
        /// Цвет 2pt полосы у текущей строки.
        static let bar = accent

        // MARK: Статусы

        static let ok = adaptiveColor(light: 0x2F7A50, dark: 0x74B98C)
        static let okSoft = adaptiveColor(
            light: 0x2F7A50, lightAlpha: 0.12,
            dark: 0x74B98C, darkAlpha: 0.12
        )
        static let late = adaptiveColor(light: 0xB23E30, dark: 0xE4695A)
        static let lateSoft = adaptiveColor(
            light: 0xB23E30, lightAlpha: 0.12,
            dark: 0xE4695A, darkAlpha: 0.12
        )

        // MARK: Тени (только шторки и всплывающие подсказки)

        /// Основная мягкая тень: black .12 светлая, .18 тёмная.
        static let elevatedShadow = adaptiveColor(
            light: 0x000000, lightAlpha: 0.12,
            dark: 0x000000, darkAlpha: 0.18
        )
        /// Плотная тень у кромки.
        static let elevatedShadowTight = adaptiveColor(
            light: 0x000000, lightAlpha: 0.08,
            dark: 0x000000, darkAlpha: 0.10
        )

        /// Совместимость: герой по-прежнему пользуется этим именем.
        static let heroShadow = elevatedShadow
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
        static let screen: CGFloat = 12
        /// Внутренние поля панели.
        static let card: CGFloat = 12
        /// Между смысловыми блоками.
        static let block: CGFloat = 8
        /// Между строками внутри блока.
        static let row: CGFloat = 10
        /// Зазор между панелями в столбце.
        static let gap: CGFloat = 4
        /// Зазор внутри плотной строки (иконка ↔ текст ↔ значение).
        static let inline: CGFloat = 6
    }

    enum Radius {
        static let xs: CGFloat = 3
        static let sm: CGFloat = 6
        static let md: CGFloat = 8
        static let lg: CGFloat = 10
        static let xl: CGFloat = 12
        /// Совместимость: больше xl не используем.
        static let xxl: CGFloat = 12
        /// Панель.
        static let card: CGFloat = 10
        /// Герой-панель.
        static let hero: CGFloat = 12
        /// Вложенный блок.
        static let inner: CGFloat = 6
        static let button: CGFloat = 10
        static let chip: CGFloat = 6
        static let sheet: CGFloat = 12
        static let dialog: CGFloat = 14
        static let full: CGFloat = 999
    }

    /// Метрики, которые нельзя выразить шрифтом: трекинг и высоты элементов.
    enum Metric {
        static let captionTracking: CGFloat = 1.2
        static let sectionTracking: CGFloat = 1.2
        static let buttonHeight: CGFloat = 44
        static let fieldHeight: CGFloat = 40
        static let chipHeight: CGFloat = 22
        static let rowHeight: CGFloat = 40
        static let floatingBarHeight: CGFloat = 62
        static let iconBadge: CGFloat = 30
        /// Расстояние между смысловыми секциями экрана.
        static let sectionGap: CGFloat = 12
        /// Тонкая вертикальная направляющая таймлайна в плотных списках.
        static let railWidth: CGFloat = 16
        /// Ширина колонки времени/метки в плотной строке.
        static let timeColumn: CGFloat = 44
        /// Высота плотной строки данных (ниже, чем обычная строка списка).
        static let denseRow: CGFloat = 40
        /// Высота строки маршрута.
        static let routeRowHeight: CGFloat = 44
        /// Внутреннее поле плотной карточки.
        static let cardPadding: CGFloat = 12
        /// 1 физический пиксель: линии и разделители.
        /// Плоские 0.5 намеренно: одинаково на 2x и 3x, без обращений к UIScreen
        /// (важно для Widget-таргета и фоновых потоков).
        static let hairline: CGFloat = 0.5
    }

    /// SF Pro, все цифры — monospacedDigit. Иерархию делает размер, не рамки.
    enum Typo {
        /// Главный таймер: display 44 / 700.
        static let hero = Font.system(size: 44, weight: .bold).monospacedDigit()
        /// Тот же display для крупного таймера на широких экранах.
        static let timerLarge = Font.system(size: 44, weight: .bold).monospacedDigit()
        /// Компактный таймер: 30 / 600.
        static let timerCompact = Font.system(size: 30, weight: .semibold).monospacedDigit()
        /// h1 26 / 700 — номер поезда, заголовки листов.
        static let largeTitle = Font.system(size: 26, weight: .bold)
        /// h2 20 / 600.
        static let title1 = Font.system(size: 20, weight: .semibold)
        /// h2 20 / 600.
        static let title = Font.system(size: 20, weight: .semibold)
        /// h3 16 / 600.
        static let headline = Font.system(size: 16, weight: .semibold)
        static let body = Font.system(size: 14, weight: .regular)
        static let callout = Font.system(size: 14, weight: .regular)
        static let subhead = Font.system(size: 14, weight: .regular)
        /// caption 11 / 400.
        static let footnote = Font.system(size: 11, weight: .regular)
        /// label 10 / 600 (трекинг 1.2 и uppercase вешает view).
        static let caption = Font.system(size: 10, weight: .semibold)
        static let caption2 = Font.system(size: 9, weight: .regular)
        /// data 13 / 600 mono.
        static let time = Font.system(size: 13, weight: .semibold).monospacedDigit()
        static let monoSmall = Font.system(size: 11, weight: .semibold).monospacedDigit()
        static let data = Font.system(size: 13, weight: .semibold).monospacedDigit()
        /// Подпись кнопок.
        static let button = Font.system(size: 13, weight: .semibold)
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
        /// Плоская панель.
        static var card: SwiftUI.Color { Theme.Color.surface }

        /// Плоская база героя.
        static var heroBase: SwiftUI.Color { Theme.Color.surface }

        /// Герой — такая же ровная панель, без ореола.
        static var hero: SwiftUI.Color { Theme.Color.surface }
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

    /// Панель: плоский surface, 1pt line, радиус 10, поле 12.
    /// Тень только при `elevated` (шторки, всплывающие подсказки).
    func cardStyle(elevated: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        return self
            .padding(Theme.Space.card)
            .background(shape.fill(Theme.Color.surface))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.line, lineWidth: 1))
            .shadow(
                color: elevated ? Theme.Color.elevatedShadow : .clear,
                radius: 10,
                x: 0,
                y: 4
            )
    }

    /// Заголовок секции: label 10 / 600, uppercase, трекинг 1.2, textTertiary.
    /// Линию под ним рисует экран.
    func sectionHeader() -> some View {
        self
            .font(Theme.Typo.caption)
            .textCase(.uppercase)
            .tracking(Theme.Metric.sectionTracking)
            .foregroundStyle(Theme.Color.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, Theme.Space.xl)
            .padding(.bottom, Theme.Space.inline)
    }
}
