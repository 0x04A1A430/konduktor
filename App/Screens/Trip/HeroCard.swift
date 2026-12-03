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

/// Герой-карточка: до прибытия / стоянка / рейс завершён, таймер, прогресс, соседние станции.
struct HeroCard: View {
    let runtime: TripRuntime
    let showSeconds: Bool

    @State private var displayedTime: String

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
                .tracking(Metrics.tracking)
                .textCase(.uppercase)
                .foregroundStyle(Theme.Color.accent)

            Text(stationName)
                .font(Metrics.stationFont)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .padding(.top, Theme.Space.s)

            Text(subline)
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(1)
                .padding(.top, Theme.Space.xs)

            Text(displayedTime)
                .font(Theme.Typo.hero)
                .foregroundStyle(timerColor)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .modifier(CountdownTransition())
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, Theme.Space.m)

            progressBar
                .padding(.top, Theme.Space.m)

            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                Text(previousText)
                    .lineLimit(1)
                Spacer(minLength: Theme.Space.s)
                Text(nextText)
                    .lineLimit(1)
            }
            .font(Theme.Typo.footnote)
            .foregroundStyle(Theme.Color.textTertiary)
            .padding(.top, Theme.Space.s)
        }
        .padding(Theme.Space.xl)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(heroBackground)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Color.stroke, lineWidth: Metrics.border))
        .shadow(color: .black.opacity(Metrics.shadowOpacity), radius: Metrics.shadowRadius, x: 0, y: Metrics.shadowY)
        .onChangeCompat(of: timerValue) { newValue in
            withAnimation(.easeInOut(duration: Metrics.timerAnimation)) {
                displayedTime = newValue
            }
        }
    }

    // MARK: - Layout pieces

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.hero, style: .continuous)
    }

    private var heroBackground: some View {
        ZStack {
            shape.fill(
                LinearGradient(
                    colors: [Theme.Color.surface, Theme.Color.surface2],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            shape.fill(
                RadialGradient(
                    colors: [
                        Theme.Color.accent.opacity(Metrics.glowOpacity),
                        Theme.Color.accent.opacity(0),
                    ],
                    center: .topTrailing,
                    startRadius: 0,
                    endRadius: Metrics.glowRadius
                )
            )
        }
    }

    private var progressBar: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let fraction = min(max(runtime.progress, 0), 1)
            let fillWidth = max(Metrics.barHeight, width * CGFloat(fraction))

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.Color.stroke)
                    .frame(width: width, height: Metrics.barHeight)
                Capsule()
                    .fill(Theme.Color.accent)
                    .frame(width: fillWidth, height: Metrics.barHeight)
                Circle()
                    .fill(Theme.Color.accent)
                    .frame(width: Metrics.dot, height: Metrics.dot)
                    .shadow(
                        color: Theme.Color.accent.opacity(Metrics.dotGlowOpacity),
                        radius: Metrics.dotGlowRadius
                    )
                    .offset(x: fillWidth - Metrics.dot / 2)
            }
            .frame(width: width, height: Metrics.dot, alignment: .leading)
            .animation(.easeInOut(duration: Metrics.barAnimation), value: fraction)
        }
        .frame(height: Metrics.dot)
        .allowsHitTesting(false)
    }

    // MARK: - Texts

    private var timerValue: String {
        CountdownText.make(runtime.countdown, showSeconds: showSeconds)
    }

    private var timerColor: Color {
        guard let countdown = runtime.countdown else { return Theme.Color.textPrimary }
        if countdown <= Metrics.lateThreshold { return Theme.Color.late }
        if case .dwelling(_) = runtime.phase { return Theme.Color.ok }
        if countdown <= Metrics.accentThreshold { return Theme.Color.accent }
        return Theme.Color.textPrimary
    }

    private var caption: String {
        switch runtime.phase {
        case .beforeDeparture: return "До отправления"
        case .inTransit(_): return "До прибытия"
        case .dwelling(_): return "Стоянка · до отправления"
        case .finished: return "Рейс завершён"
        }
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

    private var subline: String {
        guard let stationRuntime = stationRuntime else { return "" }
        var parts: [String] = []

        let isDwelling: Bool
        if case .dwelling(_) = runtime.phase { isDwelling = true } else { isDwelling = false }

        if isDwelling, let departure = stationRuntime.departure {
            parts.append("отправление " + clock(departure, in: stationRuntime.station.timeZone))
        } else if let arrival = stationRuntime.arrival {
            parts.append("прибытие " + clock(arrival, in: stationRuntime.station.timeZone))
        } else if let departure = stationRuntime.departure {
            parts.append("отправление " + clock(departure, in: stationRuntime.station.timeZone))
        }

        if let dwell = stationRuntime.station.dwellMinutes, dwell > 0 {
            parts.append("стоянка \(dwell) мин")
        }

        return parts.joined(separator: " · ")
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
    static let tracking: CGFloat = 0.8
    static let stationFont = Font.system(size: 28, weight: .semibold)
    static let border: CGFloat = 1
    static let shadowOpacity: Double = 0.35
    static let shadowRadius: CGFloat = 24
    static let shadowY: CGFloat = 10
    static let glowOpacity: Double = 0.10
    static let glowRadius: CGFloat = 240

    static let barHeight: CGFloat = 6
    static let dot: CGFloat = 14
    static let dotGlowOpacity: Double = 0.4
    static let dotGlowRadius: CGFloat = 8
    static let barAnimation: Double = 0.3

    static let timerAnimation: Double = 0.25
    static let lateThreshold: TimeInterval = 60
    static let accentThreshold: TimeInterval = 600
}
