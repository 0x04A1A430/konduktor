import SwiftUI
import Core

// MARK: - Countdown text

/// Общее форматирование обратного отсчёта для HeroCard и MiniTimerPill.
enum CountdownText {
    static func make(_ interval: TimeInterval?, showSeconds: Bool) -> String {
        guard let interval = interval else { return "—" }
        let clamped = max(0, interval)
        if showSeconds {
            return TripFormat.countdown(clamped)
        }
        let totalMinutes = Int((clamped / 60).rounded(.up))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        return String(format: "%d:%02d", hours, minutes)
    }
}

// MARK: - Hero

/// Герой v4: плоская панель на всю ширину, без скруглений, тени и свечения.
/// Слева — таймер display, справа — колонка данных; снизу — линия прогресса и соседние станции.
struct HeroCard: View {
    let runtime: TripRuntime
    let showSeconds: Bool

    @State private var displayedTime: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(StorageKey.reduceAnimations) private var reduceAnimations = false

    /// Крупный или компактный таймер — настройка «Большой таймер» (по умолчанию компактный).
    @AppStorage(StorageKey.bigTimer) private var bigTimer = false

    init(runtime: TripRuntime, showSeconds: Bool = true) {
        self.runtime = runtime
        self.showSeconds = showSeconds
        _displayedTime = State(
            initialValue: CountdownText.make(runtime.countdown, showSeconds: showSeconds)
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(caption)
                .font(Theme.Typo.caption)
                .tracking(Metrics.capsTracking)
                .foregroundStyle(captionColor)

            Text(stationName)
                .font(Theme.Typo.title1)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(Metrics.stationLines)
                .truncationMode(.tail)
                .padding(.top, Metrics.stationTop)

            HStack(alignment: .top, spacing: Metrics.columnsGap) {
                Text(displayedTime)
                    .font(timerFont)
                    .tracking(Metrics.timerTracking)
                    .foregroundStyle(timerColor)
                    .lineLimit(1)
                    .minimumScaleFactor(Metrics.timerScale)
                    .modifier(CountdownTransition())
                    .frame(width: Metrics.timerWidth, alignment: .leading)
                    .padding(.top, Metrics.timerTop)

                Spacer(minLength: 0)

                dataColumn
            }
            .padding(.top, Metrics.timerBlockTop)

            progressBar
                .padding(.top, Metrics.progressTop)

            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Text(previousText)
                    .lineLimit(1)
                Spacer(minLength: Theme.Space.s)
                Text(nextText)
                    .lineLimit(1)
            }
            .font(Theme.Typo.footnote)
            .foregroundStyle(Theme.Color.textTertiary)
            .padding(.top, Metrics.neighboursTop)

            Text(statsLine)
                .font(Theme.Typo.footnote.monospacedDigit())
                .foregroundStyle(Theme.Color.textTertiary)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.top, Metrics.statsTop)
        }
        .padding(.horizontal, Theme.Space.screen)
        .padding(.vertical, Theme.Space.screen)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Color.surface)
        .onChangeCompat(of: timerValue) { newValue in
            withAnimation(reduceMotion || reduceAnimations ? nil : .easeInOut(duration: Metrics.timerAnimation)) {
                displayedTime = newValue
            }
        }
    }

    // MARK: - Data column

    /// Крупный таймер слева, справа — прибытие, стоянка и платформа.
    private var dataColumn: some View {
        VStack(alignment: .trailing, spacing: Metrics.dataGap) {
            dataRow(label: arrivalLabel, value: arrivalText)
            if let dwell = dwellMinutes {
                dataRow(label: "СТОЯНКА", value: "\(dwell) мин")
            }
            dataRow(label: "ПЛАТФОРМА", value: platformTitle)
        }
        .frame(minWidth: Metrics.dataWidth, alignment: .trailing)
    }

    private func dataRow(label: String, value: String) -> some View {
        HStack(spacing: Metrics.dataLabelGap) {
            Text(label)
                .font(Metrics.dataLabelFont)
                .tracking(Metrics.dataLabelTracking)
                .foregroundStyle(Theme.Color.textTertiary)
            Text(value)
                .font(Theme.Typo.time)
                .foregroundStyle(Theme.Color.textPrimary)
        }
        .lineLimit(1)
        .minimumScaleFactor(Metrics.dataScale)
    }

    private var arrivalLabel: String {
        if case .beforeDeparture = runtime.phase { return "ОТПРАВЛЕНИЕ" }
        return "ПРИБЫТИЕ"
    }

    private var arrivalText: String {
        guard let station = stationRuntime else { return "—" }
        if case .beforeDeparture = runtime.phase {
            guard let departure = station.departure else { return "—" }
            return clock(departure, in: station.station.timeZone)
        }
        if let arrival = station.arrival {
            return clock(arrival, in: station.station.timeZone)
        }
        if let departure = station.departure {
            return clock(departure, in: station.station.timeZone)
        }
        return "—"
    }

    private var dwellMinutes: Int? {
        guard let dwell = stationRuntime?.station.dwellMinutes, dwell > 0 else { return nil }
        return dwell
    }

    private var platformTitle: String {
        switch stationRuntime?.station.platform ?? .unknown {
        case .left: return "Левая"
        case .right: return "Правая"
        case .unknown: return "—"
        }
    }

    // MARK: - Progress

    private var progressBar: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let fraction = min(max(runtime.progress, 0), 1)
            let fillWidth = width * CGFloat(fraction)
            let dotX = min(max(fillWidth - Metrics.dot / 2, 0), max(width - Metrics.dot, 0))

            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Theme.Color.surface3)
                    .frame(width: width, height: Metrics.barHeight)
                Rectangle()
                    .fill(Theme.Color.accent)
                    .frame(width: fillWidth, height: Metrics.barHeight)
                RoundedRectangle(cornerRadius: Metrics.dotRadius, style: .continuous)
                    .fill(Theme.Color.accent)
                    .frame(width: Metrics.dot, height: Metrics.dot)
                    .offset(x: dotX)
            }
            .frame(width: width, height: Metrics.dot, alignment: .leading)
            .animation(
                reduceMotion || reduceAnimations ? nil : .easeInOut(duration: Metrics.barAnimation),
                value: fraction
            )
        }
        .frame(height: Metrics.dot)
        .allowsHitTesting(false)
    }

    // MARK: - Texts

    /// Крупный или компактный таймер — настройка `display.bigTimer`.
    private var timerFont: Font {
        bigTimer ? Theme.Typo.hero : Theme.Typo.timerCompact
    }

    private var timerValue: String {
        CountdownText.make(runtime.countdown, showSeconds: showSeconds)
    }

    private var timerColor: Color {
        guard let countdown = runtime.countdown else { return Theme.Color.textPrimary }
        if countdown <= Metrics.lateThreshold { return Theme.Color.late }
        if case .dwelling(_) = runtime.phase { return Theme.Color.ok }
        return Theme.Color.textPrimary
    }

    private var caption: String {
        switch runtime.phase {
        case .beforeDeparture: return "ДО ОТПРАВЛЕНИЯ"
        case .inTransit(_): return "ДО ПРИБЫТИЯ"
        case .dwelling(_): return "СТОЯНКА · ДО ОТПРАВЛЕНИЯ"
        case .finished: return "РЕЙС ЗАВЕРШЁН"
        }
    }

    /// Акцент у активных состояний, третичный — у завершённого рейса.
    private var captionColor: Color {
        if case .finished = runtime.phase { return Theme.Color.textTertiary }
        return Theme.Color.accent
    }

    private var stationRuntime: StationRuntime? {
        switch runtime.phase {
        case .beforeDeparture:
            return runtime.stations.first
        case .inTransit(_):
            return station(at: runtime.nextIndex)
        case .dwelling(_):
            return station(at: runtime.currentIndex)
        case .finished:
            return runtime.stations.last
        }
    }

    private var stationName: String {
        stationRuntime?.station.name ?? runtime.trip.routeTitle
    }

    private var previousText: String {
        guard let previous = station(at: runtime.previousIndex) else { return "" }
        guard let date = previous.departure ?? previous.arrival else { return previous.station.name }
        return "\(previous.station.name) \(clock(date, in: previous.station.timeZone))"
    }

    private var nextText: String {
        guard let next = station(at: runtime.nextIndex) else { return "" }
        guard let date = next.arrival ?? next.departure else { return next.station.name }
        return "\(next.station.name) \(clock(date, in: next.station.timeZone))"
    }

    private func station(at index: Int?) -> StationRuntime? {
        guard let index = index, runtime.stations.indices.contains(index) else { return nil }
        return runtime.stations[index]
    }

    private func clock(_ date: Date, in timeZone: TimeZone) -> String {
        TripFormat.clock(date, in: timeZone)
    }

    // MARK: - Stats line

    /// «в пути 2 ч 12 мин · осталось 5 станций · 214 км» — одна строка под соседями.
    /// Сегменты без координат не показываются вовсе.
    private var statsLine: String {
        var parts: [String] = []
        if let elapsed = elapsedText {
            parts.append("в пути \(elapsed)")
        }
        let left = stopsLeft
        parts.append("осталось \(left) \(Metrics.stationWord(left))")
        if let kilometres = remainingKilometresText {
            parts.append(kilometres)
        }
        return parts.joined(separator: Metrics.statsSeparator)
    }

    private var remainingKilometresText: String? {
        guard let kilometres = remainingKilometres,
              kilometres.isFinite,
              kilometres >= Metrics.minimumShownKilometres else { return nil }
        return "\(Int(kilometres.rounded())) км"
    }

    /// Остаток пути по фактической геометрии: от позиции поезда до последней станции.
    /// `nil`, если хоть одна нужная станция без координат.
    private var remainingKilometres: Double? {
        let stations = runtime.trip.stations
        let points = stations.map { RouteGeometry.point(forStation: $0.name) }

        switch runtime.phase {
        case .finished:
            return nil

        case .beforeDeparture:
            guard points.count > 1 else { return nil }
            let resolved = points.compactMap { $0 }
            guard resolved.count == points.count else { return nil }
            return RouteGeometry.totalKilometres(resolved)

        case .inTransit, .dwelling:
            guard let start = runtime.currentIndex,
                  stations.indices.contains(start) else { return nil }

            var total = 0.0
            var hasSegment = false
            var cursor = start

            if case .inTransit = runtime.phase,
               let next = runtime.nextIndex,
               stations.indices.contains(next),
               let from = points[start],
               let to = points[next] {
                let position = RouteGeometry.interpolate(
                    from,
                    to,
                    fraction: min(max(runtime.progress, 0), 1)
                )
                total += RouteGeometry.distanceKilometres(position, to)
                cursor = next
                hasSegment = true
            }

            while cursor + 1 < stations.count {
                guard let from = points[cursor], let to = points[cursor + 1] else { return nil }
                total += RouteGeometry.distanceKilometres(from, to)
                hasSegment = true
                cursor += 1
            }

            return hasSegment ? total : nil
        }
    }

    /// Прошло с начала рейса от `runtime.now`; у завершённого — до последнего прибытия.
    private var elapsedText: String? {
        let start = runtime.trip.firstDeparture ?? runtime.trip.startDate
        let reference: Date
        if case .finished = runtime.phase {
            reference = runtime.trip.lastArrival ?? runtime.now
        } else {
            reference = runtime.now
        }
        let interval = reference.timeIntervalSince(start)
        guard interval > 0 else { return nil }
        return Metrics.shortSpan(minutes: Int(interval / 60))
    }

    /// Осталось станций — только по индексам runtime.
    private var stopsLeft: Int {
        let total = runtime.stations.count
        switch runtime.phase {
        case .beforeDeparture:
            return max(total - 1, 0)
        case .inTransit(_):
            guard let next = runtime.nextIndex else { return total }
            return max(total - next, 0)
        case .dwelling(_):
            guard let current = runtime.currentIndex else { return total }
            return max(total - current - 1, 0)
        case .finished:
            return 0
        }
    }
}

