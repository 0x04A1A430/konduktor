import SwiftUI

// MARK: - IconBadge

/// Ведущая иконка: квадратный бейдж, r10, тихая заливка, глиф textSecondary.
/// API сохранён: `size`, `tint` и `background` можно переопределить.
struct IconBadge: View {
    let symbol: String
    var tint: Color
    var background: Color
    private let size: CGFloat

    private enum Metrics {
        static let radius: CGFloat = 10
        static let glyphRatio: CGFloat = 0.5
        static let minGlyph: CGFloat = 10
        static let maxGlyph: CGFloat = 16
    }

    init(
        symbol: String,
        size: CGFloat = Theme.Metric.iconBadge,
        tint: Color = Theme.Color.textSecondary,
        background: Color = Theme.Color.surfaceSubtle
    ) {
        self.symbol = symbol
        self.size = size
        self.tint = tint
        self.background = background
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: glyphSize, weight: .regular))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: Metrics.radius, style: .continuous)
                    .fill(background)
            )
            .accessibilityHidden(true)
    }

    /// 32 → 16pt, 20 → 10pt.
    private var glyphSize: CGFloat {
        min(Metrics.maxGlyph, max(Metrics.minGlyph, (size * Metrics.glyphRatio).rounded()))
    }
}
