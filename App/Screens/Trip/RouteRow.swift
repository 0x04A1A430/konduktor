import SwiftUI
import Core

/// Строка таймлайна: один тонкий пунктирный рельс, узел станции, название и времена справа.
/// Рельс тянется от центра узла к соседям и рвётся на первой/последней строке.
/// Обратного отсчёта в строках нет: общее время живёт в шапке экрана.
struct RouteRow: View {
    let station: StationRuntime
    let isCurrent: Bool
    let isNext: Bool
    /// Станция, которую поезд только что прошёл: тихий акцент без заливки и бара.
    let isJustPassed: Bool
    let isFirst: Bool
    let isLast: Bool
    /// Километры от начала рейса до этой станции; `nil` — координат нет.
    let distanceKilometres: Double?
    /// Нижняя линия строки; под разделителем дня она не нужна.
    let showsSeparator: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    init(
        station: StationRuntime,
        isCurrent: Bool,
        isNext: Bool,
        isJustPassed: Bool = false,
        isFirst: Bool = false,
        isLast: Bool = false,
        distanceKilometres: Double? = nil,
        showsSeparator: Bool = true
    ) {
        self.station = station
        self.isCurrent = isCurrent
        self.isNext = isNext
        self.isJustPassed = isJustPassed
        self.isFirst = isFirst
        self.isLast = isLast
        self.distanceKilometres = distanceKilometres
        self.showsSeparator = showsSeparator
    }