// MARK: - Numeric transition (iOS 17+ only)

private struct CountdownTransition: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.contentTransition(.numericText(countsDown: true))
        } else {
            content
        }
    }
}

// MARK: - Metrics

private enum Metrics {
    static let capsTracking: CGFloat = 1.2

    static let stationLines: Int = 2
    static let stationTop: CGFloat = 4

    static let timerTracking: CGFloat = -1
    static let timerWidth: CGFloat = 168
    static let timerScale: CGFloat = 0.55
    static let timerTop: CGFloat = 2
    static let timerBlockTop: CGFloat = 10

    static let columnsGap: CGFloat = 12
    static let dataGap: CGFloat = 5
    static let dataWidth: CGFloat = 120
    static let dataLabelGap: CGFloat = 6
    static let dataLabelTracking: CGFloat = 0.6
    static let dataLabelFont = Font.system(size: 11, weight: .semibold)
    static let dataScale: CGFloat = 0.8

    static let barHeight: CGFloat = 2
    static let dot: CGFloat = 8
    static let dotRadius: CGFloat = 2
    static let barAnimation: Double = 0.3
    static let timerAnimation: Double = 0.25
    static let lateThreshold: TimeInterval = 60

    static let progressTop: CGFloat = 14
    static let neighboursTop: CGFloat = 8
    static let statsTop: CGFloat = 4
    static let statsSeparator = " · "

    /// Ближе полкилометра остаток не показываем — «0 км» только шумит.
    static let minimumShownKilometres: Double = 0.5

    /// «41 мин» / «2 ч 12 мин».
    static func shortSpan(minutes: Int) -> String {
        let total = max(minutes, 0)
        guard total >= 60 else { return "\(total) мин" }
        let hours = total / 60
        let rest = total % 60
        return rest == 0 ? "\(hours) ч" : "\(hours) ч \(rest) мин"
    }

    /// Русское склонение слова «станция».
    static func stationWord(_ count: Int) -> String {
        let mod100 = count % 100
        let mod10 = count % 10
        if mod100 >= 11 && mod100 <= 14 { return "станций" }
        if mod10 == 1 { return "станция" }
        if mod10 >= 2 && mod10 <= 4 { return "станции" }
        return "станций"
    }
}
