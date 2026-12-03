import SwiftUI

// MARK: - Metrics

private enum ButtonMetrics {
    static let height: CGFloat = Theme.Metric.buttonHeight
    /// Тихая кнопка ниже основной, но не тоньше пальца.
    static let quietHeight: CGFloat = 44
    /// Горизонтальное поле подписи.
    static let hPadding: CGFloat = 20
    static let border: CGFloat = 1
    static let pressedScale: CGFloat = 0.985
    static let pressedOpacity: Double = 0.9
    static let disabledOpacity: Double = 0.45
    static let minTextScale: CGFloat = 0.9
    static let pressDuration: Double = 0.18
}

// MARK: - Press feedback

/// Нажатие: мягкое сжатие до 0.985 и лёгкое затухание за 180 мс.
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

    /// Общая геометрия подписи: одна строка, 48pt, по центру.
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

/// Основная кнопка: лавандовая заливка, тёмная подпись, 48 / r15.
struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle.buttonShape
        let fill: Color = !isEnabled
            ? Theme.Color.accentDisabled
            : (configuration.isPressed ? Theme.Color.accentPressed : Theme.Color.accent)
        return configuration.label
            .buttonLabel()
            .foregroundStyle(Theme.Color.onAccent)
            .background(shape.fill(fill))
            .clipShape(shape)
            .contentShape(shape)
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
    }
}

// MARK: - Secondary

/// Вторичная кнопка: заливка elevated, 1pt border, textPrimary.
struct SecondaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle.buttonShape
        return configuration.label
            .buttonLabel()
            .foregroundStyle(isEnabled ? Theme.Color.textPrimary : Theme.Color.textTertiary)
            .background(
                shape.fill(configuration.isPressed && isEnabled ? Theme.Color.selected : Theme.Color.elevated)
            )
            .contentShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.border, lineWidth: ButtonMetrics.border))
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
    }
}

// MARK: - Ghost

/// Призрачная кнопка: прозрачная, 1pt border, textSecondary.
struct GhostButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle.buttonShape
        return configuration.label
            .buttonLabel()
            .foregroundStyle(isEnabled ? Theme.Color.textSecondary : Theme.Color.textTertiary)
            .background(
                shape.fill(configuration.isPressed && isEnabled ? Theme.Color.surfaceSubtle : Color.clear)
            )
            .contentShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.border, lineWidth: ButtonMetrics.border))
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
    }
}

// MARK: - Quiet text action

/// Тихая текстовая кнопка: без фона и рамки, accentText, min 44pt.
struct QuietButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Typo.button)
            .foregroundStyle(isEnabled ? Theme.Color.accentText : Theme.Color.textTertiary)
            .lineLimit(1)
            .frame(minHeight: ButtonMetrics.quietHeight, alignment: .leading)
            .contentShape(Rectangle())
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
    }
}
