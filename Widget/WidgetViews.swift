import Foundation
import SwiftUI
import WidgetKit
import Core

#if canImport(ActivityKit) && !os(watchOS)
import ActivityKit
#endif

// MARK: - Quiet Cards roles
//
// Роли карточек виджетов → токены темы: карточка, контур, дорожка полосы,
// акцент и статусы. Литералов цвета здесь нет — только имена из `Theme.Color`.
enum QuietCards {
    /// Подложка карточки — та же, что у карточек экрана рейса.
    static let elevated = Theme.Color.elevated
    /// Контур карточки, 1pt.
    static let border = Theme.Color.line
    /// Трек прогресса и разделители.
    static let borderSubtle = Theme.Color.separator
    /// Дорожка прогресса в Live Activity (спокойнее разделителя).
    static let track = Theme.Color.surfaceSubtle
    /// «Утопленная» плашка внутри карточки.
    static let inset = Theme.Color.surface3

    // Семейство акцента — `var`, а не `let`: значение читается из App Group в
    // момент рендера. `static let` вычислился бы один раз за жизнь процесса
    // расширения и после смены палитры в приложении остался бы старым цветом.
    static var accent: Color { Theme.Color.accent }
    static var accentText: Color { Theme.Color.accentText }
    static var onAccent: Color { Theme.Color.onAccent }
    static var accentSubtle: Color { Theme.Color.accentSoft }

    static let ok = Theme.Color.ok
    static let okSubtle = Theme.Color.okSoft
    static let error = Theme.Color.error
    static let errorSubtle = Theme.Color.errorSoft

    static let textPrimary = Theme.Color.textPrimary
    static let textSecondary = Theme.Color.textSecondary
    static let textTertiary = Theme.Color.textTertiary
}

// MARK: - Accent from content

/// Акцент Live Activity приезжает в `ContentState` строкой `#RRGGBB`, а не
/// читается из App Group: у переподписанной сборки entitlement группы нет, и
/// `Theme.Color.accent` в расширении молча откатывался к янтарю.
extension Color {
    /// `#RRGGBB` или `RRGGBB`. Невалидная строка — янтарь, чтобы баннер и
    /// остров не остались без акцента.
    init(hex hexString: String) {
        var value = hexString.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.hasPrefix("#") { value.removeFirst() }
        if value.count == 6, let rgb = UInt32(value, radix: 16) {
            self.init(hex: rgb)
        } else {
            self.init(hex: 0xE3B267)
        }
    }
}

// MARK: - Background

extension View {
    /// iOS 17+ — containerBackground, ниже — обычный фон. Плоский тон, без градиента.
    @ViewBuilder
    func widgetBackground() -> some View {
        let background = QuietCards.elevated
        if #available(iOS 17.0, *) {
            containerBackground(for: .widget) { background }
        } else {
            self.background(background)
        }
    }

    /// 1pt контур по фактической форме контейнера (совпадает с радиусом виджета).
    /// `.stroke` + `.padding(0.5)` вместо `strokeBorder`: линия ложится внутрь
    /// формы и не режется маской виджета.
    func widgetCardBorder() -> some View {
        overlay(
            ContainerRelativeShape()
                .stroke(QuietCards.border, lineWidth: 1)
                .padding(0.5)
        )
    }
}

// MARK: - Digits

/// Цифры аксессуаров экрана блокировки: таймер в фиксированном слоте.
///
/// Ширина зафиксирована под самую длинную строку таймера — «1:02:33»
/// (7 знаков), поэтому блок цифр не переезжает и не меняет кегль, когда
/// значение становится короче («9:59») или длиннее. Цифры табличные, строка
/// не переносится и не сжимается родителем (`.fixedSize`), а
/// `.minimumScaleFactor(0.8)` остаётся страховкой от обрезки в чужих раскладках.
struct DigitText: View {
    enum Slot {
        /// Аксессуар экрана блокировки (rectangular).
        case lockAccessory
        /// Круговой аксессуар: места мало, поэтому кегль ниже.
        case accessoryCircular

        /// Ширина под «1:02:33» при выбранном кегле (с запасом ≥3pt).
        /// 7 знаков = 4.2em (6 цифр по 0.6em + 2 двоеточия по 0.3em).
        var width: CGFloat {
            switch self {
            case .lockAccessory: return 96
            case .accessoryCircular: return 44
            }
        }

        /// Кегль проверен по «1:02:33»: 96/22, 44/10. На длинной строке ширина
        /// даёт лёгкое сжатие (≈0.88–0.95), поэтому `.minimumScaleFactor(0.8)`
        /// держит запас: строка не обрезается.
        var size: CGFloat {
            switch self {
            case .lockAccessory: return 22
            case .accessoryCircular: return 10
            }
        }

        var alignment: Alignment {
            switch self {
            case .lockAccessory: return .leading
            case .accessoryCircular: return .center
            }
        }

