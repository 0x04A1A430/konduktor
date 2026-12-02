import SwiftUI

/// Компактная пилюля с таймером, пока герой-карточка ушла вверх.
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
                    .font(Theme.Typo.time)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, Theme.Space.m)
            .frame(height: Metrics.height)
            .glassSurface(in: Capsule(), interactive: true)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(stationName)
    }
}

// MARK: - Metrics

private enum Metrics {
    static let height: CGFloat = 40
    static let nameWidth: CGFloat = 140
    static let symbolFont = Font.system(size: 13, weight: .medium)
}
