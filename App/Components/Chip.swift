import SwiftUI

// MARK: - Tone

enum ChipTone {
    case neutral
    case accent
    case ok
    case late
    case warning
    case info

    var foreground: Color {
        switch self {
        case .neutral: return Theme.Color.textSecondary
        case .accent: return Theme.Color.accentText
        case .ok: return Theme.Color.ok
        case .late: return Theme.Color.error
        case .warning: return Theme.Color.warning
        case .info: return Theme.Color.info
        }
    }

    /// Заливка — сплошной тихий тон, без градиента.
    var background: Color {
        switch self {
        case .neutral: return Theme.Color.surfaceSubtle
        case .accent: return Theme.Color.accentSubtle
        case .ok: return Theme.Color.okSoft
        case .late: return Theme.Color.errorSoft
        case .warning: return Theme.Color.warningSoft
        case .info: return Theme.Color.infoSoft
        }
    }
}

// MARK: - Metrics

private enum ChipMetrics {
    static let height: CGFloat = Theme.Metric.chipHeight
    static let hPadding: CGFloat = 10
    static let symbolSize: CGFloat = 10
    static let spacing: CGFloat = Theme.Space.xs
    static let font = Font.system(size: 12, weight: .semibold)
}

// MARK: - Chip

/// Статусная метка-капсула: 26pt, поле 10, заливка тихого тона, текст 12 / 600.
struct Chip: View {
    let text: String
    var symbol: String?
    var tone: ChipTone
    var onTap: (() -> Void)?

    init(
        text: String,
        symbol: String? = nil,
        tone: ChipTone = .neutral,
        onTap: (() -> Void)? = nil
    ) {
        self.text = text
        self.symbol = symbol
        self.tone = tone
        self.onTap = onTap
    }

    var body: some View {
        if let onTap {
            Button {
                Haptics.selection()
                onTap()
            } label: {
                chipLabel
            }
            .buttonStyle(.plain)
            .accessibilityLabel(text)
        } else {
            chipLabel
        }
    }

    private var chipLabel: some View {
        HStack(spacing: ChipMetrics.spacing) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: ChipMetrics.symbolSize, weight: .semibold))
            }
            Text(LocalizedStringKey(text))
                .font(ChipMetrics.font)
                .lineLimit(1)
        }
        .foregroundStyle(tone.foreground)
        .padding(.horizontal, ChipMetrics.hPadding)
        .frame(minHeight: ChipMetrics.height)
        .background(Capsule().fill(tone.background))
        .contentShape(Capsule())
    }
}