    var body: some View {
        HStack(alignment: .center, spacing: Metrics.columnSpacing) {
            railColumn
                .frame(width: Metrics.railColumnWidth)

            nameColumn

            timeColumn
                .frame(width: Metrics.timeWidth, alignment: .trailing)
        }
        .padding(.vertical, Metrics.verticalPadding)
        .frame(maxWidth: .infinity, minHeight: Metrics.rowHeight, alignment: .leading)
        .background(railBackground)
        .background(currentWash)
        .overlay(alignment: .leading) { currentBar }
        .overlay(alignment: .bottom) {
            if !isLast && showsSeparator {
                Rectangle()
                    .fill(Theme.Color.separator.opacity(Metrics.separatorOpacity))
                    .frame(height: Theme.Metric.hairline)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // MARK: - Rail

    /// Пунктирный рельс: два отрезка на строку — от узла вверх и вниз.
    /// Штрих 4 / просвет 3, толщина 1, круглые торцы.
    /// Участок перед текущей станцией (и сразу за только что пройденной) — акцентом.
    private var railBackground: some View {
        GeometryReader { geo in
            let x = Metrics.railColumnWidth / 2
            let center = geo.size.height / 2
            ZStack(alignment: .topLeading) {
                if !isFirst {
                    railSegment(
                        from: CGPoint(x: x, y: 0),
                        to: CGPoint(x: x, y: center),
                        color: isCurrent
                            ? Theme.Color.accent.opacity(Metrics.approachOpacity)
                            : Theme.Color.borderSubtle
                    )
                }
                if !isLast {
                    railSegment(
                        from: CGPoint(x: x, y: center),
                        to: CGPoint(x: x, y: geo.size.height),
                        color: isJustPassed
                            ? Theme.Color.accent.opacity(Metrics.approachOpacity)
                            : Theme.Color.borderSubtle
                    )
                }
            }
        }
        .allowsHitTesting(false)
    }

    private func railSegment(from: CGPoint, to: CGPoint, color: Color) -> some View {
        Path { path in
            path.move(to: from)
            path.addLine(to: to)
        }
        .stroke(
            color,
            style: StrokeStyle(
                lineWidth: Metrics.railLineWidth,
                lineCap: .round,
                dash: Metrics.railDash
            )
        )
    }

    /// Узел: текущий — accent 8pt с кольцом 1.5pt, только что пройденный — accent 45%,
    /// пройденный — заливка, будущий — полый контур.
    private var railColumn: some View {
        ZStack {
            if isCurrent {
                Circle()
                    .strokeBorder(Theme.Color.accent.opacity(Metrics.ringOpacity), lineWidth: Metrics.ringWidth)
                    .frame(width: Metrics.ring, height: Metrics.ring)
                    .scaleEffect(pulse ? Metrics.pulseScale : 1)
                    .opacity(pulse ? Metrics.pulseOpacity : 1)
            }

            nodeShape
        }
        .frame(width: Metrics.railColumnWidth, height: Metrics.nodeArea)
        .onAppear(perform: startPulse)
    }

    @ViewBuilder
    private var nodeShape: some View {
        if isCurrent {
            Circle()
                .fill(Theme.Color.accent)
                .frame(width: Metrics.dot, height: Metrics.dot)
        } else if isJustPassed {
            Circle()
                .fill(Theme.Color.accent.opacity(Metrics.justPassedDotOpacity))
                .frame(width: Metrics.dot, height: Metrics.dot)
        } else if isPassed {
            Circle()
                .fill(Theme.Color.textTertiary)
                .frame(width: Metrics.dot, height: Metrics.dot)
        } else {
            Circle()
                .strokeBorder(Theme.Color.textTertiary, lineWidth: Metrics.hollowWidth)
                .frame(width: Metrics.dot, height: Metrics.dot)
        }
    }

    /// Тихая акцентная подложка: только у станции, где поезд сейчас.
    @ViewBuilder
    private var currentWash: some View {
        if isCurrent {
            RoundedRectangle(cornerRadius: Metrics.washRadius, style: .continuous)
                .fill(Theme.Color.wash)
        }
    }

    /// Полоса 2pt слева — тоже только у текущей станции.
    @ViewBuilder
    private var currentBar: some View {
        if isCurrent {
            RoundedRectangle(cornerRadius: Metrics.currentBarWidth / 2, style: .continuous)
                .fill(Theme.Color.accent)
                .frame(width: Metrics.currentBarWidth)
                .padding(.vertical, Metrics.currentBarInset)
        }
    }

    /// Едва заметный пульс кольца; при Reduce Motion не запускается вовсе.
    private func startPulse() {
        guard isCurrent, !reduceMotion else { return }
        withAnimation(
            .easeInOut(duration: Metrics.pulseDuration).repeatForever(autoreverses: true)
        ) {
            pulse = true
        }
    }

    // MARK: - Name

    private var nameColumn: some View {
        VStack(alignment: .leading, spacing: Metrics.nameSpacing) {
            HStack(spacing: Theme.Space.xs) {
                Text(station.station.name)
                    .font(nameFont)
                    .foregroundStyle(nameColor)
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
                        .accessibilityHidden(true)
                }
            }

            if let text = metaText {
                text
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .layoutPriority(1)
    }

    /// Полужирное начертание — только у текущей станции.
    private var nameFont: Font {
        isCurrent ? Theme.Typo.body.weight(.semibold) : Theme.Typo.body
    }

    private var nameColor: Color {
        if isCurrent { return Theme.Color.textPrimary }
        if isJustPassed { return Theme.Color.accentText }
        return isPassed ? Theme.Color.textTertiary : Theme.Color.textPrimary
    }

    private var hasNote: Bool {
        guard let note = station.station.note else { return false }
        return !note.isEmpty
    }

    /// «214 км · стоянка 4 мин · Левая» — только известные части.
    /// Само значение стоянки — акцентом и полужирным: это главная цифра строки.
    private var metaText: Text? {
        var pieces: [AttributedString] = []
        if let text = distanceText {
            pieces.append(AttributedString(text))
        }
        if let dwell = dwellMinutes {
            var piece = AttributedString("стоянка ")
            var value = AttributedString("\(dwell) мин")
            value.foregroundColor = Theme.Color.accent
            value.font = Theme.Typo.footnote.weight(.semibold)
            piece.append(value)
            pieces.append(piece)
        }
        if let text = platformText {
            pieces.append(AttributedString(text))
        }
        guard var result = pieces.first else { return nil }
        for piece in pieces.dropFirst() {
            result.append(AttributedString(Metrics.metaSeparator))
            result.append(piece)
        }
        return Text(result)
    }

    /// Минуты стоянки: 0 и отсутствие значения — не показываем вовсе.
    private var dwellMinutes: Int? {
        guard let dwell = station.station.dwellMinutes, dwell > 0 else { return nil }
        return dwell
    }

    private var distanceText: String? {
        guard let kilometres = distanceKilometres,
              kilometres.isFinite,
              kilometres >= Metrics.minimumShownKilometres else { return nil }
        return "\(Int(kilometres.rounded())) км"
    }

    private var platformText: String? {
        switch station.station.platform {
        case .left: return "Левая"
        case .right: return "Правая"
        case .unknown: return nil
        }
    }

    // MARK: - Time

    /// Прибытие и отправление в одной колонке 52pt, выровнены по правому краю.
    private var timeColumn: some View {
        VStack(alignment: .trailing, spacing: Metrics.timeSpacing) {
            if !mainTime.isEmpty {
                Text(mainTime)
                    .font(Theme.Typo.time)
                    .foregroundStyle(isPassed ? Theme.Color.textTertiary : Theme.Color.textPrimary)
            }

            if let text = secondaryTime {
                Text(text)
                    .font(Theme.Typo.footnote.monospacedDigit())
                    .foregroundStyle(Theme.Color.textTertiary)
            }
        }
        .lineLimit(1)
    }

    private var mainTime: String {
        guard let date = station.arrival ?? station.departure else { return "" }
        return TimeDisplay.clock(date, at: station.station.timeZone)
    }

    private var secondaryTime: String? {
        guard station.arrival != nil, let departure = station.departure else { return nil }
        return TimeDisplay.clock(departure, at: station.station.timeZone)
    }

    // MARK: - State

    private var isPassed: Bool { station.status == .passed && !isCurrent }
}

// MARK: - Metrics

extension RouteRow {
    /// Колонка времени 52pt, рельс 16pt, строка не ниже 52pt.
    enum Metrics {
        static let rowHeight: CGFloat = 52
        static let columnSpacing: CGFloat = 12
        static let verticalPadding: CGFloat = 6
        static let timeWidth: CGFloat = 52
        static let timeSpacing: CGFloat = 2

        static let railColumnWidth: CGFloat = 16
        static let railLineWidth: CGFloat = 1
        /// Штрих 4pt, просвет 3pt.
        static let railDash: [CGFloat] = [4, 3]
        static let approachOpacity: Double = 0.5
        static let nodeArea: CGFloat = 16
        static let dot: CGFloat = 8
        /// У только что пройденной станции узел залит акцентом на 45%.
        static let justPassedDotOpacity: Double = 0.45
        static let hollowWidth: CGFloat = 1.5
        static let ring: CGFloat = 14
        static let ringWidth: CGFloat = 1.5
        static let ringOpacity: Double = 0.35

        static let pulseScale: CGFloat = 1.08
        static let pulseOpacity: Double = 0.55
        static let pulseDuration: Double = 1.4

        static let washRadius: CGFloat = 8
        static let currentBarWidth: CGFloat = 2
        static let currentBarInset: CGFloat = 10

        static let nameSpacing: CGFloat = 3
        static let noteDot: CGFloat = 4
        static let metaSeparator = " · "
        static let separatorOpacity: Double = 0.4
        static let minimumShownKilometres: Double = 0.5
    }
}
