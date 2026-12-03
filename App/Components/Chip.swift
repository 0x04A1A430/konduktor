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
    static let height: CGFloat = 28
    static let hPadding: CGFloat = 10
}

// MARK: - Chip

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
                    .font(Theme.Typo.caption)
            }
            Text(LocalizedStringKey(text))
                .font(Theme.Typo.footnote.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(tone.foreground)
        .padding(.horizontal, ChipMetrics.hPadding)
        .frame(minHeight: ChipMetrics.height)
        .background(Capsule().fill(tone.background))
        .overlay(Capsule().strokeBorder(Theme.Color.stroke, lineWidth: 1))
        .contentShape(Capsule())
    }
}
