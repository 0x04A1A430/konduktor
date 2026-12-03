import SwiftUI

/// Пустое состояние экрана рейса.
struct EmptyTripView: View {
    let onStart: () -> Void
    let onDemo: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        VStack(spacing: 0) {
            emblem

            Text("Нет активного рейса")
                .font(Theme.Typo.title)
                .foregroundStyle(Theme.Color.textPrimary)
                .multilineTextAlignment(.center)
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
            }
            .buttonStyle(QuietButton())
            .padding(.top, Theme.Space.m)
        }
        .padding(.horizontal, Theme.Space.screen)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private var emblem: some View {
        ZStack {
            Circle()
                .fill(Theme.Color.accentSoft)
            Circle()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Theme.Color.accent.opacity(Metrics.ringTopOpacity),
                            Theme.Color.accent.opacity(Metrics.ringBottomOpacity),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: Metrics.circleStroke
                )
            Image(systemName: "tram.fill")
                .font(Metrics.symbolFont)
                .foregroundStyle(Theme.Color.accent)
        }
        .frame(width: Metrics.circle, height: Metrics.circle)
    }
}

// MARK: - Metrics

private enum Metrics {
    static let circle: CGFloat = 120
    static let circleStroke: CGFloat = 1
    static let ringTopOpacity: Double = 0.45
    static let ringBottomOpacity: Double = 0.10
    static let symbolFont = Font.system(size: 52, weight: .regular)
    static let subheadWidth: CGFloat = 280
    static let rise: CGFloat = 10
    static let appearDuration: Double = 0.45
}
