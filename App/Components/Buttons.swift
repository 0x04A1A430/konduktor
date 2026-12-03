import SwiftUI

// MARK: - Metrics

private enum ButtonMetrics {
    static let height: CGFloat = 56
    static let compactHeight: CGFloat = 52
    static let tapTarget: CGFloat = 44
    static let border: CGFloat = 1
    static let pressedScale: CGFloat = 0.97
    static let disabledOpacity: Double = 0.4
    static let ghostOpacity: Double = 0.45
    static let ghostDash: [CGFloat] = [6, 4]
    static let minTextScale: CGFloat = 0.85
}

// MARK: - Press feedback

private struct PressEffect: ViewModifier {
    let isPressed: Bool
    let isEnabled: Bool

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed && isEnabled ? ButtonMetrics.pressedScale : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.7), value: isPressed)
    }
}

private extension View {
    func pressEffect(isPressed: Bool, isEnabled: Bool) -> some View {
        modifier(PressEffect(isPressed: isPressed, isEnabled: isEnabled))
    }
}

// MARK: - Primary

/// Основная кнопка: янтарная заливка, 56pt минимум, радиус 18.
/// Подпись всегда получает явный `onAccent` — не полагаемся на системный
/// контраст (на iOS 26 системный стиль мог давать невидимый текст).
struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
        return configuration.label
            .font(Theme.Typo.headline)
            .foregroundStyle(Theme.Color.onAccent)
            .lineLimit(1)
            .minimumScaleFactor(ButtonMetrics.minTextScale)
            .frame(maxWidth: .infinity)
            .frame(minHeight: ButtonMetrics.height)
            .background(shape.fill(Theme.Color.accent))
            .clipShape(shape)
            .contentShape(shape)
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
            .opacity(isEnabled ? 1 : ButtonMetrics.disabledOpacity)
    }
}

// MARK: - Secondary

/// Вторичная кнопка: surface2, 1pt stroke, та же геометрия.
struct SecondaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.button, style: .continuous)
        return configuration.label
            .font(Theme.Typo.headline)
            .foregroundStyle(Theme.Color.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(ButtonMetrics.minTextScale)
            .frame(maxWidth: .infinity)
            .frame(minHeight: ButtonMetrics.height)
            .background(shape.fill(Theme.Color.surface2))
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.Color.stroke, lineWidth: ButtonMetrics.border))
            .contentShape(shape)
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
            .opacity(isEnabled ? 1 : ButtonMetrics.disabledOpacity)
    }
}

// MARK: - Ghost

/// Призрачная кнопка: пунктирная рамка accent, радиус 14, высота 52.
struct GhostButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
        return configuration.label
            .font(Theme.Typo.headline)
            .foregroundStyle(Theme.Color.accent)
            .lineLimit(1)
            .minimumScaleFactor(ButtonMetrics.minTextScale)
            .frame(maxWidth: .infinity)
            .frame(minHeight: ButtonMetrics.compactHeight)
            .contentShape(shape)
            .overlay(
                shape.strokeBorder(
                    Theme.Color.accent.opacity(ButtonMetrics.ghostOpacity),
                    style: StrokeStyle(lineWidth: ButtonMetrics.border, dash: ButtonMetrics.ghostDash)
                )
            )
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
            .opacity(isEnabled ? 1 : ButtonMetrics.disabledOpacity)
    }
}

// MARK: - Quiet text action

/// Текстовая кнопка-пилюля: всегда видимая, с явным цветом и областью нажатия 44pt.
struct QuietButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let shape = Capsule()
        return configuration.label
            .font(Theme.Typo.subhead.weight(.semibold))
            .foregroundStyle(Theme.Color.accent)
            .lineLimit(1)
            .padding(.horizontal, Theme.Space.l)
            .frame(minHeight: ButtonMetrics.tapTarget)
            .background(shape.fill(Theme.Color.accentSoft))
            .contentShape(shape)
            .pressEffect(isPressed: configuration.isPressed, isEnabled: isEnabled)
            .opacity(isEnabled ? 1 : ButtonMetrics.disabledOpacity)
    }
}
