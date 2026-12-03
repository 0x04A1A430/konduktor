import SwiftUI

// MARK: - Tone

enum ChipTone {
    case neutral
    case accent
    case ok
    case late

    var foreground: Color {
        switch self {
        case .neutral: return Theme.Color.textSecondary
        case .accent: return Theme.Color.accent
        case .ok: return Theme.Color.ok
        case .late: return Theme.Color.late
        }
    }

    /// Заливка — тон 12 %: ровная, без градиента.
    var background: Color {
        switch self {
        case .neutral: return Theme.Color.textSecondary.opacity(0.12)
        case .accent: return Theme.Color.accentSoft
        case .ok: return Theme.Color.okSoft
        case .late: return Theme.Color.lateSoft
        }
    }
}

// MARK: - Metrics

private enum ChipMetrics {
    static let height: CGFloat = Theme.Metric.chipHeight
    static let hPadding: CGFloat = 8
    static let radius: CGFloat = Theme.Radius.chip
    static let symbolSize: CGFloat = 9
    static let spacing: CGFloat = Theme.Space.xs
}

// MARK: - Chip

/// Статусная метка: 22pt, r6, заливка тона 12 %, текст 11 / 600.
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
                .font(Theme.Typo.footnote.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(tone.foreground)
        .padding(.horizontal, ChipMetrics.hPadding)
        .frame(minHeight: ChipMetrics.height)
        .background(chipShape.fill(tone.background))
        .contentShape(chipShape)
    }

    private var chipShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: ChipMetrics.radius, style: .continuous)
    }
}
