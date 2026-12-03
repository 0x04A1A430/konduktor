import SwiftUI

/// Компактная пилюля с таймером, пока герой-панель ушла вверх.
/// Стекло разрешено только здесь (плавающий контрол); без стекла — капсула surface2.
struct MiniTimerPill: View {
    let stationName: String
    let countdown: TimeInterval?
    let showSeconds: Bool
    let onTap: () -> Void

    init(
        stationName: String,
        countdown: TimeInterval?,
        showSeconds: Bool = true,
        onTap: @escaping () -> Void
    ) {
        self.stationName = stationName
        self.countdown = countdown
        self.showSeconds = showSeconds
        self.onTap = onTap
    }

    var body: some View {
        Button {
            Haptics.selection()
            onTap()
        } label: {
            HStack(spacing: Theme.Space.s) {
                Image(systemName: "tram.fill")
                    .font(Metrics.symbolFont)
                    .foregroundStyle(Theme.Color.accent)

                Text(stationName)
                    .font(Theme.Typo.footnote.weight(.semibold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: Metrics.nameWidth, alignment: .leading)

                Text(CountdownText.make(countdown, showSeconds: showSeconds))
                    .font(Metrics.timerFont)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, Theme.Space.m)
            .frame(height: Metrics.height)
            .modifier(PillSurface())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(stationName)
    }
}

// MARK: - Surface

/// Стекло, если доступно; иначе плоская капсула surface2 с контуром 1pt.
private struct PillSurface: ViewModifier {
    func body(content: Content) -> some View {
        if Platform.isGlass {
            content.glassSurface(in: Capsule(), interactive: true)
        } else {
            content
                .background(Capsule().fill(Theme.Color.surface2))
                .overlay(Capsule().strokeBorder(Theme.Color.line, lineWidth: Metrics.border))
        }
    }
}

// MARK: - Metrics

private enum Metrics {
    static let height: CGFloat = 36
    static let nameWidth: CGFloat = 140
    static let border: CGFloat = 1
    static let symbolFont = Font.system(size: 12, weight: .medium)
    static let timerFont = Font.system(size: 12, weight: .semibold).monospacedDigit()
}
