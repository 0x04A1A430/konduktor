import SwiftUI

/// Пустое состояние экрана рейса: центрированная композиция с тихим кругом.
struct EmptyTripView: View {
    let onStart: () -> Void
    let onDemo: () -> Void

    @EnvironmentObject private var store: TripStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 0) {
            badge

            Text("Нет активного рейса")
                .font(Theme.Typo.title1)
                .foregroundStyle(Theme.Color.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.top, Theme.Space.xl)

            Text("Добавь рейс, и я посчитаю время до каждой станции")
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textSecondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, Theme.Space.s)

            Button {
                Haptics.impact()
                onStart()
            } label: {
                Text("Начать рейс")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButton())
            .frame(maxWidth: .infinity)
            .padding(.top, Theme.Space.xxl)

            Button {
                Haptics.selection()
                onDemo()
            } label: {
                Text("Открыть демо-рейс")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(QuietButton())
            .frame(maxWidth: .infinity)
            .padding(.top, Theme.Space.s)

            // Обратный рейс — сразу после завершения предыдущего.
            if store.canStartReverseTrip {
                Button {
                    Haptics.impact()
                    store.startReverseTrip()
                } label: {
                    Text("Обратный рейс")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(QuietButton())
                .frame(maxWidth: .infinity)
                .padding(.top, Theme.Space.s)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, Theme.Space.screen)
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

    // MARK: - Badge

    /// Тихий круг с поездом: иконка 44 сосредоточена в круге 72.
    private var badge: some View {
        ZStack {
            Circle()
                .fill(Theme.Color.accentSoft)
                .frame(width: Metrics.circle, height: Metrics.circle)

            Image(systemName: "tram.fill")
                .font(.system(size: Metrics.iconFont, weight: .regular))
                .foregroundStyle(Theme.Color.accent)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Metrics

private enum Metrics {
    static let circle: CGFloat = 72
    static let iconFont: CGFloat = 44
    static let rise: CGFloat = 4
    static let appearDuration: Double = 0.2
}
