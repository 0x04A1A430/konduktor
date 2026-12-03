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
            if let date {
                Text(timerInterval: Date.now...max(Date.now, date), countsDown: true)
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

    /// Стоянка или финиш: полоса серая, движение остановилось.
    var progressBarPaused: Bool {
        isDwelling || phase == .finished
    }
}

/// Баннер Live Activity на экране блокировки — спокойная редакционная строка:
/// тонкая акцентная линия слева, три строки данных и плоский прогресс.
/// Без карточек, стекла и градиентов.
///
///  1. номер поезда + плашка опоздания;
///  2. станция слева, остаток пути и время прибытия справа (13 semibold mono);
///  3. таймер в слоте 118pt, сразу за ним — подпись «ДО ПРИБЫТИЯ /
///     ДО ОТПРАВЛЕНИЯ / ДО КОНЦА РЕЙСА» на той же базовой линии;
///  4. полоса 2.5pt: в пути растёт по акценту, на стоянке идёт назад серым.
///
/// Когда событие прошло больше минуты назад, цифры сменяются на «—»: считать
/// в плюс нечего, станция на экране уже не текущая.
@available(iOS 16.2, *)
struct TripLiveActivityLockView: View {
    let state: TripActivityAttributes.ContentState
    let attributes: TripActivityAttributes

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            // Линия по высоте контента: HStack растягивает её сам.
            Rectangle()
                .fill(accent)
                .frame(width: 3)
                .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                .accessibilityHidden(true)

            // Таймер идёт сам, а подпись, станция и полоса — нет: раз в 15 с
            // проверяем, не протухли ли данные и где сейчас полоса. Приложение
            // в блокировке не просыпается, поэтому движение считаем здесь.
            TimelineView(.periodic(from: .now, by: 15)) { timeline in
                content(at: timeline.date)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        // Кнопки системного действия на экране блокировки тоже в акценте рейса.
        .activitySystemActionForegroundColor(accent)
        .accessibilityElement(children: .combine)
    }

    // MARK: Content

    @ViewBuilder
    private func content(at date: Date) -> some View {
        let stale = TripActivityStaleness.isStale(eventDate: state.eventDate, at: date)

        VStack(alignment: .leading, spacing: 6) {
            // Строка 1: номер поезда слева, плашка опоздания справа.
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if !attributes.trainNumber.isEmpty {
                    Text(attributes.trainNumber)
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(QuietCards.textTertiary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }

                Spacer(minLength: 6)

                DelayChip(minutes: state.delayMinutes)
            }

            // Строка 2: станция слева, остаток пути и время прибытия справа.
            // Станция на экране могла остаться прежней, пока телефон лежал
            // заблокированным: при устаревших данных гасим её до 0.6.
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(state.stationName.isEmpty ? attributes.routeTitle : state.stationName)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(QuietCards.textPrimary.opacity(stale ? 0.6 : 1))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .layoutPriority(1)

                Spacer(minLength: 8)

                if let kilometres = state.remainingKilometres {
                    Text("\(String(kilometres)) км")
                        .font(.system(size: 11, weight: .regular).monospacedDigit())
                        .foregroundStyle(QuietCards.textTertiary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .layoutPriority(2)
                }

                Text(TripFormat.clock(state.eventDate, in: .current))
                    .font(.system(size: 13, weight: .semibold).monospacedDigit())
                    .foregroundStyle(QuietCards.textSecondary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(2)
            }

            // Строка 3: таймер первым, в своём слоте 118pt; подпись — сразу за
            // ним на той же базовой линии. Когда событие прошло больше минуты
            // назад, вместо цифр «—»: прибавляющиеся секунды уже не про эту
            // станцию, а подпись сменяется на «ОБНОВИТЕ ПРИЛОЖЕНИЕ».
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if stale {
                    Text("—")
                        .font(.system(size: 26, weight: .semibold).monospacedDigit())
                        .foregroundStyle(QuietCards.textTertiary)
                        .lineLimit(1)
                        .frame(width: 118, alignment: .leading)
                        .layoutPriority(2)
                } else {
                    Text(timerInterval: Date.now...max(Date.now, state.eventDate), countsDown: true)
                        .font(.system(size: 26, weight: .semibold).monospacedDigit())
                        .foregroundStyle(accent)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(width: 118, alignment: .leading)
                        .layoutPriority(2)
                }

                Text(
                    stale
                        ? LocalizedStringKey("ОБНОВИТЕ ПРИЛОЖЕНИЕ")
                        : TripActivityStaleness.timerLabel(for: state.phase)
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

            // Полоса 2.5pt: в пути — акцент, на стоянке — обратный отсчёт до
            // отправления серым, на финише — полная серая.
            QuietProgressBar(
                value: state.progressBarValue(at: date),
                height: 2.5,
                cornerRadius: 1.25,
                track: QuietCards.track,
                accent: state.progressBarPaused ? QuietCards.textTertiary : accent
            )
            .padding(.top, 1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Акцент из контента активности: не зависит от App Group и entitlement.
    private var accent: Color { Color(hex: state.accentHex) }
}

#endif
