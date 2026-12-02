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
        .frame(height: ChipMetrics.height)
        .background(Capsule().fill(tone.background))
        .contentShape(Capsule())
    }
}

// MARK: - Status chip

private struct StatusChipBackground: ViewModifier {
    let tone: ChipTone

    func body(content: Content) -> some View {
        if Platform.isGlass {
            content.glassSurface(in: Capsule(), tint: tone.foreground, interactive: true)
        } else {
            content.background(Capsule().fill(tone.background))
        }
    }
}

struct StatusChip: View {
    let delayMinutes: Int

    init(delayMinutes: Int) {
        self.delayMinutes = delayMinutes
    }

    private var tone: ChipTone {
        if delayMinutes == 0 { return .ok }
        return delayMinutes > 0 ? .late : .accent
    }

    private var symbol: String {
        if delayMinutes == 0 { return "checkmark.circle.fill" }
        return delayMinutes > 0 ? "exclamationmark.triangle.fill" : "bolt.fill"
    }

    private var title: String {
        if delayMinutes == 0 { return "По графику" }
        if delayMinutes > 0 { return "Опаздывает +\(delayMinutes) мин" }
        return "Впереди −\(abs(delayMinutes)) мин"
    }

    var body: some View {
        Button {
            Haptics.selection()
        } label: {
            HStack(spacing: Theme.Space.xs) {
                Image(systemName: symbol)
                    .font(Theme.Typo.caption)
                Text(LocalizedStringKey(title))
                    .font(Theme.Typo.footnote.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(tone.foreground)
            .padding(.horizontal, ChipMetrics.hPadding)
            .frame(height: ChipMetrics.height)
            .modifier(StatusChipBackground(tone: tone))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}
