import Foundation
import SwiftUI
import WidgetKit
import Core

#if canImport(ActivityKit) && !os(watchOS)
import ActivityKit
#endif

// MARK: - Quiet Cards roles
//
// Роли «Quiet Cards / Graphite & Lavender» → существующие имена токенов темы.
// Новые имена (`elevated`, `border`, `borderSubtle`, `accentSubtle`, `error`)
// приезжают отдельным коммитом в Shared/Theme/Theme.swift; правится только
// правая часть, остальной код виджетов не меняется. Литералов цвета здесь нет.
enum QuietCards {
    /// Подложка карточки (было: raised).
    static let elevated = Theme.Color.surface2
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

/// Единственный источник цифр в острове, баннере Live Activity и виджетах.
///
/// Файл-скоуп `private` здесь не подходит: те же цифры нужны регионам
/// Dynamic Island в `KonduktorWidget.swift`, поэтому тип internal — но он
/// объявлен в этом файле и живёт только в Widget-таргете.
///
/// Ширина зафиксирована под самую длинную строку таймера — «1:02:33»
/// (7 знаков), поэтому блок цифр не переезжает и не меняет кегль, когда
/// значение становится короче («9:59») или длиннее. Цифры табличные, строка
/// не переносится и не сжимается родителем (`.fixedSize`), а
/// `.minimumScaleFactor(0.8)` остаётся страховкой от обрезки в чужих раскладках.
struct DigitText: View {
    enum Slot {
        /// Dynamic Island, компактное состояние.
        case islandCompact
        /// Dynamic Island, раскрытое состояние (нижняя зона).
        case islandExpanded
        /// Аксессуар экрана блокировки (rectangular).
        case lockAccessory
        /// Круговой аксессуар: места мало, поэтому кегль ниже.
        case accessoryCircular
        /// Баннер Live Activity на экране блокировки.
        case banner
        /// Домашний виджет (small / medium, левая колонка).
        case home

        /// Ширина под «1:02:33» при выбранном кегле (с запасом ≥3pt).
        /// 7 знаков = 4.2em (6 цифр по 0.6em + 2 двоеточия по 0.3em).
        var width: CGFloat {
            switch self {
            case .islandCompact: return 46
            case .islandExpanded: return 96
            case .lockAccessory: return 96
            case .accessoryCircular: return 44
            case .banner: return 104
            case .home: return 118
            }
        }

        /// Кегль проверен по «1:02:33»: 46/12, 96/24, 96/22, 44/10, 104/28, 118/27.
        /// На длинной строке ширина даёт лёгкое сжатие (≈0.88–0.95), поэтому
        /// `.minimumScaleFactor(0.8)` держит запас: строка не обрезается ни в
        /// компакте, ни в раскрытом острове, ни в баннере.
        var size: CGFloat {
            switch self {
            case .islandCompact: return 12
            case .islandExpanded: return 24
            case .lockAccessory: return 22
            case .accessoryCircular: return 10
            case .banner: return 28
            case .home: return 27
            }
        }

        var alignment: Alignment {
            switch self {
            case .islandCompact: return .trailing
            case .accessoryCircular: return .center
            default: return .leading
            }
        }

        /// Круговой аксессуар отдаём раскладке системы: там узко, и лучше
        /// пропорционально уменьшить кегль, чем зафиксировать блок.
        var isRigid: Bool {
            self != .accessoryCircular
        }
    }

    let date: Date?
    let slot: Slot
    var color: Color = QuietCards.textPrimary

