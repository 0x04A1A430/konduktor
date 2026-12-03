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
    /// Трек сегментов: 32 pt, выбранный сегмент внутри.
    static let segmentHeight: CGFloat = 32
    static let segmentInset: CGFloat = 2
    static let border: CGFloat = 1
    static let noteLimit = 280
    static let noteMinHeight: CGFloat = 64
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
    /// Долгая память станций: правка заметки/платформы живёт и после рейса.
    @EnvironmentObject private var stationMemory: StationMemoryStore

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
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                header

                timesGroup

                platformSection

                reminderSection

                // До поля заметки 6 pt при общих зазорах 8.
                noteSection
                    .padding(.top, Theme.Space.inline - Theme.Space.s)
            }
            .padding(.horizontal, Theme.Space.xl)
            .padding(.top, Theme.Space.m)
            .padding(.bottom, Theme.Space.s)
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
                Text(headerTimeNote)
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.Color.textTertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// «4 декабря, пт · местное UTC+4 · Саратов» — подпись пояса по режиму времени.
    private func dateLine(_ date: Date) -> String {
        let zone = TimeDisplay.zone(for: timeZone)
        let full = DayBoundaries.fullDate(date, in: zone)
        let weekday = DayBoundaries.weekdayShort(date, in: zone)
        var parts = ["\(full), \(weekday)"]
        if let note = TimeDisplay.zoneNote(at: timeZone) {
            parts.append(note)
        }
        parts.append(cityLabel)
        return parts.joined(separator: " · ")
    }

    /// Подпись, когда даты ещё нет: «МСК · Саратов» или «местное UTC+4 · Саратов».
    private var headerTimeNote: String {
        guard let note = TimeDisplay.zoneNote(at: timeZone) else { return cityLabel }
        return "\(note) · \(cityLabel)"
    }

    // MARK: Times

    /// Времена — две равные колонки в одной тихой карточке.
    private var timesGroup: some View {
        Panel(padding: Theme.Space.m) {
            HStack(alignment: .top, spacing: 0) {
                timeColumn(
                    title: "Прибытие",
                    planned: station?.arrival,
                    actual: stationRuntime?.arrival
                )
                .frame(maxWidth: .infinity, alignment: .leading)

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
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, Theme.Space.m)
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
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)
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
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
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

    /// Без отдельной строки-лейбла: счётчик висит в углу поля и только при непустой заметке.
    private var noteSection: some View {
        StationNoteField(text: $note)
            .overlay(alignment: .bottomTrailing) {
                if !note.isEmpty {
                    Text("\(note.count)/\(StationSheetMetrics.noteLimit)")
                        .font(Theme.Typo.data)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .padding(.trailing, Theme.Space.s)
                        .padding(.bottom, Theme.Space.xs)
                        .allowsHitTesting(false)
                }
            }
            .onChangeCompat(of: note) { newValue in
                if newValue.count > StationSheetMetrics.noteLimit {
                    note = String(newValue.prefix(StationSheetMetrics.noteLimit))
                }
            }
    }

    // MARK: Reminder

    /// Тумблер напоминания стоит сразу после платформы, под волосяной линией.
    private var reminderSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Rectangle()
                .fill(Theme.Color.borderSubtle)
                .frame(height: Theme.Metric.hairline)
                .accessibilityHidden(true)

            reminderRow
        }
    }

    private var reminderRow: some View {
        Toggle(isOn: $remind) {
            Text("Напомнить на этой станции")
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textPrimary)
        }
        .tint(Theme.Color.accent)
        .padding(.horizontal, Theme.Space.xs)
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
        TimeDisplay.clock(date, at: timeZone)
    }

    private func save() {
        let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
        let savedNote = trimmed.isEmpty ? nil : trimmed
        onSave(savedNote, platform)
        // Пишем в рейс (существующее поведение) и в память станции: следующая
        // поездка через эту станцию получит платформу и заметку сама.
        if let station {
            stationMemory.setNote(savedNote, for: station.name)
            stationMemory.setPlatform(platform, for: station.name)
        }
        dismiss()
    }
}

// MARK: - Note field

/// Заметка: утопленное поле r12, минимум 64, без плейсхолдера.
private struct StationNoteField: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
        return TextEditor(text: $text)
            .focused($isFocused)
            .font(Theme.Typo.body)
            .foregroundStyle(Theme.Color.textPrimary)
            .tint(Theme.Color.accent)
            .scrollContentBackground(.hidden)
            .background(Color.clear)
            .padding(.horizontal, StationSheetMetrics.editorInset)
            .padding(.vertical, StationSheetMetrics.editorTopInset)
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
