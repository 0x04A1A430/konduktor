import SwiftUI
import Core

/// Статус рейса: «По графику» / «Опаздывает +12 мин» / «Впереди −3 мин».
/// Тап открывает шторку задержки (обработчик приходит снаружи).
struct StatusChip: View {

    enum Tone {
        case ok
        case late
        case accent

        var color: Color {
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

        var symbol: String {
            switch self {
            case .ok: return "checkmark.circle.fill"
            case .late: return "exclamationmark.triangle.fill"
            case .accent: return "bolt.fill"
            }
        }
    }

    let delayMinutes: Int
    let onTap: () -> Void

    init(delayMinutes: Int, onTap: @escaping () -> Void) {
        self.delayMinutes = delayMinutes
        self.onTap = onTap
    }

    private var tone: Tone {
        if delayMinutes == 0 { return .ok }
        return delayMinutes > 0 ? .late : .accent
    }

    private var title: String {
        if delayMinutes == 0 { return "По графику" }
        if delayMinutes > 0 {
            return "Опаздывает " + TripFormat.signedMinutes(delayMinutes)
        }
        return "Впереди " + TripFormat.signedMinutes(delayMinutes)
    }

    var body: some View {
        Button {
            Haptics.selection()
            onTap()
        } label: {
            HStack(spacing: Theme.Space.xs) {
                Image(systemName: tone.symbol)
                    .font(Theme.Typo.caption)
                Text(title)
                    .font(Theme.Typo.footnote.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(tone.color)
            .padding(.horizontal, Metrics.hPadding)
            .frame(height: Metrics.height)
            .modifier(StatusChipSurface(tone: tone))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

// MARK: - Surface

private enum Metrics {
    static let height: CGFloat = 28
    static let hPadding: CGFloat = 10
    static let border: CGFloat = 1
    static let borderOpacity: Double = 0.25
}

private struct StatusChipSurface: ViewModifier {
    let tone: StatusChip.Tone

    func body(content: Content) -> some View {
        if Platform.isGlass {
            // Тинт тем же цветом, что и текст, делал подпись невидимой на стекле iOS 26.
            content.glassSurface(in: Capsule(), tint: nil, interactive: true)
        } else {
            content
                .background(Capsule().fill(tone.background))
                .overlay(
                    Capsule().strokeBorder(
                        tone.color.opacity(Metrics.borderOpacity),
                        lineWidth: Metrics.border
                    )
                )
        }
    }
}
