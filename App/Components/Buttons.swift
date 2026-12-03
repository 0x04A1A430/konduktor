import SwiftUI

// MARK: - Metrics

private enum ButtonMetrics {
    static let height: CGFloat = Theme.Metric.buttonHeight
    static let tapTarget: CGFloat = 44
    static let border: CGFloat = 1
    static let pressedScale: CGFloat = 0.92
    static let pressedOpacity: Double = 0.8
    static let disabledOpacity: Double = 0.4
    static let ghostDash: [CGFloat] = [6, 4]
    static let minTextScale: CGFloat = 0.85
    static let pressDuration: Double = 0.2
}

// MARK: - Press feedback

/// Нажатие: сжатие до 0.92 и лёгкое затухание за 200 мс.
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
}

// MARK: - Shared label

private extension View {
    /// Общая геометрия подписи: одна строка, 56pt, по центру.
    func buttonLabel() -> some View {
        self
            .font(Theme.Typo.headline)
            .lineLimit(1)
            .minimumScaleFactor(ButtonMetrics.minTextScale)
            .frame(maxWidth: .infinity)
            .frame(minHeight: ButtonMetrics.height)
    }
}

// MARK: - Primary

/// Основная кнопка: янтарная заливка, пилюля 56pt.
/// Подпись всегда получает явный `onAccent` — не полагаемся на системный
/// контраст (на iOS 26 системный стиль мог давать невидимый текст).
struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = Capsule(style: .continuous)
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

/// Вторичная кнопка: block-поверхность, волосяной контур, та же пилюля.
struct SecondaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = Capsule(style: .continuous)
        return configuration.label
            .buttonLabel()
            .foregroundStyle(Theme.Color.textPrimary)
            .background(shape.fill(Theme.Color.surface2))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.stroke, lineWidth: ButtonMetrics.border))
            .contentShape(shape)
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
    }
}

// MARK: - Ghost

/// Призрачная кнопка: пунктирный янтарный контур, пилюля 56pt.
struct GhostButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = Capsule(style: .continuous)
        return configuration.label
            .buttonLabel()
            .foregroundStyle(Theme.Color.accent)
            .contentShape(shape)
            .overlay(
                shape.strokeBorder(
                    Theme.Color.accent.opacity(0.45),
                    style: StrokeStyle(lineWidth: ButtonMetrics.border, dash: ButtonMetrics.ghostDash)
                )
            )
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
    }
}

// MARK: - Quiet text action

/// Тихая кнопка-пилюля: accentSoft заливка, высота 44pt — область нажатия не меньше тап-таргета.
struct QuietButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = Capsule(style: .continuous)
        return configuration.label
            .font(Theme.Typo.subhead.weight(.semibold))
            .foregroundStyle(Theme.Color.accent)
            .lineLimit(1)
            .padding(.horizontal, Theme.Space.l)
            .frame(minHeight: ButtonMetrics.tapTarget)
            .background(shape.fill(Theme.Color.accentSoft))
            .contentShape(shape)
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
    }
}
