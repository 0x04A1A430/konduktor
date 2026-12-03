import SwiftUI
import Core

// MARK: - Metrics

private enum StationSheetMetrics {
    /// Фактическое время — 26 / w600, табличные цифры (крупнее h2, но не h1).
    static let timeFont = Font.system(size: 26, weight: .semibold).monospacedDigit()
    /// Плановое время, когда оно перечёркнуто задержкой.
    static let plannedFont = Theme.Typo.data
    static let captionHeight: CGFloat = 14
    static let plannedHeight: CGFloat = 16
    static let actualHeight: CGFloat = 34
    static let timeSpacing: CGFloat = 2
    /// Трек сегментов: 36 pt, выбранный сегмент внутри.
    static let segmentHeight: CGFloat = 36
    static let segmentInset: CGFloat = 2
    static let border: CGFloat = 1
    static let noteLimit = 280
    static let noteMinHeight: CGFloat = 120
    static let notePadding: CGFloat = 12
    static let editorInset: CGFloat = 4
    static let editorTopInset: CGFloat = 4
    static let animation: Double = 0.2
    static let focusAnimation: Double = 0.15
}

// MARK: - StationSheet

/// Лист станции: время прибытия/отправления, сторона платформы, заметка.
struct StationSheet: View {
    let runtime: TripRuntime
    let stationIndex: Int
    let onSave: (String?, PlatformSide) -> Void
    /// Флаг напоминания живёт в defaults, вне стора: после записи просим перепланировать.
    let onReminderChange: (() -> Void)?

    @Environment(\.dismiss) private var dismiss

    @State private var note: String
    @State private var platform: PlatformSide
    @State private var remind: Bool = false

    @Namespace private var platformNamespace

    init(
        runtime: TripRuntime,
        stationIndex: Int,
        onSave: @escaping (String?, PlatformSide) -> Void,
        onReminderChange: (() -> Void)? = nil
    ) {
        self.runtime = runtime
        self.stationIndex = stationIndex
        self.onSave = onSave
        self.onReminderChange = onReminderChange

        let station: Station? = runtime.trip.stations.indices.contains(stationIndex)
            ? runtime.trip.stations[stationIndex]
            : nil
        _note = State(initialValue: station?.note ?? "")
        _platform = State(initialValue: station?.platform ?? .unknown)
    }

    /// Удобная точка входа для экрана рейса: станция берётся из стора.
    init(store: TripStore, stationID: UUID) {
        let runtime = store.runtime ?? StationSheet.makeRuntime(store: store)
        let index = runtime.trip.stations.firstIndex { $0.id == stationID } ?? 0
        self.init(
            runtime: runtime,
            stationIndex: index,
            onSave: { newNote, newPlatform in
                store.updateStation(id: stationID, note: newNote, platform: newPlatform)
            },
            onReminderChange: {
                // `updateStation` без изменений перепланирует напоминания рейса.
                store.updateStation(id: stationID)
            }
        )
    }

    private static func makeRuntime(store: TripStore) -> TripRuntime {
        let trip = store.trip ?? Trip(trainNumber: "", startDate: store.now, stations: [])
        return TripEngine.evaluate(trip: trip, now: store.now, delay: nil)
    }

    // MARK: Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                header

                timesGroup

                platformSection

                noteSection

