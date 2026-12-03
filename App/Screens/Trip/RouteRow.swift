import SwiftUI
import Core

/// Одна строка маршрута: время · узел рельса · название и детали.
/// Непрерывную линию рельса рисует RouteCard за строками.
struct RouteRow: View {
    let station: StationRuntime
    let isFirst: Bool
    let isLast: Bool
    let isCurrent: Bool
    let isNext: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var haloOn = false

    init(station: StationRuntime, isFirst: Bool, isLast: Bool, isCurrent: Bool, isNext: Bool) {
        self.station = station
        self.isFirst = isFirst
        self.isLast = isLast
        self.isCurrent = isCurrent
        self.isNext = isNext
    }

    private var isHighlighted: Bool { isCurrent || isNext }

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            timeColumn
            railColumn
            textColumn
        }
        .frame(maxWidth: .infinity, minHeight: Metrics.innerMinHeight, alignment: .leading)
        .background(rowBackground)
        .padding(Theme.Space.s)
        .contentShape(Rectangle())
    }

    // MARK: - Time

    private var timeColumn: some View {
        VStack(alignment: .trailing, spacing: Metrics.timeSpacing) {
            Text(mainTime)
                .font(Theme.Typo.time)
                .foregroundStyle(isPassed ? Theme.Color.textTertiary : Theme.Color.textPrimary)
            if let secondaryTime = secondaryTime {
                Text(secondaryTime)
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.Color.textTertiary)
            }
        }
        .lineLimit(1)
        .frame(width: Metrics.timeWidth, alignment: .trailing)
    }

    private var mainTime: String {
        let date = station.arrival ?? station.departure
        guard let date = date else { return "" }
        return TripFormat.clock(date, in: station.station.timeZone)
    }

    private var secondaryTime: String? {
        guard !isFirst, !isLast,
              station.arrival != nil,
              let departure = station.departure else { return nil }
        return TripFormat.clock(departure, in: station.station.timeZone)
    }

    // MARK: - Rail node

    private var railColumn: some View {
        ZStack {
            if isHighlighted && !reduceMotion {
                Circle()
                    .fill(Theme.Color.accent)
                    .frame(width: Metrics.ring, height: Metrics.ring)
                    .scaleEffect(haloOn ? Metrics.haloScale : 1)
                    .opacity(haloOn ? 0 : Metrics.haloOpacity)
                    .animation(
                        .easeOut(duration: Metrics.haloDuration)
                            .repeatForever(autoreverses: false),
                        value: haloOn
                    )
            }
            if isHighlighted {
                Circle()
                    .strokeBorder(Theme.Color.accent, lineWidth: Metrics.ringStroke)
                    .frame(width: Metrics.ring, height: Metrics.ring)
            }
            pointShape
        }
        .frame(width: Metrics.railWidth, height: Metrics.nodeHeight)
        .onAppear {
            guard isHighlighted, !reduceMotion else { return }
            haloOn = true
        }
    }

    @ViewBuilder
    private var pointShape: some View {
        if station.station.isTechnical {
            RoundedRectangle(cornerRadius: Metrics.diamondCorner, style: .continuous)
                .fill(pointColor)
                .frame(width: Metrics.diamond, height: Metrics.diamond)
                .rotationEffect(.degrees(Metrics.diamondRotation))
        } else if isHighlighted {
            Circle()
                .fill(Theme.Color.accent)
                .frame(width: Metrics.dotCore, height: Metrics.dotCore)
        } else if isPassed {
            Circle()
                .fill(Theme.Color.textTertiary)
                .frame(width: Metrics.dot, height: Metrics.dot)
        } else {
            Circle()
                .strokeBorder(Theme.Color.textSecondary, lineWidth: Metrics.dotStroke)
                .frame(width: Metrics.dot, height: Metrics.dot)
        }
    }

    private var pointColor: Color {
        if isHighlighted { return Theme.Color.accent }
        return isPassed ? Theme.Color.textTertiary : Theme.Color.textSecondary
    }

    // MARK: - Text

    private var textColumn: some View {
        VStack(alignment: .leading, spacing: Metrics.textSpacing) {
            HStack(spacing: Theme.Space.xs) {
                Text(station.station.name)
                    .font(Theme.Typo.headline)
                    .foregroundStyle(isPassed ? Theme.Color.textTertiary : Theme.Color.textPrimary)
                    .lineLimit(Metrics.nameLines)
                if station.station.isTechnical {
                    technicalChip
                }
            }
            if let detail = detailText {
                Text(detail)
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .lineLimit(1)
            }
            if let note = station.station.note, !note.isEmpty {
                Text(note)
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.accent)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var detailText: String? {
        var parts: [String] = []
        if let dwell = station.station.dwellMinutes, dwell > 0 {
            parts.append("стоянка \(dwell) мин")
        }
        switch station.station.platform {
        case .left: parts.append("лево")
        case .right: parts.append("право")
        case .unknown: break
        }
        guard !parts.isEmpty else { return nil }
        return parts.joined(separator: " · ")
    }

    private var technicalChip: some View {
        Text("тех.")
            .font(Theme.Typo.caption)
            .foregroundStyle(Theme.Color.textTertiary)
            .lineLimit(1)
            .padding(.horizontal, Metrics.techChipHPadding)
            .padding(.vertical, Metrics.techChipVPadding)
            .background(Capsule().fill(Theme.Color.surface3))
    }

    // MARK: - State

    private var isPassed: Bool { station.status == .passed }

    @ViewBuilder
    private var rowBackground: some View {
        if isCurrent {
            RoundedRectangle(cornerRadius: Metrics.currentCorner, style: .continuous)
                .fill(Theme.Color.accent.opacity(Metrics.currentFillOpacity))
        } else {
            Color.clear
        }
    }
}

// MARK: - Metrics

private enum Metrics {
    static let minHeight: CGFloat = 64
    static let innerMinHeight: CGFloat = minHeight - 2 * 8
    static let timeWidth: CGFloat = 56
    static let railWidth: CGFloat = 24
    static let nodeHeight: CGFloat = 24
    static let timeSpacing: CGFloat = 2
    static let textSpacing: CGFloat = 3
    static let nameLines: Int = 2

    static let dot: CGFloat = 10
    static let dotCore: CGFloat = 8
    static let dotStroke: CGFloat = 1.5
    static let ring: CGFloat = 18
    static let ringStroke: CGFloat = 3
    static let haloScale: CGFloat = 1.9
    static let haloOpacity: Double = 0.5
    static let haloDuration: Double = 1.6

    static let diamond: CGFloat = 8
    static let diamondCorner: CGFloat = 1
    static let diamondRotation: Double = 45

    static let currentCorner: CGFloat = 16
    static let currentFillOpacity: Double = 0.16
    static let techChipHPadding: CGFloat = 6
    static let techChipVPadding: CGFloat = 2
}
