import SwiftUI

/// Пустое состояние экрана рейса v4: слева, без иллюстраций и кругов.
struct EmptyTripView: View {
    let onStart: () -> Void
    let onDemo: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("НЕТ РЕЙСА")
                .font(Theme.Typo.caption)
                .tracking(Theme.Metric.captionTracking)
                .foregroundStyle(Theme.Color.textTertiary)

            Text("Нет активного рейса")
                .font(Theme.Typo.largeTitle)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(2)
                .padding(.top, Metrics.titleTop)

            Text("Добавь рейс, и я посчитаю время до каждой станции")
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Theme.Space.s)

            Button {
                Haptics.impact()
                onStart()
            } label: {
                Text("Начать рейс")
            }
            .buttonStyle(PrimaryButton())
            .padding(.top, Metrics.buttonTop)

            Button {
                Haptics.selection()
                onDemo()
            } label: {
                Text("Открыть демо-рейс")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(QuietButton())
            .padding(.top, Metrics.demoTop)
        }
        .padding(.horizontal, Theme.Space.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .opacity(appeared ? 1 : 0)
        .offset(y: appeared ? 0 : Metrics.rise)
        .onAppear {
            guard !reduceMotion else {
                appeared = true
                return
            }
            withAnimation(.easeOut(duration: Metrics.appearDuration)) {
                appeared = true
            }
        }
    }
}

// MARK: - Metrics

private enum Metrics {
    static let titleTop: CGFloat = Theme.Space.s
    static let buttonTop: CGFloat = Theme.Space.xxl
    static let demoTop: CGFloat = Theme.Space.s
    static let rise: CGFloat = 4
    static let appearDuration: Double = 0.2
}
