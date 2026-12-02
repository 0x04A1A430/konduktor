import SwiftUI

/// Пустое состояние экрана рейса.
struct EmptyTripView: View {
    let onStart: () -> Void
    let onDemo: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                Circle()
                    .fill(Theme.Color.accentSoft)
                Circle()
                    .strokeBorder(
                        Theme.Color.accent.opacity(Metrics.circleStrokeOpacity),
                        lineWidth: Metrics.circleStroke
                    )
                Image(systemName: "tram.fill")
                    .font(Metrics.symbolFont)
                    .foregroundStyle(Theme.Color.accent)
            }
            .frame(width: Metrics.circle, height: Metrics.circle)

            Text("Нет активного рейса")
                .font(Theme.Typo.title)
                .foregroundStyle(Theme.Color.textPrimary)
                .padding(.top, Theme.Space.xxl)

            Text("Добавь рейс, и я посчитаю время до каждой станции")
                .font(Theme.Typo.subhead)
                .foregroundStyle(Theme.Color.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: Metrics.subheadWidth)
                .padding(.top, Theme.Space.s)

            Button {
                Haptics.impact()
                onStart()
            } label: {
                Text("Начать рейс")
            }
            .buttonStyle(PrimaryButton())
            .padding(.top, Theme.Space.xxl)

            Button {
                Haptics.selection()
                onDemo()
            } label: {
                Text("Открыть демо-рейс")
                    .font(Theme.Typo.subhead)
                    .foregroundStyle(Theme.Color.accent)
                    .frame(height: Metrics.textButtonHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, Theme.Space.s)
        }
        .padding(.horizontal, Theme.Space.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Metrics

private enum Metrics {
    static let circle: CGFloat = 120
    static let circleStroke: CGFloat = 1
    static let circleStrokeOpacity: Double = 0.25
    static let symbolFont = Font.system(size: 52, weight: .regular)
    static let subheadWidth: CGFloat = 280
    static let textButtonHeight: CGFloat = 44
}
