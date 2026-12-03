import SwiftUI

/// Компактная пилюля с таймером, пока герой-панель ушла вверх.
/// Капсула 40pt: заливка elevated, контур 1pt, без стекла.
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
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.accent)
                    .accessibilityHidden(true)

                Text(stationName)
                    .font(Theme.Typo.footnote.weight(.semibold))
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: Metrics.nameWidth, alignment: .leading)

                Text(CountdownText.make(countdown, showSeconds: showSeconds))
                    .font(Theme.Typo.subhead.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, Theme.Space.l)
            .frame(height: Metrics.height)
            .background(Capsule().fill(Theme.Color.raised))
            .overlay(Capsule().strokeBorder(Theme.Color.line, lineWidth: Metrics.border))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(stationName)
    }
}

// MARK: - Metrics

private enum Metrics {
    static let height: CGFloat = 40
    static let nameWidth: CGFloat = 150
    static let border: CGFloat = 1
}
