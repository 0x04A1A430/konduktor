import SwiftUI

// MARK: - IconBadge

/// Маленькая квадратная плашка под SF Symbol: 30x30, радиус 8, accentSoft.
struct IconBadge: View {
    let symbol: String
    var tint: Color
    var background: Color

    private enum Metrics {
        static let size: CGFloat = 30
        static let radius: CGFloat = 8
    }

    init(
        symbol: String,
        tint: Color = Theme.Color.accent,
        background: Color = Theme.Color.accentSoft
    ) {
        self.symbol = symbol
        self.tint = tint
        self.background = background
    }

    var body: some View {
        Image(systemName: symbol)
            .font(Theme.Typo.subhead)
            .foregroundStyle(tint)
            .frame(width: Metrics.size, height: Metrics.size)
            .background(
                RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                    .fill(background)
            )
            .accessibilityHidden(true)
    }
}