        /// Круговой аксессуар отдаём раскладке системы: там узко, и лучше
        /// пропорционально уменьшить кегль, чем зафиксировать блок.
        var isRigid: Bool {
            self != .accessoryCircular
        }
    }

    let date: Date?
    /// Момент отрисовки из таймлайна (`runtime.now`). `Date()` в UI запрещён,
    /// поэтому окно системного таймера начинается от снапшота, а не от «сейчас».
    let anchor: Date?
    let slot: Slot
    var color: Color = QuietCards.textPrimary

    var body: some View {
        Group {
            if let date, let anchor, date.timeIntervalSince(anchor) > 0.5 {
                Text(timerInterval: anchor...date, countsDown: true)
                    .foregroundColor(color)
            } else {
                Text("—")
                    .foregroundColor(QuietCards.textTertiary)
            }
        }
        .font(.system(size: slot.size, weight: .semibold).monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(width: slot.width, alignment: slot.alignment)
        .fixedSize(horizontal: slot.isRigid, vertical: false)
        .layoutPriority(1)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// Цифры аксессуаров экрана блокировки: в full color — акцент, иначе системный тон.
struct LockDigitText: View {
    @Environment(\.widgetRenderingMode) private var renderingMode

    let date: Date?
    let anchor: Date?
    let slot: DigitText.Slot

    var body: some View {
        DigitText(
            date: date,
            anchor: anchor,
            slot: slot,
            color: renderingMode == .fullColor ? QuietCards.accent : Color.primary
        )
        .widgetAccentable()
    }
}

// MARK: - Progress

/// Плоский трек виджета: `track` + accent-заливка — та же статическая ветка,
/// что у `ActivityProgressBar`. `ProgressView(value:)` вместо `GeometryReader`:
/// доля не требует второй геометрии, а `.tint` даёт тот же плоский вид.
struct WidgetProgressLine: View {
    let value: Double
    var height: CGFloat = 2
    var color: Color = QuietCards.accent

    var body: some View {
        ProgressView(value: min(max(value, 0), 1))
            .progressViewStyle(.linear)
            .tint(color)
            .frame(height: height)
            .background(Capsule().fill(QuietCards.track))
            .widgetAccentable()
            .accessibilityHidden(true)
    }
}

// MARK: - Root (small + medium)

/// Одна карточка на виджет: подложка `elevated`, контур 1 pt `borderSubtle`,
/// радиус формы контейнера. Без рейса карточки нет вовсе — только пустое
/// состояние, поэтому контур висит на содержимом, а не на корне.
struct KonduktorWidgetView: View {
    let entry: KonduktorEntry

    var body: some View {
        Group {
            if let runtime = entry.runtime {
                HomeTripCard(runtime: runtime)
                    .widgetCardBorder()
            } else {
                EmptyTripWidgetView()
            }
        }
        .widgetBackground()
    }
}

// MARK: - Home card

/// Раскладка домашнего виджета повторяет карточку Live Activity:
///  1. номер поезда + плашка статуса;
///  2. станция, под ней «прибытие 14:32 · стоянка 4 мин»;
///  3. таймер до ближайшего события;
///  4. полоса 2 pt.
///
/// small и medium — одна и та же карточка: medium шире, поэтому получает
/// полноценную строку со стоянкой и подпись фазы рядом с таймером.
struct HomeTripCard: View {
    @Environment(\.widgetFamily) private var family
    let runtime: TripRuntime

    private var isMedium: Bool { family == .systemMedium }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topRow

            Text(stationName)
                .font(Theme.Typo.headline)
                .foregroundColor(QuietCards.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)
                .minimumScaleFactor(Metrics.stationScale)
                .padding(.top, Theme.Space.xs)

            metaLine
                .padding(.top, Metrics.metaTop)

            Spacer(minLength: 0)

            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.inline) {
                WidgetCountdown(
                    date: runtime.nextEvent?.date,
                    anchor: runtime.now,
                    size: isMedium ? Metrics.timerMedium : Metrics.timerSmall,
                    color: timerColor
                )

                if isMedium {
                    Text(countdownKey)
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(Theme.Metric.captionTracking)
                        .foregroundColor(QuietCards.textTertiary)
                        .lineLimit(1)
                        .fixedSize()
                }

                Spacer(minLength: 0)
            }

            WidgetProgressLine(
                value: TripProgress.barValue(runtime),
                height: Metrics.barHeight,
                color: barColor
            )
            .padding(.top, Theme.Space.inline)
        }
        .padding(Theme.Space.card)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    // MARK: Rows

    /// Номер поезда и плашка статуса. `.fixedSize` нет ни у кого: в small
    /// строка шириной ~100 pt (после системных полей iOS 17), и жёсткая
    /// ширина выбивала плашку за край. Оба текста сжимаются масштабом, поэтому
    /// «По графику» остаётся собой, а не многоточием.
    private var topRow: some View {
        HStack(alignment: .center, spacing: Theme.Space.inline) {
            Text(runtime.trip.trainNumber)
                .font(Theme.Typo.data)
                .foregroundColor(QuietCards.accentText)
                .lineLimit(1)
                .minimumScaleFactor(Metrics.chipScale)
                .layoutPriority(1)

            Spacer(minLength: Theme.Space.xs)

            WidgetStatusChip(minutes: runtime.delay?.minutes ?? 0)
                .layoutPriority(2)
        }
    }

    /// «прибытие 14:32 · стоянка 4 мин». В small стоянка не влезает: строка
    /// обрывалась бы многоточием посреди слова, поэтому там только время.
    private var metaLine: some View {
        HStack(spacing: Theme.Space.xs) {
            Text(eventKey)

            Text(eventClock)
                .monospacedDigit()

            if isMedium, let dwell = dwellMinutes {
                Text("·")
                Text("стоянка \(dwell) мин")
            }

            Spacer(minLength: 0)
        }
        .font(Theme.Typo.footnote)
        .foregroundColor(QuietCards.textTertiary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    // MARK: Content

    /// До отправления и на стоянке ближайшее событие — отправление.
    private var eventKey: LocalizedStringKey {
        guard let event = runtime.nextEvent else { return "прибытие" }
        return event.kind == .departure ? "отправление" : "прибытие"
    }

    private var eventClock: String {
        guard let event = runtime.nextEvent else { return "—" }
        return TripFormat.clock(event.date, in: stationTimeZone)
    }

    /// Станция ближайшего события; на финише — последняя.
    private var station: Station? {
        let stations = runtime.trip.stations
        if let index = runtime.nextEvent?.stationIndex, stations.indices.contains(index) {
            return stations[index]
        }
        if let index = runtime.currentIndex, stations.indices.contains(index) {
            return stations[index]
        }
        return stations.last
    }

    private var stationName: String {
        station?.name ?? runtime.trip.routeTitle
    }

    private var stationTimeZone: TimeZone {
        station?.timeZone ?? TimeZone.current
    }

    private var dwellMinutes: Int? {
        guard let dwell = station?.dwellMinutes, dwell > 0 else { return nil }
        return dwell
    }

    /// Подпись таймера — как у карточки Live Activity.
    private var countdownKey: LocalizedStringKey {
        switch runtime.phase {
        case .beforeDeparture, .dwelling(at: _): return "ДО ОТПРАВЛЕНИЯ"
        case .finished: return "ДО КОНЦА РЕЙСА"
        default: return "ДО ПРИБЫТИЯ"
        }
    }

    /// Цифры в акценте, как у героя экрана рейса; завершённый рейс гаснет.
    private var timerColor: Color {
        if case .finished = runtime.phase { return QuietCards.textSecondary }
        return QuietCards.accent
    }

    /// Пока рейс на стоянке или закончен, полоса не заполняется вперёд.
    private var barColor: Color {
        TripProgress.isPaused(runtime) ? QuietCards.textTertiary : QuietCards.accent
    }
}

// MARK: - Countdown

/// Тикающий отсчёт домашнего виджета. Системный `Text(timerInterval:)` идёт
/// сам, без обновлений таймлайна; окно начинается от момента отрисовки из
/// снапшота (`runtime.now`) — `Date()` в UI запрещён.
struct WidgetCountdown: View {
    let date: Date?
    let anchor: Date
    let size: CGFloat
    var color: Color = QuietCards.accent

    var body: some View {
        Group {
            if let date, date.timeIntervalSince(anchor) > 0.5 {
                Text(timerInterval: anchor...date, countsDown: true)
                    .foregroundColor(color)
            } else {
                Text("—")
                    .foregroundColor(QuietCards.textTertiary)
            }
        }
        .font(.system(size: size, weight: .semibold).monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(Metrics.countdownScale)
        .widgetAccentable()
        .layoutPriority(1)
    }
}

// MARK: - Status chip

/// Плашка статуса: «По графику» / «+12 мин» / «−3 мин» на 12 % тона
/// ok/error/accent — те же пары токенов, что у `StatusChip` экрана рейса.
/// Текст короче экранного: место в строке держит номер поезда.
struct WidgetStatusChip: View {
    let minutes: Int

    var body: some View {
        Text(TripFormat.signedMinutes(minutes))
            .font(.system(size: Metrics.chipSize, weight: .semibold).monospacedDigit())
            .foregroundColor(tone)
            .lineLimit(1)
            .minimumScaleFactor(Metrics.chipScale)
            .padding(.horizontal, Metrics.chipInset)
            .padding(.vertical, Metrics.chipVertical)
            .background(Capsule().fill(fill))
    }

    private var tone: Color {
        if minutes > 0 { return QuietCards.error }
        if minutes < 0 { return QuietCards.accent }
        return QuietCards.ok
    }

    private var fill: Color {
        if minutes > 0 { return QuietCards.errorSubtle }
        if minutes < 0 { return QuietCards.accentSubtle }
        return QuietCards.okSubtle
    }
}

// MARK: - Empty

/// Без рейса карточки нет: знак, «Нет рейса» и «Откройте Journey.» по центру.
struct EmptyTripWidgetView: View {
    var body: some View {
        VStack(spacing: Theme.Space.xs) {
            Image(systemName: "tram.fill")
                .font(.system(size: Metrics.emptyGlyph, weight: .regular))
                .foregroundColor(QuietCards.accent)

            Text("Нет рейса")
                .font(Theme.Typo.headline)
                .foregroundColor(QuietCards.textPrimary)

            Text("Откройте Journey.")
                .font(Theme.Typo.footnote)
                .foregroundColor(QuietCards.textTertiary)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

// MARK: - Metrics

/// Только то, чего нет в токенах: кегли таймера, высота полосы, шкала
/// сжатия. Поля карточки и зазоры берутся из `Theme.Space` — как в герое
/// экрана рейса.
private enum Metrics {
    /// Зазор между станцией и строкой времени: волосяной, чтобы блок читался
    /// одним куском.
    static let metaTop: CGFloat = 1
    static let barHeight: CGFloat = 2

    static let timerSmall: CGFloat = 26
    static let timerMedium: CGFloat = 28
    static let countdownScale: CGFloat = 0.8
    static let stationScale: CGFloat = 0.85

    static let chipSize: CGFloat = 11
    static let chipInset: CGFloat = 7
    static let chipVertical: CGFloat = 2
    static let chipScale: CGFloat = 0.8

    static let emptyGlyph: CGFloat = 26
}

// MARK: - Lock screen widgets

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

struct LockRectangularView: View {
    let runtime: TripRuntime?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                Image(systemName: "tram.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(QuietCards.accent)
                    .widgetAccentable()

                Text(stationName)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(QuietCards.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }

            LockDigitText(
                date: runtime?.nextEvent?.date,
                anchor: runtime?.now,
                slot: .lockAccessory
            )

            WidgetProgressLine(value: progress, height: 3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var stationName: String {
        guard let runtime else { return "Нет рейса" }
        if let index = runtime.nextEvent?.stationIndex,
           runtime.trip.stations.indices.contains(index) {
            return runtime.trip.stations[index].name
        }
        return runtime.nextStation?.name ?? runtime.trip.routeTitle
    }

    private var progress: Double {
        guard let runtime else { return 0 }
        return TripProgress.barValue(runtime)
    }
}

struct LockCircularView: View {
    let runtime: TripRuntime?

    var body: some View {
        Gauge(value: minutesRemaining, in: 0...60) {
            Image(systemName: "tram.fill")
                .font(.system(size: 11, weight: .semibold))
        } currentValueLabel: {
            LockDigitText(
                date: runtime?.nextEvent?.date,
                anchor: runtime?.now,
                slot: .accessoryCircular
            )
        }
        .gaugeStyle(.accessoryCircularCapacity)
        .tint(QuietCards.accent)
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

// MARK: - Live Activity (iOS 16.2+)

#if canImport(ActivityKit) && !os(watchOS)

/// Плашка опоздания в первой строке баннера: «+12 мин» / «−3 мин»,
/// 12 % тона ok/error под текстом. Ноль минут — плашки нет вовсе.
@available(iOS 16.2, *)
struct DelayChip: View {
    let minutes: Int

    var body: some View {
        if minutes != 0 {
            Text(TripFormat.signedMinutes(minutes))
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(tone)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Capsule().fill(tone.opacity(0.12)))
        }
    }

    private var tone: Color { minutes > 0 ? QuietCards.error : QuietCards.ok }
}

// MARK: - Staleness

/// Данные активности могли устареть: телефон долго лежал заблокированным,
/// приложение не успело прислать следующую станцию, а время события уже
/// прошло. Считается по `ContentState.eventDate` (момент события с учётом
/// опоздания), а не по `ActivityContent.staleDate` — тот живёт на 30 минут
/// дольше и всё это время показывает устаревшую станцию как текущую.
@available(iOS 16.2, *)
enum TripActivityStaleness {
    /// Минута после события — запас на обновление приложения.
    static let grace: TimeInterval = 60

    /// Время события прошло больше минуты назад.
    static func isStale(eventDate: Date, at date: Date) -> Bool {
        date > eventDate.addingTimeInterval(grace)
    }

    /// Подпись перед таймером: к чему именно идёт отсчёт. До старта и на
    /// стоянке ближайшее событие — отправление (так его и считает движок),
    /// поэтому «ДО ОТПРАВЛЕНИЯ»; на финише считать уже некуда — «ДО КОНЦА
    /// РЕЙСА».
    static func timerLabel(
        for phase: TripActivityAttributes.ContentState.Phase?
    ) -> LocalizedStringKey {
        switch phase {
        case .some(.beforeDeparture), .some(.dwelling): return "ДО ОТПРАВЛЕНИЯ"
        case .some(.finished): return "ДО КОНЦА РЕЙСА"
        default: return "ДО ПРИБЫТИЯ"
        }
    }
}

/// Всё, что вью показывает на баннере и в острове, на момент `date`.
///
/// Источник — расписание в атрибутах активности (`derivedState(at:)`): система
/// не будит приложение в блокировке, поэтому станция, событие, фаза и полоса
/// выводятся из него на момент отрисовки. `ContentState` — только
/// запасной вариант для активности, начатой прошлой версией приложения: в ней
/// расписания нет, и вместо данных баннер показывает «ОБНОВИТЕ ПРИЛОЖЕНИЕ».
@available(iOS 16.2, *)
struct ActivityRenderState {
    let stationName: String
    let eventDate: Date
    let phase: TripActivityAttributes.ContentState.Phase?
    let progress: Double
    let isDwelling: Bool
    /// Расписания нет — данные действительно неизвестны.
    let isStale: Bool
    /// Окно стоянки: от прибытия до отправления. Нужно, чтобы полоса на
    /// стоянке убывала сама, без обновлений контента. Берётся из расписания в
    /// атрибутах (как `dwellingIndex` у `derivedState`), а не из `ContentState`:
    /// контент приходит раз в 30 с и на момент прибытия ещё может быть в пути.
    /// Новых полей в `ContentState` для этого не требуется.
    let dwellWindow: ClosedRange<Date>?

    init(
        attributes: TripActivityAttributes,
        state: TripActivityAttributes.ContentState,
        at date: Date
    ) {
        if let derived = attributes.derivedState(at: date) {
            stationName = derived.stationName
            eventDate = derived.eventDate
            phase = derived.phase
            progress = derived.progress
            isDwelling = derived.isDwelling
            isStale = false
            dwellWindow = derived.isDwelling
                ? Self.dwellWindow(at: date, stops: attributes.stops)
                : nil
        } else {
            // Расписания в активности нет (её начала прошлая версия). Это не
            // повод гасить таймер: берём последнее известное состояние, а
            // «нет данных» показываем только когда пусто и там.
            stationName = state.stationName
            eventDate = state.eventDate
            phase = state.phase
            progress = state.progressBarValue(at: date)
            isDwelling = state.isDwelling
            isStale = state.stationName.isEmpty
            // Расписания нет — окно стоянки может прийти только из контента
            // (сервис кладёт туда прибытие и отправление текущей станции).
            if state.isDwelling,
               let start = state.segmentStart,
               let end = state.segmentEnd,
               end > start {
                dwellWindow = start...end
            } else {
                dwellWindow = nil
            }
        }
    }

    /// Окно текущей стоянки по расписанию из атрибутов: первая не-техническая
    /// остановка, в чьём интервале прибытие ≤ `date` < отправление.
    private static func dwellWindow(
        at date: Date,
        stops: [TripActivityAttributes.Stop]
    ) -> ClosedRange<Date>? {
        for stop in stops where !stop.isTechnical {
            guard let arrival = stop.arrival,
                  let departure = stop.departure,
                  departure > arrival else { continue }
            if date >= arrival && date < departure { return arrival...departure }
        }
        return nil
    }

    /// Стоянка или финиш: полоса не заполняется вперёд.
    var isPaused: Bool { isDwelling || phase == .finished }
}

/// Правило таймера Live Activity — одно на баннер блокировки и на регионы
/// острова, чтобы две вьюхи не показывали разные значения в одну и ту же минуту.
///
/// `Text(timerInterval:)` тикает сам и на нуле замирает на «0:00»: система не
/// будит приложение в блокировке, и замороженный ноль может висеть на экране
/// до следующего обновления контента. Поэтому за `grace` секунд до события
/// цифры заменяются словом «сейчас», а дальше `derivedState(at:)` уже отдаёт
/// следующее событие — отсчёт начинается заново.
@available(iOS 16.2, *)
enum TripActivityCountdown {
    /// Запас на «сейчас»: столько секунд по обе стороны от момента события
    /// цифр нет. Таймер, у которого осталось меньше, всё равно успел бы
    /// дотикать до «0:00».
    static let grace: TimeInterval = 30

    enum Phase: Equatable {
        /// Данных нет: активность начата прошлой версией приложения.
        case unknown
        /// Событие наступило (остаток в пределах ±grace) — «сейчас».
        case now
        /// До события больше `grace` — тикающий отсчёт до `end`.
        case counting(to: Date)
        /// Событие прошло больше `grace` назад, а следующего в расписании нет
        /// (конец рейса): считать некуда.
        case ended
    }

    static func phase(of render: ActivityRenderState, at date: Date) -> Phase {
        if render.isStale { return .unknown }
        let remaining = render.eventDate.timeIntervalSince(date)
        if remaining > grace { return .counting(to: render.eventDate) }
        if remaining > -grace { return .now }
        return .ended
    }

    /// Грубые минуты для Always-On: без посекундного тика. «сейчас» и «—»
    /// сюда не попадают — их выбирает `phase(of:at:)`.
    static func coarseText(until end: Date, from date: Date) -> LocalizedStringKey {
        let seconds = end.timeIntervalSince(date)
        if seconds < 60 { return "<1 мин" }
        let minutes = Int((seconds / 60).rounded(.up))
        if minutes >= 60 {
            return LocalizedStringKey("\(minutes / 60) ч \(minutes % 60) мин")
        }
        return LocalizedStringKey("\(minutes) мин")
    }
}

/// Таймер Live Activity: единая вью для строки 3 баннера и обоих регионов
/// острова. Кегль, слот и приоритет задаёт вызывающий — здесь только правило:
/// «—» без данных, «сейчас» в окне события, иначе тикающий отсчёт. В Always-On
/// (экран 1 Гц) вместо посекундного тика — грубые минуты: и баннер, и остров
/// читают `isLuminanceReduced` сами, поэтому в одну и ту же минуту они
/// показывают одно и то же (раньше остров тикал секундами, а баннер считал
/// минуты — отсюда «0:00» против «3 мин»).
@available(iOS 16.2, *)
struct ActivityCountdownText: View {
    let render: ActivityRenderState
    /// Момент отрисовки. Он же начало системного таймера: при новом рендере
    /// отсчёт пересчитывается от текущего времени.
    let date: Date
    /// Цвет цифр — акцент рейса из контента активности.
    let accent: Color

    @Environment(\.isLuminanceReduced) private var luminanceReduced

    var body: some View {
        Group {
            switch TripActivityCountdown.phase(of: render, at: date) {
            case .unknown, .ended:
                Text("—")
                    .foregroundColor(QuietCards.textTertiary)
            case .now:
                Text("сейчас")
                    .foregroundColor(accent)
            case .counting(let end):
                // Один и тот же системный таймер на активном экране и в
                // Always-On. Грубые минуты, посчитанные на дате отрисовки,
                // застывали: экран блокировки не перерисовывает вью, и при
                // пробуждении рядом с ними появлялся совсем другой отсчёт.
                // Системный `Text(timerInterval:)` обновляется сам — в
                // Always-On реже, на активном экране каждую секунду.
                Text(timerInterval: date...end, countsDown: true)
                    .foregroundColor(accent)
            }
        }
        .lineLimit(1)
    }
}

/// Полоса прогресса Live Activity — общая для баннера и нижнего региона острова.
///
/// Полоса, нарисованная вручную (доля через `Rectangle`), перерисовывается
/// только по новому `ContentState`, а в блокировке приложение не просыпается —
/// полоса замирает на дате отрисовки. Двигает сама себя только
/// `ProgressView(timerInterval:)`: по окну `segmentStart...segmentEnd` она
/// заливается системой, без пушей и обновлений контента.
///
/// Окно есть и у фазы «в пути» — полосу заливает система по
/// `segmentStart...segmentEnd`. На стоянке то же системное окно, но
/// `countsDown: true`: полоса убывает от полной к нулю к отправлению.
/// Всё остальное (до отправления, финиш, старые активности без окна) —
/// статическая `ProgressView(value:)` на том же треке. Ручная полоса
/// с `GeometryReader` здесь не годится: в регионах острова он не рисуется
/// (AGENTS §11).
///
/// Два случая пустой полосы, из-за которых она пропадала или выглядела серой:
///  1. системная `ProgressView(timerInterval:)` с уже истёкшим окном не рисует
///     ничего — ни заливки, ни собственного трека; окно берётся из
///     `ContentState`, а он в блокировке приходит редко и легко отстаёт;
///  2. статическая доля 0 («до отправления» и старая активность без расписания)
///     давала пустой трек без единого пикселя заливки.
/// Поэтому окна проверяются на момент отрисовки, а статическая полоса у
/// активного рейса получает минимальную видимую заливку.
@available(iOS 16.2, *)
struct ActivityProgressBar: View {
    let state: TripActivityAttributes.ContentState
    let render: ActivityRenderState
    /// Момент отрисовки: по нему проверяется, что окно системной полосы ещё
    /// идёт. Без этой проверки истёкшее окно оставляло полностью пустое место.
    let date: Date
    /// Цвет заливки: акцент рейса. Стоянка тоже начинается акцентом — его
    /// съедает накрышка; серая на стоянке только статическая доля без окна.
    let accent: Color
    var height: CGFloat = 3

    var body: some View {
        Group {
            if let window = window {
                // В пути: акцент заливает полосу слева направо, ведёт система.
                ProgressView(timerInterval: window, countsDown: false)
                    .progressViewStyle(.linear)
                    .labelsHidden()
                    .tint(accent)
            } else if let dwell = dwellWindow {
                // Стоянка: та же системная полоса, что и в пути, но отсчёт
                // вниз — она убывает от полной к нулю к отправлению. Никаких
                // накрышек и второго слоя: трек рисует сама `ProgressView`,
                // поэтому двойной дорожки не бывает.
                ProgressView(timerInterval: dwell, countsDown: true)
                    .progressViewStyle(.linear)
                    .labelsHidden()
                    .tint(accent)
            } else {
                ProgressView(value: staticValue)
                    .progressViewStyle(.linear)
                    .labelsHidden()
                    .tint(render.isPaused ? QuietCards.textTertiary : accent)
            }
        }
        // Без `maxWidth: .infinity`: в регионах острова жадные рамки
        // запрещены (AGENTS §11), линейная полоса и так тянется по ширине.
        .frame(height: height)
        .background(Capsule().fill(QuietCards.track))
        .widgetAccentable()
        .accessibilityHidden(true)
    }

    /// Окно движения полосы вперёд. Только «в пути»: на стоянке полоса убывает
    /// (там `dwellWindow`), а до отправления окно из сервиса — весь рейс, и
    /// полоса врала бы, поехав задолго до старта. Окно, которое уже кончилось
    /// или ещё не началось, системной полосе не отдаём: она рисует по нему
    /// пустое место, и полоса «исчезает».
    private var window: ClosedRange<Date>? {
        guard !render.isStale, render.phase == .inTransit else { return nil }
        guard let start = state.segmentStart,
              let end = state.segmentEnd,
              end > start,
              date >= start, date < end else { return nil }
        return start...end
    }

    /// Окно стоянки: то же условие по времени — истёкшее окно не рисуется.
    private var dwellWindow: ClosedRange<Date>? {
        guard let dwell = render.dwellWindow, date < dwell.upperBound else { return nil }
        return dwell
    }

    /// Статическая доля на момент отрисовки.
    ///
    /// Ноль оставлял на экране голый серый трек, поэтому у активного рейса
    /// заливка не меньше 2 %: трек читается как трек, а не как пустое место.
    /// Финиш — полная полоса, устаревшие данные — пустой трек (это честное
    /// «неизвестно»), но он виден благодаря подложке.
    private var staticValue: Double {
        if render.isStale { return 0 }
        let clamped = min(max(render.progress, 0), 1)
        if render.phase == .finished { return 1 }
        return max(clamped, 0.02)
    }
}

/// Движение полосы прогресса в Live Activity — общее правило для баннера и
/// острова. Живёт на `ContentState`, а не в вьюхе: и баннер, и Dynamic Island
/// считают полосу одинаково, и обе вьюхи двигают её сами по датам окна.
/// Пока телефон заблокирован, приложение не просыпается и новых состояний не
/// шлёт — застывший `progress` полосу бы не двигал вовсе.
@available(iOS 16.2, *)
extension TripActivityAttributes.ContentState {
    /// Доля полосы на момент `date`.
    ///  - в пути: от последнего отправления до следующего прибытия, 0 → 1;
    ///  - на стоянке: обратный отсчёт 1 → 0 к отправлению;
    ///  - на финише: полная полоса.
    func progressBarValue(at date: Date) -> Double {
        if phase == .finished { return 1 }

        if let start = segmentStart, let end = segmentEnd, end > start {
            let total = end.timeIntervalSince(start)
            let travelled = min(max(date.timeIntervalSince(start) / total, 0), 1)
            return isDwelling ? 1 - travelled : travelled
        }

        if isDwelling, let dwell = dwellProgress {
            return min(max(dwell, 0), 1)
        }

        return min(max(progress, 0), 1)
    }

}

/// Баннер Live Activity на экране блокировки — плавающая карточка.
///
/// Система всегда отдаёт баннеру полную ширину и API, который её сузит, нет.
/// Поэтому фон конфигурации прозрачный (`activityBackgroundTint(.clear)` в
/// `KonduktorWidget.swift`), а подложку рисует сама вью: скруглённый
/// прямоугольник 22pt с отступами 12pt по бокам и 6pt сверху/снизу. Баннер
/// читается как карточка, вставленная в экран, а не как полоса во всю ширину.
///
/// Строки карточки (6pt между строками, 14pt внутри):
///  1. номер поезда + плашка опоздания;
///  2. станция слева, время события справа;
///  3. таймер 30pt в слоте 132pt, за ним подпись фазы капсом;
///  4. полоса 2.5pt.
///
/// Всё, что зависит от времени, считается по расписанию из атрибутов на момент
/// отрисовки: приложение в блокировке не просыпается, поэтому карточка сама
/// переключается на следующую станцию, когда событие прошло. Секунды таймера
/// тикают внутри `Text(timerInterval:)` нативно, а последние полминуты до
/// события и полминуты после него цифры заменены словом «сейчас» — «0:00»
/// на экране не остаётся никогда.
/// «ОБНОВИТЕ ПРИЛОЖЕНИЕ» — только когда расписания в активности нет вовсе
/// (её начала прошлая версия приложения).
@available(iOS 16.2, *)
struct TripLiveActivityLockView: View {
    let state: TripActivityAttributes.ContentState
    let attributes: TripActivityAttributes

    /// Always-On (экран в режиме 1 Гц): полосы в карточке нет вовсе, а таймер
    /// показывает грубые минуты вместо посекундного тика — это правило живёт
    /// в `ActivityCountdownText` и читается им из того же окружения.
    @Environment(\.isLuminanceReduced) private var luminanceReduced

    var body: some View {
        // Без `TimelineView`: его тики заставляют систему перерисовывать
        // активность и мешают экрану гаснуть. Секунды тикают внутри
        // `Text(timerInterval:)`, а станция и полоса меняются вместе с
        // `ContentState`, который присылает приложение.
        card(at: Date.now)
            // Кнопки системного действия на экране блокировки тоже в акценте рейса.
            .activitySystemActionForegroundColor(accent)
    }

    // MARK: Card

    @ViewBuilder
    private func card(at date: Date) -> some View {
        let render = ActivityRenderState(attributes: attributes, state: state, at: date)

        VStack(alignment: .leading, spacing: 6) {
            trainRow
            stationRow(render)
            timerRow(render, at: date)
            progressRow(render, at: date)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { cardBackdrop }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .combine)
    }

    // MARK: Backdrop

    /// Жидкое стекло на iOS 26, тонкий материал ниже: своего плотного фона
    /// нет — сквозь карточку видно обои, как у системных плашек.
    @ViewBuilder
    private var cardBackdrop: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        if #available(iOS 26.0, *) {
            Color.clear.glassEffect(.regular, in: shape)
        } else {
            shape.fill(.ultraThinMaterial)
        }
    }

    // MARK: Rows

    /// Строка 1: номер поезда слева, плашка опоздания справа.
    private var trainRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if !attributes.trainNumber.isEmpty {
                Text(attributes.trainNumber)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(QuietCards.textTertiary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }

            Spacer(minLength: 6)

            DelayChip(minutes: state.delayMinutes)
        }
    }

    /// Строка 2: станция слева, время события справа. При устаревших данных
    /// станция гаснет до 0.6: на экране уже не текущая.
    private func stationRow(_ render: ActivityRenderState) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(render.stationName.isEmpty ? attributes.routeTitle : render.stationName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(QuietCards.textPrimary.opacity(render.isStale ? 0.6 : 1))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .layoutPriority(1)

            Spacer(minLength: 8)

            Text(TripFormat.clock(render.eventDate, in: .current))
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(QuietCards.textSecondary)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(2)
        }
    }

    /// Строка 3: таймер в фиксированном слоте 132pt, подпись фазы — сразу за
    /// ним на той же базовой линии. Цифры и «сейчас» приходят из
    /// `ActivityCountdownText` — того же правила, что и в острове, поэтому
    /// баннер и остров не расходятся в одну минуту. Данных нет — «—», а
    /// подпись сменяется на «ОБНОВИТЕ ПРИЛОЖЕНИЕ».
    private func timerRow(_ render: ActivityRenderState, at date: Date) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            ActivityCountdownText(
                render: render,
                date: date,
                accent: accent
            )
            .font(.system(size: 30, weight: .semibold).monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(width: 132, alignment: .leading)
            .layoutPriority(2)

            Text(
                render.isStale
                    ? LocalizedStringKey("ОБНОВИТЕ ПРИЛОЖЕНИЕ")
                    : TripActivityStaleness.timerLabel(for: render.phase)
            )
            .font(.system(size: 10, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(QuietCards.textTertiary)
            .lineLimit(1)
            .truncationMode(.tail)
            .fixedSize(horizontal: false, vertical: true)
            .minimumScaleFactor(0.7)
            .layoutPriority(0)

            Spacer(minLength: 0)
        }
    }

    /// Строка 4: полоса 2.5pt. В пути её заливает система по
    /// `segmentStart...segmentEnd` (без обновлений контента), на стоянке она
    /// убывает, на финише — статическая полная. В Always-On полосы нет вовсе:
    /// на экране 1 Гц она не читается и только заставляет систему перерисовывать
    /// карточку. Остров этот гейт не трогает — там полоса остаётся всегда.
    @ViewBuilder
    private func progressRow(_ render: ActivityRenderState, at date: Date) -> some View {
        if !luminanceReduced {
            ActivityProgressBar(
                state: state,
                render: render,
                date: date,
                accent: accent,
                height: 2.5
            )
            .padding(.top, 4)
        }
    }

    /// Акцент из контента активности: не зависит от App Group и entitlement.
    private var accent: Color { Color(hex: state.accentHex) }
}

#endif
