import SwiftUI
import WidgetKit
import Core

// MARK: - Background

extension View {
    /// iOS 17+ — containerBackground, ниже — обычный фон. Внутри только градиент.
    @ViewBuilder
    func widgetBackground() -> some View {
        let background = LinearGradient(
            colors: [Theme.Color.bgTop, Theme.Color.bgBottom],
            startPoint: .top,
            endPoint: .bottom
        )
        if #available(iOS 17.0, *) {
            containerBackground(for: .widget) { background }
        } else {
            self.background(background)
        }
    }
}

// MARK: - Time formatting

enum WidgetTime {
    /// "14:32" в часовом поясе станции.
    static func clock(_ date: Date, in timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

// MARK: - Root (small + medium)

struct KonduktorWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: KonduktorEntry

    var body: some View {
        Group {
            if family == .systemMedium {
                MediumWidgetView(snapshot: entry.snapshot, runtime: entry.runtime)
            } else {
                SmallWidgetView(runtime: entry.runtime)
            }
        }
        .widgetBackground()
    }
}

// MARK: - Small

struct SmallWidgetView: View {
    let runtime: TripRuntime?

    var body: some View {
        if let runtime {
            SmallTripColumn(runtime: runtime)
        } else {
            EmptyTripWidgetView()
        }
    }
}

struct SmallTripColumn: View {
    let runtime: TripRuntime

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("ДО ПРИБЫТИЯ")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(Theme.Color.accent)
                .widgetAccentable()

