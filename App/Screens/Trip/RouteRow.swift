import SwiftUI
import Core

/// Одна строка маршрута v4: время · узел рельса · название · данные справа.
/// Непрерывную линию рельса рисует RouteCard за строками.
struct RouteRow: View {
    let station: StationRuntime
    let isCurrent: Bool
    let isNext: Bool
    /// Километры от начала рейса до этой станции; `nil` — координат нет.
    let distanceKilometres: Double?
    /// Обратный отсчёт только у текущей/следующей станции.
    let countdown: TimeInterval?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    init(
        station: StationRuntime,
        isCurrent: Bool,
        isNext: Bool,
        distanceKilometres: Double? = nil,
        countdown: TimeInterval? = nil
    ) {
        self.station = station
        self.isCurrent = isCurrent
        self.isNext = isNext
        self.distanceKilometres = distanceKilometres
        self.countdown = countdown
    }

    var body: some View {
        HStack(alignment: .center, spacing: Metrics.columnSpacing) {
            timeColumn
                .frame(width: Metrics.timeWidth, alignment: .trailing)
            railColumn
                .frame(width: Metrics.railWidth)
            nameColumn
            Spacer(minLength: Theme.Space.inline)
            metaColumn
        }
        .padding(.horizontal, Metrics.hPadding)
        .frame(maxWidth: .infinity, minHeight: Metrics.rowHeight, alignment: .leading)
        .background(rowBackground)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.Color.separator)
                .frame(height: Metrics.hairline)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: - Time

    private var timeColumn: some View {
        VStack(alignment: .trailing, spacing: Metrics.timeSpacing) {
            Text(mainTime)
                .font(Theme.Typo.time)
                .foregroundStyle(isPassed ? Theme.Color.textTertiary : Theme.Color.textPrimary)
            if let secondaryTime = secondaryTime {
                Text(secondaryTime)
                    .font(Metrics.departureFont)
                    .foregroundStyle(Theme.Color.textTertiary)
            }
        }
        .lineLimit(1)
    }

    private var mainTime: String {
        let date = station.arrival ?? station.departure
        guard let date else { return "" }
        return TripFormat.clock(date, in: station.station.timeZone)
    }

    private var secondaryTime: String? {
        guard station.arrival != nil, let departure = station.departure else { return nil }
        return TripFormat.clock(departure, in: station.station.timeZone)
    }

    // MARK: - Rail node

    private var railColumn: some View {
        ZStack {
            if isCurrent && !reduceMotion {
                Circle()
                    .strokeBorder(Theme.Color.accent.opacity(Metrics.pulseOpacity), lineWidth: 2)
                    .frame(width: Metrics.currentRing, height: Metrics.currentRing)
                    .scaleEffect(pulse ? Metrics.pulseScale : 1)
                    .opacity(pulse ? 0 : 1)
            }
            nodeShape
        }
        .frame(width: Metrics.railWidth, height: Metrics.nodeHeight)
        .onAppear(perform: startPulse)
    }

    @ViewBuilder
    private var nodeShape: some View {
        if station.station.isTechnical {
            RoundedRectangle(cornerRadius: Metrics.diamondCorner, style: .continuous)
                .fill(nodeColor)
                .frame(width: Metrics.diamond, height: Metrics.diamond)
                .rotationEffect(.degrees(Metrics.diamondRotation))
        } else if isCurrent {
            ZStack {
                Circle()
                    .strokeBorder(Theme.Color.accent, lineWidth: Metrics.currentRingStroke)
                    .frame(width: Metrics.currentRing, height: Metrics.currentRing)
                Circle()
                    .fill(Theme.Color.accent)
                    .frame(width: Metrics.currentDot, height: Metrics.currentDot)
            }
        } else if isPassed {
            Circle()
                .fill(Theme.Color.textTertiary)
                .frame(width: Metrics.dot, height: Metrics.dot)
        } else {
            Circle()
                .strokeBorder(Theme.Color.textTertiary, lineWidth: Metrics.dotStroke)
                .frame(width: Metrics.dot, height: Metrics.dot)
        }
    }

    private var nodeColor: Color {
        if isCurrent { return Theme.Color.accent }
        return isPassed ? Theme.Color.textTertiary : Theme.Color.textSecondary
    }

    /// Один пульс только у текущей станции; при Reduce Motion не показывается.
    private func startPulse() {
        guard isCurrent, !reduceMotion else { return }
        withAnimation(.easeOut(duration: Metrics.pulseDuration)) {
            pulse = true
        }
    }

