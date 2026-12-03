import SwiftUI
import Core

/// Статус рейса: «По графику» / «Опаздывает +12 мин» / «Впереди −3 мин».
/// Капсула 26pt, точка 6pt, текст 12 semibold, заливка тона.
/// Тап открывает шторку задержки (обработчик приходит снаружи).
struct StatusChip: View {
    let delayMinutes: Int
    let onTap: (() -> Void)?

    init(delayMinutes: Int, onTap: (() -> Void)? = nil) {
        self.delayMinutes = delayMinutes
        self.onTap = onTap
    }

    private var tone: Tone {
        if delayMinutes == 0 { return .ok }
        return delayMinutes > 0 ? .late : .accent
    }

    private var title: LocalizedStringKey {
        if delayMinutes == 0 { return "По графику" }
        if delayMinutes > 0 {
            return "Опаздывает +\(delayMinutes) мин"
        }
        return "Впереди −\(delayMinutes.magnitude) мин"
    }

    var body: some View {
        if let onTap {
            Button {
                Haptics.selection()
                onTap()
            } label: {
                content
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title)
        } else {
            content
                .accessibilityElement(children: .combine)
                .accessibilityLabel(title)
        }
    }

    private var content: some View {
        HStack(spacing: Metrics.dotGap) {
            Circle()
                .fill(tone.foreground)
                .frame(width: Metrics.dot, height: Metrics.dot)
                .accessibilityHidden(true)

            Text(title)
                .font(Theme.Typo.caption)
                .foregroundStyle(tone.foreground)
                .lineLimit(1)
        }
        .padding(.horizontal, Metrics.hPadding)
        .frame(height: Metrics.height)
        .background(Capsule().fill(tone.background))
        .contentShape(Capsule())
        .fixedSize()
    }

    // MARK: - Tone

    private enum Tone {
        case ok
        case late
        case accent

        var foreground: Color {
            switch self {
            case .ok: return Theme.Color.ok
            case .late: return Theme.Color.late
            case .accent: return Theme.Color.accent
            }
        }

        var background: Color {
            switch self {
            case .ok: return Theme.Color.okSoft
            case .late: return Theme.Color.lateSoft
            case .accent: return Theme.Color.accentSoft
            }
        }
    }

    // MARK: - Metrics

    private enum Metrics {
        static let height: CGFloat = 26
        static let hPadding: CGFloat = 10
        static let dot: CGFloat = 6
        static let dotGap: CGFloat = 6
    }
}
