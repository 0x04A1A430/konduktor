import SwiftUI

// MARK: - IconBadge

/// Ведущая иконка-плитка: 40x40, радиус 12, accentSoft, символ 18pt.
/// Размер 24 используется в `HintCard` как компактная плитка.
struct IconBadge: View {
    let symbol: String
    var tint: Color
    var background: Color
    private let size: CGFloat

    private enum Metrics {
        static let maxRadius: CGFloat = 12
    }

    init(
        symbol: String,
        size: CGFloat = Theme.Metric.iconBadge,
        tint: Color = Theme.Color.accent,
        background: Color = Theme.Color.accentSoft
    ) {
        self.symbol = symbol
        self.size = size
        self.tint = tint
        self.background = background
    }

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: glyphSize, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(background)
            )
            .accessibilityHidden(true)
    }

    /// 40 → 18pt, 24 → 11pt.
    private var glyphSize: CGFloat {
        max(11, (size * 0.45).rounded())
    }

    private var radius: CGFloat {
        min(Metrics.maxRadius, (size * 0.3).rounded())
    }
}