                reminderRow
            }
            .padding(.horizontal, Theme.Space.xl)
            .padding(.top, Theme.Space.l)
            .padding(.bottom, Theme.Space.l)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .scrollIndicators(.hidden)
        .background(Theme.Color.sheet.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .sheetBackground()
    }

    /// Кнопка всегда на виду, даже в половинном детенте: контент скроллится под ней.
    private var footer: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(Theme.Color.borderSubtle)
                .frame(height: Theme.Metric.hairline)

            Button("Готово") {
                save()
            }
            .buttonStyle(PrimaryButton())
            .padding(.horizontal, Theme.Space.xl)
            .padding(.top, Theme.Space.m)
            .padding(.bottom, Theme.Space.m)
        }
        .background(Theme.Color.sheet)
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(station?.name ?? "Станция")
                .font(Theme.Typo.title1)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)

            if let date = stationDate {
                Text(dateLine(date))
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .lineLimit(2)
            } else {
                Text("Время местное, \(zoneLabel) · \(cityLabel)")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.Color.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// «4 декабря, пт · время местное UTC+4 · Саратов».
    private func dateLine(_ date: Date) -> String {
        let full = DayBoundaries.fullDate(date, in: timeZone)
        let weekday = DayBoundaries.weekdayShort(date, in: timeZone)
        return "\(full), \(weekday) · время местное \(zoneLabel) · \(cityLabel)"
    }

    // MARK: Times

    /// Времена — две равные колонки в одной тихой карточке.
    private var timesGroup: some View {
        Panel {
            HStack(alignment: .top, spacing: 0) {
                timeColumn(
                    title: "Прибытие",
                    planned: station?.arrival,
                    actual: stationRuntime?.arrival
                )

                Rectangle()
                    .fill(Theme.Color.borderSubtle)
                    .frame(width: StationSheetMetrics.border)
                    .padding(.vertical, Theme.Space.xs)
                    .accessibilityHidden(true)

                timeColumn(
                    title: "Отправление",
                    planned: station?.departure,
                    actual: stationRuntime?.departure
                )
            }
        }
    }

    private func timeColumn(title: String, planned: Date?, actual: Date?) -> some View {
        let showShift = isDelayed && actual != nil && planned != actual
        let plannedText = (showShift ? planned : nil).map(clock) ?? " "
        let actualColor = actual == nil
            ? Theme.Color.textTertiary
            : (showShift ? Theme.Color.late : Theme.Color.textPrimary)

        return VStack(alignment: .leading, spacing: StationSheetMetrics.timeSpacing) {
            Text(LocalizedStringKey(title))
                .font(Theme.Typo.caption)
                .foregroundStyle(Theme.Color.textTertiary)
                .lineLimit(1)
                .frame(height: StationSheetMetrics.captionHeight, alignment: .leading)

            // Слот планового времени есть всегда, иначе колонки разъезжаются по базовой линии.
            Text(plannedText)
                .font(StationSheetMetrics.plannedFont)
                .foregroundStyle(Theme.Color.textTertiary)
                .strikethrough(showShift, color: Theme.Color.textTertiary)
                .lineLimit(1)
                .frame(height: StationSheetMetrics.plannedHeight, alignment: .leading)

            Text(actual.map(clock) ?? "—")
                .font(StationSheetMetrics.timeFont)
                .foregroundStyle(actualColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(height: StationSheetMetrics.actualHeight, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.trailing, Theme.Space.m)
    }

    // MARK: Platform

    private var platformSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            SectionLabel("Сторона платформы")

            platformControl
        }
    }

    /// Трек r14 h36 на raised, выбранный сегмент — surface с линией 1 pt.
    private var platformControl: some View {
        HStack(spacing: StationSheetMetrics.segmentInset) {
            ForEach(platformOptions, id: \.self) { side in
                Button {
                    guard platform != side else { return }
                    Haptics.selection()
                    withAnimation(.easeOut(duration: StationSheetMetrics.animation)) {
                        platform = side
                    }
                } label: {
                    Text(title(for: side))
                        .font(Theme.Typo.footnote.weight(.semibold))
                        .foregroundStyle(
                            platform == side ? Theme.Color.textPrimary : Theme.Color.textSecondary
                        )
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity)
                        .frame(
                            height: StationSheetMetrics.segmentHeight
                                - StationSheetMetrics.segmentInset * 2
                        )
                        .background {
                            if platform == side {
                                platformThumb
                                    .matchedGeometryEffect(id: "platformThumb", in: platformNamespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(platform == side ? .isSelected : [])
            }
        }
        .padding(StationSheetMetrics.segmentInset)
        .frame(height: StationSheetMetrics.segmentHeight)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
                .fill(Theme.Color.raised)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
                .strokeBorder(Theme.Color.borderSubtle, lineWidth: StationSheetMetrics.border)
        )
    }

    private var platformThumb: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
        return shape
            .fill(Theme.Color.surface)
            .overlay(shape.strokeBorder(Theme.Color.borderSubtle, lineWidth: StationSheetMetrics.border))
    }

    // MARK: Note

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            SectionLabel(
                "Заметка",
                value: "\(note.count)/\(StationSheetMetrics.noteLimit)"
            )

            StationNoteField(text: $note)
                .onChangeCompat(of: note) { newValue in
                    if newValue.count > StationSheetMetrics.noteLimit {
                        note = String(newValue.prefix(StationSheetMetrics.noteLimit))
                    }
                }
        }
    }

    // MARK: Reminder

    private var reminderRow: some View {
        Toggle(isOn: $remind) {
            Text("Напомнить на этой станции")
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textPrimary)
        }
        .tint(Theme.Color.accent)
        .padding(.horizontal, Theme.Space.xs)
        .frame(minHeight: Theme.Metric.routeRowHeight)
        .onAppear {
            guard let key = reminderKey else { return }
            remind = UserDefaults.standard.bool(forKey: key)
        }
        .onChangeCompat(of: remind) { isOn in
            guard let key = reminderKey else { return }
            guard UserDefaults.standard.bool(forKey: key) != isOn else { return }
            UserDefaults.standard.set(isOn, forKey: key)
            onReminderChange?()
        }
    }

    /// `reminder.<stationUUID>`: ключ станции, а не рейса.
    private var reminderKey: String? {
        station.map { StorageKey.stationReminderFlag($0.id) }
    }

    // MARK: Helpers

    private var platformOptions: [PlatformSide] {
        [.left, .right, .unknown]
    }

    private func title(for side: PlatformSide) -> String {
        switch side {
        case .left: return "Левая"
        case .right: return "Правая"
        case .unknown: return "Неизвестно"
        }
    }

    private var station: Station? {
        guard runtime.trip.stations.indices.contains(stationIndex) else { return nil }
        return runtime.trip.stations[stationIndex]
    }

    private var stationRuntime: StationRuntime? {
        guard runtime.stations.indices.contains(stationIndex) else { return nil }
        return runtime.stations[stationIndex]
    }

    /// Дата для строки под заголовком: фактическое время, если оно есть.
    private var stationDate: Date? {
        stationRuntime?.arrival ?? stationRuntime?.departure
            ?? station?.arrival ?? station?.departure
    }

    private var isDelayed: Bool {
        (runtime.delay?.minutes ?? 0) != 0
    }

    private var timeZone: TimeZone {
        station?.timeZone ?? TimeZone(identifier: "Europe/Moscow") ?? .current
    }

    private var zoneLabel: String {
        if let station, station.arrival != nil || station.departure != nil {
            return station.shortZoneLabel
        }
        let seconds = timeZone.secondsFromGMT(for: runtime.now)
        let hours = seconds / 3600
        let minutes = abs(seconds % 3600) / 60
        let sign = hours >= 0 ? "+" : "−"
        if minutes == 0 {
            return "UTC\(sign)\(abs(hours))"
        }
        return "UTC\(sign)\(abs(hours)):\(String(format: "%02d", minutes))"
    }

    private var cityLabel: String {
        let identifier = station?.timeZoneID ?? "Europe/Moscow"
        switch identifier {
        case "Europe/Moscow": return "Москва"
        case "Europe/Saratov": return "Саратов"
        case "Asia/Yekaterinburg": return "Екатеринбург"
        default: return identifier.split(separator: "/").last.map(String.init) ?? identifier
        }
    }

    private func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.timeZone = timeZone
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func save() {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        onSave(trimmed.isEmpty ? nil : trimmed, platform)
        dismiss()
    }
}

// MARK: - Note field

/// Заметка: утопленное поле r14, минимум 120, плейсхолдер подписью.
private struct StationNoteField: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
        return ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .focused($isFocused)
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .tint(Theme.Color.accent)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
                .padding(.horizontal, StationSheetMetrics.editorInset)
                .padding(.vertical, StationSheetMetrics.editorTopInset)

            if text.isEmpty {
                Text("Например: стоп-кран у третьего вагона")
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .padding(.horizontal, StationSheetMetrics.notePadding)
                    .padding(.vertical, StationSheetMetrics.notePadding)
                    .allowsHitTesting(false)
            }
        }
        .frame(
            maxWidth: .infinity,
            minHeight: StationSheetMetrics.noteMinHeight,
            alignment: .topLeading
        )
        .background(shape.fill(Theme.Color.inset))
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                isFocused ? Theme.Color.accent : Theme.Color.borderSubtle,
                lineWidth: StationSheetMetrics.border
            )
        )
        .animation(.easeOut(duration: StationSheetMetrics.focusAnimation), value: isFocused)
    }
}