    // MARK: - Name

    private var nameColumn: some View {
        HStack(spacing: Theme.Space.xs) {
            Text(station.station.name)
                .font(isCurrent ? Theme.Typo.body.weight(.semibold) : Theme.Typo.body)
                .foregroundStyle(isPassed ? Theme.Color.textTertiary : Theme.Color.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
            if station.station.isTechnical {
                Text("тех.")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .lineLimit(1)
            }
            if hasNote {
                Circle()
                    .fill(Theme.Color.accent)
                    .frame(width: Metrics.noteDot, height: Metrics.noteDot)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var hasNote: Bool {
        guard let note = station.station.note else { return false }
        return !note.isEmpty
    }

    // MARK: - Trailing data

    /// Километры и обратный отсчёт — мелким моно справа, стрелка платформы — рядом.
    private var metaColumn: some View {
        VStack(alignment: .trailing, spacing: Metrics.metaSpacing) {
            HStack(spacing: Metrics.platformGap) {
                if let distanceText = distanceText {
                    Text(distanceText)
                        .font(Theme.Typo.monoSmall)
                        .foregroundStyle(Theme.Color.textTertiary)
                }
                if let platformGlyph = platformGlyph {
                    Image(systemName: platformGlyph)
                        .font(Metrics.platformFont)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .accessibilityLabel(platformLabel)
                }
            }
            if let countdownText = countdownText {
                Text(countdownText)
                    .font(Theme.Typo.monoSmall)
                    .foregroundStyle(Theme.Color.accent)
                    .lineLimit(1)
            }
        }
        .lineLimit(1)
    }

    private var distanceText: String? {
        guard let kilometres = distanceKilometres,
              kilometres.isFinite,
              kilometres >= Metrics.minimumShownKilometres else { return nil }
        return "\(Int(kilometres.rounded())) км"
    }

    private var countdownText: String? {
        guard let countdown = countdown, countdown > 0 else { return nil }
        return TripFormat.countdown(countdown)
    }

    private var platformGlyph: String? {
        switch station.station.platform {
        case .left: return "arrow.left"
        case .right: return "arrow.right"
        case .unknown: return nil
        }
    }

    private var platformLabel: String {
        switch station.station.platform {
        case .left: return "Платформа слева"
        case .right: return "Платформа справа"
        case .unknown: return ""
        }
    }

    // MARK: - State

    private var isPassed: Bool { station.status == .passed && !isCurrent }

    /// Текущая строка: accent wash на всю ширину + полоса 2pt слева, без скругления.
    @ViewBuilder
    private var rowBackground: some View {
        if isCurrent {
            Theme.Color.wash
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(Theme.Color.bar)
                        .frame(width: Metrics.currentBar)
                }
        } else {
            Color.clear
        }
    }
}

// MARK: - Metrics

extension RouteRow {
    /// Анатомия строки: 44 = контент в две строки, поля по 12 с краёв.
    /// Колонки: 12 (поле) + 44 (время) + 8 (зазор) + 16 (рельс) + текст + данные.
    enum Metrics {
        static let hPadding: CGFloat = Theme.Space.screen
        static let rowHeight: CGFloat = Theme.Metric.routeRowHeight
        static let columnSpacing: CGFloat = Theme.Space.s
        static let timeWidth: CGFloat = Theme.Metric.timeColumn
        static let timeSpacing: CGFloat = 1
        static let hairline: CGFloat = 1

        static let railWidth: CGFloat = Theme.Metric.railWidth
        static let nodeHeight: CGFloat = 16
        static let dot: CGFloat = 6
        static let dotStroke: CGFloat = 1
        static let currentRing: CGFloat = 10
        static let currentRingStroke: CGFloat = 2
        static let currentDot: CGFloat = 4
        static let diamond: CGFloat = 5
        static let diamondCorner: CGFloat = 1
        static let diamondRotation: Double = 45

        static let pulseScale: CGFloat = 1.9
        static let pulseOpacity: Double = 0.55
        static let pulseDuration: Double = 0.7

        static let departureFont = Font.system(size: 10, weight: .medium).monospacedDigit()
        static let platformFont = Font.system(size: 9, weight: .semibold)
        static let platformGap: CGFloat = 3
        static let metaSpacing: CGFloat = 1
        static let noteDot: CGFloat = 4
        static let minimumShownKilometres: Double = 0.5

        static let currentBar: CGFloat = 2
    }
}