    var body: some View {
        Group {
            if let date, date.timeIntervalSinceNow > 0.5 {
                Text(timerInterval: Date.now...date, countsDown: true)
                    .foregroundStyle(color)
            } else {
                Text("—")
                    .foregroundStyle(QuietCards.textTertiary)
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
    let slot: DigitText.Slot

    var body: some View {
        DigitText(
            date: date,
            slot: slot,
            color: renderingMode == .fullColor ? QuietCards.accent : Color.primary
        )
        .widgetAccentable()
    }
}

// MARK: - Progress

/// Плоский трек: `track` + accent-заливка. Без градиентов.
/// `accent` по умолчанию — палитра из App Group (виджеты); Live Activity
/// передаёт цвет из контента.
struct QuietProgressBar: View {
    let value: Double
    var height: CGFloat = 3
    /// Скругление торцов. `nil` — капсула (торец = половина высоты).
    /// Live Activity задаёт 1.25 явно: на высоте 2.5 капсула и скругление
    /// читаются одинаково, но число видно в коде.
    var cornerRadius: CGFloat? = nil
    var track: Color = QuietCards.borderSubtle
    var accent: Color = QuietCards.accent

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                barShape
                    .fill(track)
                barShape
                    .fill(accent)
                    .frame(width: proxy.size.width * clamped)
                    .widgetAccentable()
            }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }

    private var barShape: AnyShape {
        guard let cornerRadius else { return AnyShape(Capsule()) }
        return AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private var clamped: CGFloat {
        CGFloat(min(max(value, 0), 1))
    }
}

// MARK: - Root (small + medium)

struct KonduktorWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: KonduktorEntry

    var body: some View {
        Group {
            if family == .systemMedium {
                MediumWidgetView(runtime: entry.runtime)
            } else {
                SmallWidgetView(runtime: entry.runtime)
            }
        }
        .widgetBackground()
        .widgetCardBorder()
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
            Capsule()
                .fill(QuietCards.accent)
                .frame(width: 24, height: 3)
                .widgetAccentable()
                .padding(.bottom, 6)

            Text("ДО ПРИБЫТИЯ")
                .font(.system(size: 10, weight: .semibold))
                .tracking(0.8)
                .foregroundStyle(QuietCards.textTertiary)
                .lineLimit(1)

            Text(stationName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(QuietCards.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .padding(.top, 2)

            Spacer(minLength: 4)

            DigitText(date: nextEvent?.date, slot: .home, color: timerColor)

            if let planned {
                Text(TripFormat.clock(planned, in: stationTimeZone))
                    .font(.system(size: 11, weight: .regular).monospacedDigit())
                    .foregroundStyle(QuietCards.textTertiary)
                    .lineLimit(1)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(14)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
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

    /// >10 мин — primary, ≤10 мин — accent, стоянка — ok, ≤1 мин до отправления — late.
    private var timerColor: Color {
        guard let event = nextEvent else { return QuietCards.textTertiary }
        let remaining = event.date.timeIntervalSince(runtime.now)

        if case .dwelling = runtime.phase {
            return remaining <= 60 ? QuietCards.error : QuietCards.ok
        }
        if remaining <= 10 * 60 { return QuietCards.accent }
        return QuietCards.textPrimary
    }
}

struct EmptyTripWidgetView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Spacer(minLength: 0)
            Image(systemName: "tram.fill")
                .font(.system(size: 28, weight: .regular))
                .foregroundStyle(QuietCards.accent)
            Text("Нет рейса")
                .font(Theme.Typo.footnote)
                .foregroundStyle(QuietCards.textTertiary)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(14)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

// MARK: - Medium

struct MediumWidgetView: View {
    let runtime: TripRuntime?

    var body: some View {
        if let runtime {
            GeometryReader { proxy in
                HStack(spacing: 0) {
                    SmallTripColumn(runtime: runtime)
                        .frame(width: proxy.size.width * 0.45)

                    Rectangle()
                        .fill(QuietCards.borderSubtle)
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
                ForEach(rows) { row in
                    WidgetStationRowView(row: row)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.leading, 12)
        .padding(.trailing, 14)
        .padding(.vertical, 14)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    // MARK: Status

    private var statusTitle: String {
        if let delay = runtime.delay, delay.minutes != 0 {
            return TripFormat.signedMinutes(delay.minutes)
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

        var result: [WidgetStationRow] = []
        for station in stations[start...] where !station.isTechnical {
            guard let date = station.arrival ?? station.departure else { continue }
            result.append(
                WidgetStationRow(
                    id: station.id,
                    time: TripFormat.clock(date, in: station.timeZone),
                    name: station.name,
                    isFirst: result.isEmpty
                )
            )
            if result.count == 3 { break }
        }
        return result
    }
}

struct WidgetStationRow: Identifiable {
    let id: UUID
    let time: String
    let name: String
    let isFirst: Bool
}

struct WidgetStationRowView: View {
    let row: WidgetStationRow

    var body: some View {
        HStack(spacing: 6) {
            Capsule()
                .fill(row.isFirst ? QuietCards.accent : QuietCards.borderSubtle)
                .frame(width: 2, height: 18)

            Text(row.time)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .foregroundStyle(QuietCards.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 38, alignment: .leading)

            Text(row.name)
                .font(.system(size: 13, weight: .regular))
                .foregroundStyle(QuietCards.textSecondary)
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
        case .neutral: return QuietCards.textSecondary
        // Текст на `accentSoft` — «чернильный» акцент, а не заливка.
        case .accent: return QuietCards.accentText
        case .ok: return QuietCards.ok
        case .late: return QuietCards.error
        }
    }

    private var background: Color {
        switch tone {
        case .neutral: return QuietCards.inset
        case .accent: return QuietCards.accentSubtle
        case .ok: return QuietCards.okSubtle
        case .late: return QuietCards.errorSubtle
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
            .font(.system(size: 11, weight: .semibold).monospacedDigit())
            .foregroundStyle(foreground)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(background))
    }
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
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 5) {
                Capsule()
                    .fill(QuietCards.accent)
                    .frame(width: 14, height: 3)
                    .widgetAccentable()
                Text(stationName)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(QuietCards.textSecondary)
                    .lineLimit(1)
            }

            LockDigitText(date: runtime?.nextEvent?.date, slot: .lockAccessory)

            QuietProgressBar(value: progress, height: 3)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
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
                .font(.system(size: 11, weight: .semibold))
        } currentValueLabel: {
            LockDigitText(date: runtime?.nextEvent?.date, slot: .accessoryCircular)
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

/// Полоса прогресса Live Activity — общая для баннера и нижнего региона острова.
///
/// `QuietProgressBar` рисует долю через `Rectangle` и `GeometryReader`: система
/// такую вью перерисовывает только по новому `ContentState`, а в блокировке
/// приложение не просыпается — полоса замирает на дате отрисовки. Двигает сама
/// себя только `ProgressView(timerInterval:)`: по окну `segmentStart...segmentEnd`
/// она заливается системой, без пушей и обновлений контента.
///
/// Окно есть и у фазы «в пути» — полосу заливает система по
/// `segmentStart...segmentEnd`. На стоянке то же системное окно, но
/// `countsDown: true`: полоса убывает от полной к нулю к отправлению.
/// Финиш и старые активности без окна — статическая
/// `ProgressView(value:)` на той же высоте и с тем же треком. `GeometryReader`
/// из `QuietProgressBar` здесь не годится: в регионах острова он не рисуется
/// (AGENTS §11).
@available(iOS 16.2, *)
struct ActivityProgressBar: View {
    let state: TripActivityAttributes.ContentState
    let render: ActivityRenderState
    /// Цвет заливки: акцент рейса. Стоянка тоже начинается акцентом — его
    /// съедает накрышка; серая на стоянке только статическая доля без окна.
    let accent: Color
    var height: CGFloat = 3

    var body: some View {
        Group {
            if let window {
                // В пути: акцент заливает полосу слева направо, ведёт система.
                ProgressView(timerInterval: window, countsDown: false)
                    .progressViewStyle(.linear)
                    .labelsHidden()
                    .tint(accent)
            } else if let dwell = render.dwellWindow {
                // Стоянка: та же системная полоса, что и в пути, но отсчёт
                // вниз — она убывает от полной к нулю к отправлению. Никаких
                // накрышек и второго слоя: трек рисует сама `ProgressView`,
                // поэтому двойной дорожки не бывает.
                ProgressView(timerInterval: dwell, countsDown: true)
                    .progressViewStyle(.linear)
                    .labelsHidden()
                    .tint(accent)
            } else {
                ProgressView(value: clampedStaticValue)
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
    /// (там `render.dwellWindow`), а до отправления окно из сервиса — весь
    /// рейс, и полоса врала бы, поехав задолго до старта.
    private var window: ClosedRange<Date>? {
        guard !render.isStale, render.phase == .inTransit else { return nil }
        guard let start = state.segmentStart,
              let end = state.segmentEnd,
              end > start else { return nil }
        return start...end
    }

    /// Значение на момент отрисовки: для стоянки, финиша и старых активностей
    /// это та доля, которую раньше считала заливка.
    private var clampedStaticValue: Double {
        min(max(render.progress, 0), 1)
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
/// Всё, что зависит от времени, считается по расписанию из атрибутов на каждом
/// Каждый вызов `ActivityKit` без анимаций: приложение в блокировке не просыпается,
/// поэтому карточка сама переключается на следующую станцию, когда событие
/// прошло. Секунды таймера тикают внутри `Text(timerInterval:)` нативно.
/// «ОБНОВИТЕ ПРИЛОЖЕНИЕ» — только когда расписания в активности нет вовсе
/// (её начала прошлая версия приложения).
@available(iOS 16.2, *)
struct TripLiveActivityLockView: View {
    let state: TripActivityAttributes.ContentState
    let attributes: TripActivityAttributes

    /// Always-On (экран в режиме 1 Гц): показываем грубые минуты, чтобы не
    /// заставлять систему перерисовывать карточку каждую секунду.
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
            timerRow(render)
            progressRow(render)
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
    /// ним на той же базовой линии. Данных нет — вместо цифр «—», а подпись
    /// сменяется на «ОБНОВИТЕ ПРИЛОЖЕНИЕ».
    private func timerRow(_ render: ActivityRenderState) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            timerText(render)
                .font(.system(size: 30, weight: .semibold).monospacedDigit())
                .foregroundStyle(render.isStale ? QuietCards.textTertiary : accent)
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

    /// Экран активен — обычный тикающий отсчёт (20:15, 1:02:33).
    /// Always-On — грубые минуты («1 ч 20 мин», «20 мин», «<1 мин», «сейчас»),
    /// без посекундной перерисовки. Только баннер блокировки: остров этот
    /// флаг не читает и остаётся тикающим.
    @ViewBuilder
    private func timerText(_ render: ActivityRenderState) -> some View {
        if render.isStale || render.eventDate.timeIntervalSinceNow <= 0.5 {
            Text("—")
        } else if luminanceReduced {
            Text(remainingText(for: render))
        } else {
            // Нативный тикающий отсчёт: система сама решает, как часто его
            // обновлять, и это не будит дисплей.
            Text(timerInterval: Date.now...render.eventDate, countsDown: true)
        }
    }

    /// Крупными минутами, без секунд: на экране блокировки и Always-On
    /// секунды всё равно не читаются, а точный тик заставляет систему
    /// перерисовывать карточку.
    private func remainingText(for render: ActivityRenderState) -> LocalizedStringKey {
        let seconds = render.eventDate.timeIntervalSinceNow
        if render.isStale { return "—" }
        if seconds <= 0 { return "сейчас" }
        if seconds < 60 { return "<1 мин" }
        let minutes = Int((seconds / 60).rounded(.up))
        if minutes >= 60 {
            let hours = minutes / 60
            let rest = minutes % 60
            return LocalizedStringKey("\(hours) ч \(rest) мин")
        }
        return LocalizedStringKey("\(minutes) мин")
    }

    /// Строка 4: полоса 2.5pt. В пути её заливает система по
    /// `segmentStart...segmentEnd` (без обновлений контента), на стоянке она
    /// убывает, на финише — статическая полная. В Always-On полосы нет вовсе:
    /// на экране 1 Гц она не читается и только заставляет систему перерисовывать
    /// карточку. Остров этот гейт не трогает — там полоса остаётся всегда.
    @ViewBuilder
    private func progressRow(_ render: ActivityRenderState) -> some View {
        if !luminanceReduced {
            ActivityProgressBar(
                state: state,
                render: render,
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
