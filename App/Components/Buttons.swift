import SwiftUI

// MARK: - Metrics

private enum ButtonMetrics {
    static let height: CGFloat = Theme.Metric.buttonHeight
    /// Тихая кнопка ниже основной, но не тоньше пальца.
    static let quietHeight: CGFloat = 40
    /// Горизонтальное поле подписи.
    static let hPadding: CGFloat = 14
    static let border: CGFloat = 1
    static let pressedScale: CGFloat = 0.99
    static let pressedOpacity: Double = 0.85
    static let disabledOpacity: Double = 0.4
    static let minTextScale: CGFloat = 0.9
    static let pressDuration: Double = 0.2
}

// MARK: - Press feedback

/// Нажатие: сжатие до 0.99 и лёгкое затухание за 200 мс.
private struct PressEffect: ViewModifier {
    let isPressed: Bool
    let isEnabled: Bool

    func body(content: Content) -> some View {
        let active = isPressed && isEnabled
        return content
            .scaleEffect(active ? ButtonMetrics.pressedScale : 1)
            .opacity(isEnabled ? (active ? ButtonMetrics.pressedOpacity : 1) : ButtonMetrics.disabledOpacity)
            .animation(.easeOut(duration: ButtonMetrics.pressDuration), value: isPressed)
            .animation(.easeOut(duration: ButtonMetrics.pressDuration), value: isEnabled)
    }
}

private extension View {
    func pressEffect(isPressed: Bool, isEnabled: Bool) -> some View {
        modifier(PressEffect(isPressed: isPressed, isEnabled: isEnabled))
    }

    /// Общая геометрия подписи: одна строка, 44pt, по центру.
    func buttonLabel() -> some View {
        self
            .font(Theme.Typo.button)
            .lineLimit(1)
            .minimumScaleFactor(ButtonMetrics.minTextScale)
            .padding(.horizontal, ButtonMetrics.hPadding)
            .frame(maxWidth: .infinity)
            .frame(minHeight: ButtonMetrics.height)
    }
}

// MARK: - Shapes

private extension RoundedRectangle {
    static var buttonShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
    }
}

// MARK: - Primary

/// Основная кнопка: accent-заливка, onAccent-подпись, 44 / r10.
struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle.buttonShape
        return configuration.label
            .buttonLabel()
            .foregroundStyle(Theme.Color.onAccent)
            .background(shape.fill(Theme.Color.accent))
            .clipShape(shape)
            .contentShape(shape)
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
    }
}

// MARK: - Secondary

/// Вторичная кнопка: прозрачная, 1pt line, textPrimary.
struct SecondaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle.buttonShape
        return configuration.label
            .buttonLabel()
            .foregroundStyle(Theme.Color.textPrimary)
            .background(shape.fill(Color.clear))
            .contentShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.line, lineWidth: ButtonMetrics.border))
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
    }
}

// MARK: - Ghost

/// Призрачная кнопка: прозрачная, сплошной 1pt line, textSecondary.
struct GhostButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle.buttonShape
        return configuration.label
            .buttonLabel()
            .foregroundStyle(Theme.Color.textSecondary)
            .contentShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.line, lineWidth: ButtonMetrics.border))
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
    }
}

// MARK: - Quiet text action

/// Тихая текстовая кнопка: без фона и рамки, accent, min 40pt.
struct QuietButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Typo.button)
            .foregroundStyle(Theme.Color.accent)
            .lineLimit(1)
            .frame(minHeight: ButtonMetrics.quietHeight, alignment: .leading)
            .contentShape(Rectangle())
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
    }
}
