import SwiftUI

// MARK: - Metrics

private enum ButtonMetrics {
    static let height: CGFloat = Theme.Metric.buttonHeight
    /// Тихая кнопка ниже основной, но не тоньше пальца.
    static let quietHeight: CGFloat = 44
    /// Горизонтальное поле подписи.
    static let hPadding: CGFloat = 16
    static let border: CGFloat = 1
    static let pressedScale: CGFloat = 0.99
    static let pressedOpacity: Double = 0.9
    static let disabledOpacity: Double = 0.45
    static let minTextScale: CGFloat = 0.9
    static let pressDuration: Double = 0.16
    /// Заливка тональной кнопки под пальцем (primary 26%).
    static let tonalPressed: Double = 0.26
    static let labelSpacing: CGFloat = 6
}

// MARK: - Press feedback

/// Нажатие: мягкое сжатие до 0.99 и лёгкое затухание за 160 мс.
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

    /// Общая геометрия подписи: одна строка, 44pt, по центру, 14 / 600.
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

// MARK: - Filled

/// Основная кнопка M3: primary fill, onPrimary label, 44 / r14 / 14 semibold.
struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle.buttonShape
        let fill: Color = !isEnabled
            ? Theme.Color.accentDisabled
            : (configuration.isPressed ? Theme.Color.accentPressed : Theme.Color.primary)
        return configuration.label
            .buttonLabel()
            .foregroundStyle(isEnabled ? Theme.Color.onPrimary : Theme.Color.onPrimary.opacity(0.7))
            .background(shape.fill(fill))
            .clipShape(shape)
            .contentShape(shape)
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
    }
}

// MARK: - Tonal

/// Тональная кнопка M3: primaryContainer + onPrimaryContainer, без рамки.
struct SecondaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle.buttonShape
        let pressed = configuration.isPressed && isEnabled
        return configuration.label
            .buttonLabel()
            .foregroundStyle(isEnabled ? Theme.Color.onPrimaryContainer : Theme.Color.textTertiary)
            .background(
                shape.fill(
                    isEnabled
                        ? Theme.Color.primary.opacity(pressed ? ButtonMetrics.tonalPressed : 0.16)
                        : Theme.Color.surfaceContainerHighest
                )
            )
            .contentShape(shape)
            .overlay(
                shape.strokeBorder(
                    Theme.Color.primary.opacity(isEnabled ? 0.24 : 0),
                    lineWidth: ButtonMetrics.border
                )
            )
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
    }
}

// MARK: - Outlined

/// Контурная кнопка M3: прозрачная, 1pt outline, textPrimary.
struct GhostButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle.buttonShape
        return configuration.label
            .buttonLabel()
            .foregroundStyle(isEnabled ? Theme.Color.textPrimary : Theme.Color.textTertiary)
            .background(
                shape.fill(
                    configuration.isPressed && isEnabled
                        ? Theme.Color.surfaceContainerHighest
                        : Color.clear
                )
            )
            .contentShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.outline, lineWidth: ButtonMetrics.border))
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
    }
}

// MARK: - Text action

/// Текстовая кнопка M3: без фона и рамки, primary, min 44pt.
struct QuietButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.Typo.button)
            .foregroundStyle(isEnabled ? Theme.Color.primary : Theme.Color.textTertiary)
            .lineLimit(1)
            .frame(minHeight: ButtonMetrics.quietHeight, alignment: .leading)
            .contentShape(Rectangle())
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
    }
}
