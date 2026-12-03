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

    var background: Color {
        switch self {
        case .neutral: return Theme.Color.surface3
        case .accent: return Theme.Color.accentSoft
        case .ok: return Theme.Color.okSoft
        case .late: return Theme.Color.lateSoft
        }
    }
}

// MARK: - Metrics

private enum ChipMetrics {
    static let height: CGFloat = Theme.Metric.chipHeight
    static let hPadding: CGFloat = 10
    static let radius: CGFloat = Theme.Radius.chip
}

// MARK: - Chip

/// Тональная метка: радиус 8, высота 28, заливка тона 14 %, текст тем же тоном.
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
        HStack(spacing: Theme.Space.xs) {
            if let symbol {
                Image(systemName: symbol)
                    .font(Theme.Typo.caption2.weight(.semibold))
            }
            Text(LocalizedStringKey(text))
                .font(Theme.Typo.footnote.weight(.semibold))
                .tracking(0.2)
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
