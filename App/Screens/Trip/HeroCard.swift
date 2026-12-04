import SwiftUI
import UIKit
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

/// Герой: одна тихая карточка. Сверху — поезд и статус, затем следующая
/// станция, крупный таймер, прибытие, линия прогресса и микро-данные.
struct HeroCard: View {
    let runtime: TripRuntime
    let showSeconds: Bool
    /// Тап по статусу открывает шторку задержки (обработчик снаружи).
    let onStatusTap: (() -> Void)?
    /// Долгое нажатие на статус — быстрая прибавка задержки без шторки.
    let onQuickDelay: (() -> Void)?

    @State private var displayedTime: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(StorageKey.reduceAnimations) private var reduceAnimations = false

    /// Крупный или компактный таймер — настройка «Большой таймер» (по умолчанию компактный).
    @AppStorage(StorageKey.bigTimer) private var bigTimer = false

    init(
        runtime: TripRuntime,
        showSeconds: Bool = true,
        onStatusTap: (() -> Void)? = nil,
        onQuickDelay: (() -> Void)? = nil
    ) {
        self.runtime = runtime
        self.showSeconds = showSeconds
        self.onStatusTap = onStatusTap
        self.onQuickDelay = onQuickDelay
        _displayedTime = State(
            initialValue: CountdownText.make(runtime.countdown, showSeconds: showSeconds)
        )
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.hero, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            topRow

            Text(LocalizedStringKey(caption))
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(1)
                .padding(.top, Metrics.captionTop)

            Text(stationName)
                .font(Theme.Typo.largeTitle)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(Metrics.stationLines)
                .minimumScaleFactor(Metrics.stationScale)
                .truncationMode(.tail)
                .padding(.top, Metrics.stationTop)

            Text(displayedTime)
                .font(timerFont)
                .foregroundStyle(timerColor)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(Metrics.timerScale)
                .modifier(CountdownTransition())
                .frame(width: timerWidth, alignment: .leading)
                .frame(height: Metrics.timerHeight, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, Metrics.timerTop)

            arrivalLine

            progressBar
                .padding(.top, Metrics.progressTop)

            microRow
                .padding(.top, Metrics.microTop)
        }
        .padding(Theme.Space.card)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(shape.fill(Theme.Color.surface))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Color.line, lineWidth: 1))
        .onChangeCompat(of: timerValue) { newValue in
            withAnimation(reduceMotion || reduceAnimations ? nil : .easeInOut(duration: Metrics.timerAnimation)) {
                displayedTime = newValue
            }
        }
    }

    // MARK: - Top row

    private var topRow: some View {
        HStack(alignment: .center, spacing: Theme.Space.s) {
            Text("Поезд \(runtime.trip.trainNumber)")
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(Metrics.stationScale)

            Spacer(minLength: Theme.Space.s)

            StatusChip(delayMinutes: runtime.delay?.minutes ?? 0, onTap: onStatusTap)
                .contentShape(Rectangle())
                .accessibilityHint("Долгое нажатие: +5 минут")
                .onLongPressGesture(minimumDuration: Metrics.longPress) {
                    onQuickDelay?()
                }
        }
    }

    // MARK: - Arrival

    /// «прибытие 14:32 · сегодня» — тихая строка под таймером.
    private var arrivalLine: some View {
        HStack(spacing: Theme.Space.xs) {
            Text("прибытие")
            Text(arrivalText)
                .monospacedDigit()
        }
        .font(Theme.Typo.subhead)
        .foregroundStyle(Theme.Color.textSecondary)
        .lineLimit(1)
        .padding(.top, Metrics.arrivalTop)
    }

    /// Время и, если день известен, подпись дня в одну строку: «14:32 · завтра».
    private var arrivalText: String {
        guard let moment = arrivalMoment else { return "—" }
        let clock = TimeDisplay.clock(moment.date, at: moment.timeZone)
        let day = DayBoundaries.relativeLabel(
            for: moment.date,
            in: TimeDisplay.zone(for: moment.timeZone),
            now: runtime.now
        )
        // «МСК» — только в режиме «По Москве»: время местное понятно и так.
        if TimeDisplay.mode == .moscow, let note = TimeDisplay.zoneNote(at: moment.timeZone) {
            return "\(clock) \(note) · \(day)"
        }
        return "\(clock) · \(day)"
    }

    /// Что показываем как «прибытие»: до отправления — время отправления.
    private var arrivalMoment: (date: Date, timeZone: TimeZone)? {
        guard let station = stationRuntime else { return nil }
        let zone = station.station.timeZone
        if case .beforeDeparture = runtime.phase {
            guard let departure = station.departure else { return nil }
            return (departure, zone)
        }
        if let arrival = station.arrival { return (arrival, zone) }
        if let departure = station.departure { return (departure, zone) }
        return nil
    }

    // MARK: - Micro row

    /// «Стоянка 4 мин · Платформа Левая · Осталось 5 станций» в одну строку.
    private var microRow: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            DataPair(label: "Стоянка", value: dwellValue)
            DataPair(label: "Платформа", value: platformTitle)
            DataPair(label: "Осталось", value: stopsValue)
        }
    }

    private var dwellValue: String {
        guard let dwell = stationRuntime?.station.dwellMinutes, dwell > 0 else { return "—" }
        return "\(dwell) мин"
    }

    private var platformTitle: String {
        switch stationRuntime?.station.platform ?? .unknown {
        case .left: return "Левая"
        case .right: return "Правая"
        case .unknown: return "—"
        }
    }

    private var stopsValue: String {
        let left = stopsLeft
        return "\(left) \(Metrics.stationWord(left))"
    }

    // MARK: - Progress

    private var progressBar: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let fraction = TripProgress.barValue(runtime)
            let fillWidth = width * CGFloat(fraction)
            let dotX = min(max(fillWidth - Metrics.dot / 2, 0), max(width - Metrics.dot, 0))
            let barColor = TripProgress.isPaused(runtime) ? Theme.Color.textTertiary : Theme.Color.accent

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.Color.line)
                    .frame(width: width, height: Metrics.barHeight)
                Capsule()
                    .fill(barColor)
                    .frame(width: fillWidth, height: Metrics.barHeight)
                Circle()
                    .fill(barColor)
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
    /// Размер зашит здесь: герой крупнее общего токена `Theme.Typo.hero`.
    private var timerFont: Font {
        .system(size: timerPointSize, weight: .semibold).monospacedDigit()
    }

    private var timerPointSize: CGFloat {
        bigTimer ? Metrics.timerLargeSize : Metrics.timerCompactSize
    }

    /// Фиксированная ширина под самую длинную строку: цифры не дёргают вёрстку
    /// при переходе «59:59 → 1:00:00».
    private var timerWidth: CGFloat {
        bigTimer ? Metrics.timerWidthLarge : Metrics.timerWidthCompact
    }

    private var timerValue: String {
        CountdownText.make(runtime.countdown, showSeconds: showSeconds)
    }

    /// Крупный таймер — всегда акцент выбранной палитры; на завершённом
    /// рейсе цифры становятся тихими (вторичный текст).
    private var timerColor: Color {
        if case .finished = runtime.phase { return Theme.Color.textSecondary }
        return Theme.Color.accent
    }

    private var caption: String {
        switch runtime.phase {
        case .beforeDeparture: return "Отправление"
        case .inTransit(_): return "Следующая станция"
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

    private func station(at index: Int?) -> StationRuntime? {
        guard let index = index, runtime.stations.indices.contains(index) else { return nil }
        return runtime.stations[index]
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
    static let stationLines: Int = 2
    static let stationScale: CGFloat = 0.8
    static let stationTop: CGFloat = 2
    static let captionTop: CGFloat = 8

    static let timerHeight: CGFloat = 86
    static let timerScale: CGFloat = 0.5
    static let timerTop: CGFloat = 4
    static let timerAnimation: Double = 0.25

    /// Кегль таймера и ширина его колонки.
    static let timerLargeSize: CGFloat = 74
    static let timerCompactSize: CGFloat = 46
    /// Самая длинная строка формата `TripFormat.countdown`: «1:12:40».
    static let timerSample = "88:88:88"

    static let timerWidthLarge: CGFloat = timerWidth(size: timerLargeSize)
    static let timerWidthCompact: CGFloat = timerWidth(size: timerCompactSize)

    /// Ширина образца моноширинными цифрами — считается один раз на кегль.
    static func timerWidth(size: CGFloat) -> CGFloat {
        let font = UIFont.monospacedDigitSystemFont(ofSize: size, weight: .semibold)
        let width = (timerSample as NSString).size(withAttributes: [.font: font]).width
        return ceil(width)
    }

    static let arrivalTop: CGFloat = 2
    static let progressTop: CGFloat = 14
    static let microTop: CGFloat = 16

    /// Порог долгого нажатия на статус (быстрая задержка +5 мин).
    static let longPress: Double = 0.5

    static let barHeight: CGFloat = 3
    static let dot: CGFloat = 6
    static let barAnimation: Double = 0.3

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
