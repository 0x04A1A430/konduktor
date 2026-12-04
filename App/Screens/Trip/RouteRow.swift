import SwiftUI
import Core

/// Строка таймлайна: тонкий рельс, узел станции, название и времена справа.
/// Рельс тянется от центра узла к соседям и рвётся на первой/последней строке.
/// Пунктиром — только пролёт «откуда уехали → куда едем» и только в пути.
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
    /// Стиль пролёта над узлом — к предыдущей видимой станции.
    let railAbove: RailStyle
    /// Стиль пролёта под узлом — к следующей видимой станции.
    let railBelow: RailStyle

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
        showsSeparator: Bool = true,
        railAbove: RailStyle = .hidden,
        railBelow: RailStyle = .hidden
    ) {
        self.station = station
        self.isCurrent = isCurrent
        self.isNext = isNext
        self.isJustPassed = isJustPassed
        self.isFirst = isFirst
        self.isLast = isLast
        self.distanceKilometres = distanceKilometres
        self.showsSeparator = showsSeparator
        self.railAbove = railAbove
        self.railBelow = railBelow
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

    /// Рельс: два отрезка на строку — от узла вверх и вниз.
    /// Пролёт между двумя узлами рисуют обе строки: нижняя половина верхней
    /// и верхняя половина нижней, поэтому стиль пролёта им передаётся одинаковый.
    /// Пунктир — только у пролёта «откуда уехали → куда едем» и только в пути.
    private var railBackground: some View {
        GeometryReader { geo in
            let x = Metrics.railColumnWidth / 2
            let center = geo.size.height / 2
            ZStack(alignment: .topLeading) {
                if !isFirst, railAbove != .hidden {
                    railSegment(
                        from: CGPoint(x: x, y: 0),
                        to: CGPoint(x: x, y: center),
                        style: railAbove
                    )
                }
                if !isLast, railBelow != .hidden {
                    railSegment(
                        from: CGPoint(x: x, y: center),
                        to: CGPoint(x: x, y: geo.size.height),
                        style: railBelow
                    )
                }
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func railSegment(from: CGPoint, to: CGPoint, style: RailStyle) -> some View {
        let line = Path { path in
            path.move(to: from)
            path.addLine(to: to)
        }

        // Пунктир живёт только в пути, и только он дышит временем.
        if style.flows {
            FlowingDash(path: line, style: style, paused: reduceMotion)
        } else {
            line.stroke(
                style.color,
                style: StrokeStyle(
                    lineWidth: Metrics.railLineWidth,
                    lineCap: .round,
                    dash: style.dash
                )
            )
        }
    }

    /// Пунктирный пролёт «откуда уехали → куда едем»: штрихи ползут вниз, к следующей станции.
    /// Фаза считается от абсолютного времени, а не от появления строки, поэтому половины
    /// пролёта в двух соседних строках идут синхронно и после переиспользования ячейки.
    private struct FlowingDash: View {
        let path: Path
        let style: RailStyle
        let paused: Bool

        var body: some View {
            TimelineView(.animation(minimumInterval: Metrics.dashFrameInterval, paused: paused)) { context in
                path.stroke(
                    style.color,
                    style: StrokeStyle(
                        lineWidth: Metrics.railLineWidth,
                        lineCap: .round,
                        dash: style.dash,
                        dashPhase: phase(at: context.date)
                    )
                )
            }
        }

        /// Отрицательная фаза тянет рисунок штрихов вперёд по линии, то есть вниз — к следующей
        /// станции. Положительная дала бы движение вверх, к уже пройденной.
        private func phase(at date: Date) -> CGFloat {
            guard !paused else { return 0 }
            let travelled = date.timeIntervalSinceReferenceDate * Metrics.dashSpeed
            return -CGFloat(travelled.truncatingRemainder(dividingBy: Double(Metrics.dashCycle)))
        }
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

// MARK: - Rail style

extension RouteRow {
    /// Стиль одного пролёта рельса между двумя узлами.
    /// Пролёт рисуют две строки — нижняя половина верхней и верхняя половина нижней,
    /// поэтому обе получают один и тот же стиль и стык остаётся бесшовным.
    enum RailStyle: Hashable {
        /// Строка на краю карточки: рисовать нечего.
        case hidden
        /// Поезд уже прошёл: сплошной, тихий третичный.
        case travelled
        /// Впереди: сплошной, едва различимый.
        case future
        /// Единственный пролёт «откуда уехали → куда едем», только в пути: пунктир акцентом.
        case currentLeg

        var color: Color {
            switch self {
            case .hidden: return .clear
            case .travelled: return Theme.Color.textTertiary.opacity(RouteRow.Metrics.travelledOpacity)
            case .future: return Theme.Color.borderSubtle
            case .currentLeg: return Theme.Color.accent.opacity(RouteRow.Metrics.legOpacity)
            }
        }

        var dash: [CGFloat] {
            switch self {
            case .currentLeg: return RouteRow.Metrics.railDash
            default: return []
            }
        }

        /// Единственный пролёт, который живёт во времени: в пути штрихи ползут к следующей станции.
        var flows: Bool {
            self == .currentLeg
        }
    }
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
        /// Штрих 4pt, просвет 3pt — только у пролёта в пути.
        static let railDash: [CGFloat] = [4, 3]
        /// Длина полного цикла пунктира: 4 + 3 = 7pt.
        static var dashCycle: CGFloat { railDash.reduce(0, +) }
        /// Скорость штрихов у пролёта в пути: 14 pt/s — один цикл за полсекунды.
        static let dashSpeed: Double = 14
        /// 30 кадров в секунду хватает ползущим штрихам и не жжёт батарею.
        static let dashFrameInterval: Double = 1.0 / 30
        /// Пройденный пролёт: сплошной, третичный, наполовину прозрачный.
        static let travelledOpacity: Double = 0.5
        /// Пролёт «откуда уехали → куда едем»: акцент на 55%.
        static let legOpacity: Double = 0.55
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

        static let nameSpacing: CGFloat = 3
        static let noteDot: CGFloat = 4
        static let metaSeparator = " · "
        static let separatorOpacity: Double = 0.4
        static let minimumShownKilometres: Double = 0.5
    }
}
