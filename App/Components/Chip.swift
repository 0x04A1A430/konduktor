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
        case .accent: return Theme.Color.onPrimaryContainer
        case .ok: return Theme.Color.ok
        case .late: return Theme.Color.error
        case .warning: return Theme.Color.warning
        case .info: return Theme.Color.info
        }
    }

    /// Заливка — сплошной тихий тон, без градиента.
    var background: Color {
        switch self {
        case .neutral: return Theme.Color.surfaceContainerHighest
        case .accent: return Theme.Color.primaryContainer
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
    static let radius: CGFloat = Theme.Radius.chip
    static let hPadding: CGFloat = 8
    static let symbolSize: CGFloat = 10
    static let spacing: CGFloat = Theme.Space.xs
    static let font = Theme.Typo.footnote.weight(.semibold)
}

// MARK: - Chip

/// Статусная метка M3: 26pt, r8, поле 8, тональная заливка 12–16%,
/// текст 12 / 600 в тон заливки.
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
        let shape = RoundedRectangle(cornerRadius: ChipMetrics.radius, style: .continuous)
        return HStack(spacing: ChipMetrics.spacing) {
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
        .background(shape.fill(tone.background))
        .contentShape(shape)
    }
}