            Text(stationName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .padding(.top, 2)

            Spacer(minLength: 4)

            timerText

            if let planned {
                Text(WidgetTime.clock(planned, in: stationTimeZone))
                    .font(.system(size: 11, weight: .regular).monospacedDigit())
                    .foregroundStyle(Theme.Color.textTertiary)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
    }

    // MARK: Content

    private var nextEvent: UpcomingEvent? { runtime.nextEvent }

    private var station: Station? {
        if let next = runtime.nextStation { return next }
        if let index = nextEvent?.stationIndex, runtime.trip.stations.indices.contains(index) {
            return runtime.trip.stations[index]
        }
        return nil
    }

    private var stationName: String {
        station?.name ?? runtime.trip.routeTitle
    }

    private var stationTimeZone: TimeZone {
        station?.timeZone ?? TimeZone.current
    }

    /// Плановое (без отставания) время ближайшего события.
    private var planned: Date? {
        guard let event = nextEvent,
              runtime.trip.stations.indices.contains(event.stationIndex) else {
            return runtime.trip.lastArrival
        }
        let station = runtime.trip.stations[event.stationIndex]
        switch event.kind {
        case .arrival: return station.arrival ?? station.departure
        case .departure: return station.departure ?? station.arrival
        }
    }

    @ViewBuilder
    private var timerText: some View {
        if let date = nextEvent?.date {
            Text(date, style: .timer)
                .font(.system(size: 34, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(timerColor)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text("—")
                .font(.system(size: 34, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.Color.textTertiary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// >10 мин — primary, ≤10 мин — accent, стоянка — ok, ≤1 мин до отправления — late.
    private var timerColor: Color {
        guard let event = nextEvent else { return Theme.Color.textTertiary }
        let remaining = event.date.timeIntervalSince(runtime.now)

        if case .dwelling = runtime.phase {
            return remaining <= 60 ? Theme.Color.late : Theme.Color.ok
        }
        if remaining <= 10 * 60 { return Theme.Color.accent }
        return Theme.Color.textPrimary
    }
}

struct EmptyTripWidgetView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Spacer(minLength: 0)
            Image(systemName: "tram.fill")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(Theme.Color.accent)
            Text("Нет рейса")
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textTertiary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(14)
    }
}

// MARK: - Medium

struct MediumWidgetView: View {
    let snapshot: WidgetSnapshot
    let runtime: TripRuntime?

    var body: some View {
        if let runtime {
            GeometryReader { proxy in
                HStack(spacing: 0) {
                    SmallTripColumn(runtime: runtime)
                        .frame(width: proxy.size.width * 0.45)

                    Rectangle()
                        .fill(Theme.Color.separator)
                        .frame(width: 1)
                        .padding(.vertical, 14)

                    MediumRightColumn(runtime: runtime)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            EmptyTripWidgetView()
        }
    }
}

struct MediumRightColumn: View {
    let runtime: TripRuntime

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            WidgetChip(title: statusTitle, tone: statusTone)

            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    WidgetStationRowView(row: row, highlighted: index == 0)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .padding(.vertical, 14)
    }

    // MARK: Status

    private var statusTitle: String {
        if let delay = runtime.delay, delay.minutes != 0 {
            return delay.minutes > 0 ? "+\(delay.minutes) мин" : "−\(abs(delay.minutes)) мин"
        }
        switch runtime.phase {
        case .beforeDeparture: return "До отправления"
        case .inTransit: return "В пути"
        case .dwelling: return "Стоянка"
        case .finished: return "Завершён"
        }
    }

    private var statusTone: WidgetChip.Tone {
        if let delay = runtime.delay, delay.minutes != 0 {
            return delay.minutes > 0 ? .late : .ok
        }
        switch runtime.phase {
        case .beforeDeparture: return .neutral
        case .inTransit: return .accent
        case .dwelling: return .ok
        case .finished: return .neutral
        }
    }

    // MARK: Next stations

    private var rows: [WidgetStationRow] {
        let stations = runtime.trip.stations
        let start = (runtime.nextIndex ?? runtime.currentIndex ?? 0) + 1
        guard start < stations.count else { return [] }

        return stations[start...]
            .filter { !$0.isTechnical }
            .prefix(3)
            .compactMap { station in
                guard let date = station.arrival ?? station.departure else { return nil }
                return WidgetStationRow(
                    id: station.id,
                    time: WidgetTime.clock(date, in: station.timeZone),
                    name: station.name
                )
            }
    }
}

struct WidgetStationRow: Identifiable {
    let id: UUID
    let time: String
    let name: String
}

struct WidgetStationRowView: View {
    let row: WidgetStationRow
    let highlighted: Bool

    var body: some View {
        HStack(spacing: 6) {
            Capsule()
                .fill(highlighted ? Theme.Color.accent : Theme.Color.separator)
                .frame(width: 2)
                .frame(maxHeight: .infinity)

            Text(row.time)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(Theme.Color.textPrimary)

            Text(row.name)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(height: 18)
    }
}

// MARK: - Chip

struct WidgetChip: View {
    enum Tone: Equatable {
        case neutral
        case accent
        case ok
        case late
    }

    let title: String
    var tone: Tone = .neutral

    private var foreground: Color {
        switch tone {
        case .neutral: return Theme.Color.textSecondary
        case .accent: return Theme.Color.accent
        case .ok: return Theme.Color.ok
        case .late: return Theme.Color.late
        }
    }

    private var background: Color {
        switch tone {
        case .neutral: return Theme.Color.surface2
        case .accent: return Theme.Color.accentSoft
        case .ok: return Theme.Color.okSoft
        case .late: return Theme.Color.lateSoft
        }
    }

    var body: some View {
        if tone == .accent {
            chip.widgetAccentable()
        } else {
            chip
        }
    }

    private var chip: some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(background))
    }
}

// MARK: - Lock screen

struct KonduktorLockWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: KonduktorEntry

    var body: some View {
        switch family {
        case .accessoryCircular:
            LockCircularView(runtime: entry.runtime)
        case .accessoryInline:
            LockInlineView(runtime: entry.runtime)
        default:
            LockRectangularView(runtime: entry.runtime)
        }
    }
}

struct LockTimerText: View {
    @Environment(\.widgetRenderingMode) private var renderingMode
    let date: Date?
    var size: CGFloat = 22

    var body: some View {
        if let date {
            Text(date, style: .timer)
                .font(.system(size: size, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(renderingMode == .fullColor ? Theme.Color.accent : Color.primary)
                .widgetAccentable()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        } else {
            Text("—")
                .font(.system(size: size, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

struct LockRectangularView: View {
    let runtime: TripRuntime?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(stationName)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(.secondary)
                .lineLimit(1)

            LockTimerText(date: runtime?.nextEvent?.date, size: 22)

            ProgressView(value: progress)
                .progressViewStyle(.linear)
                .tint(Theme.Color.accent)
                .widgetAccentable()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var stationName: String {
        runtime?.nextStation?.name ?? runtime?.trip.routeTitle ?? "Нет рейса"
    }

    private var progress: Double {
        guard let runtime else { return 0 }
        return min(max(runtime.progress, 0), 1)
    }
}

struct LockCircularView: View {
    let runtime: TripRuntime?

    var body: some View {
        Gauge(value: minutesRemaining, in: 0...60) {
            Image(systemName: "tram.fill")
        } currentValueLabel: {
            LockTimerText(date: runtime?.nextEvent?.date, size: 15)
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(Theme.Color.accent)
    }

    private var minutesRemaining: Double {
        guard let seconds = runtime?.countdown else { return 0 }
        return min(max(seconds / 60, 0), 60)
    }
}

struct LockInlineView: View {
    let runtime: TripRuntime?

    var body: some View {
        Text(inlineText)
    }

    private var inlineText: String {
        guard let runtime else { return "Нет рейса" }
        let name = runtime.nextStation?.name ?? runtime.trip.routeTitle
        guard let seconds = runtime.countdown else { return name }
        let minutes = max(0, Int((seconds / 60).rounded(.up)))
        return "\(name) · \(minutes) мин"
    }
}
