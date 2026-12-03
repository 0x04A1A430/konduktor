import SwiftUI
import Core

// MARK: - Metrics

private enum StationSheetMetrics {
    /// Название станции — h2: 20 / w600.
    static let titleFont = Theme.Typo.title1
    /// Фактическое время — 26 / w700, табличные цифры.
    static let timeFont = Theme.Typo.largeTitle.monospacedDigit()
    /// Плановое время, когда оно перечёркнуто задержкой.
    static let plannedFont = Theme.Typo.data
    /// Трек сегментов: 36 pt, выбранный сегмент 32 pt.
    static let segmentHeight: CGFloat = 36
    static let segmentInset: CGFloat = 2
    static let border: CGFloat = 1
    static let dividerWidth: CGFloat = 1
    static let noteLimit = 280
    static let noteMinHeight: CGFloat = 100
    static let notePadding: CGFloat = 10
    static let editorInset: CGFloat = 5
    static let editorTopInset: CGFloat = 6
    static let animation: Double = 0.2
    static let focusAnimation: Double = 0.15
}

// MARK: - StationSheet

/// Лист станции: время прибытия/отправления, сторона платформы, заметка.
struct StationSheet: View {
    let runtime: TripRuntime
    let stationIndex: Int
    let onSave: (String?, PlatformSide) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var note: String
    @State private var platform: PlatformSide
    @State private var remind: Bool = false

    @Namespace private var platformNamespace

    init(
        runtime: TripRuntime,
        stationIndex: Int,
        onSave: @escaping (String?, PlatformSide) -> Void
    ) {
        self.runtime = runtime
        self.stationIndex = stationIndex
        self.onSave = onSave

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
        self.init(runtime: runtime, stationIndex: index) { newNote, newPlatform in
            store.updateStation(id: stationID, note: newNote, platform: newPlatform)
        }
    }

    private static func makeRuntime(store: TripStore) -> TripRuntime {
        let trip = store.trip ?? Trip(trainNumber: "", startDate: store.now, stations: [])
        return TripEngine.evaluate(trip: trip, now: store.now, delay: nil)
    }

    // MARK: Body

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header

                Rule(height: Theme.Metric.hairline)
                    .padding(.top, Theme.Space.l)

                timesGroup

                sectionRule

                platformSection

                sectionRule

                noteSection

                sectionRule

                reminderRow

                Button("Готово") {
                    save()
                }
                .buttonStyle(PrimaryButton())
                .padding(.top, Theme.Space.l)
            }
            .padding(.horizontal, Theme.Space.screen)
            .padding(.top, Theme.Space.l)
            .padding(.bottom, Theme.Space.xxl)
        }
        .scrollIndicators(.hidden)
        .background(Theme.Color.sheet.ignoresSafeArea())
        .presentationDetents([.medium, .large])
        .sheetBackground()
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(station?.name ?? "Станция")
                .font(StationSheetMetrics.titleFont)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(2)
                .minimumScaleFactor(0.8)

            Text("Время местное, \(zoneLabel) · \(cityLabel)")
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Разделитель между смысловыми группами листа: 1 pt line, полная ширина.
    private var sectionRule: some View {
        Rule(height: Theme.Metric.hairline)
            .padding(.vertical, Theme.Space.m)
    }

    // MARK: Times

    /// Времена — две равные колонки, между ними линия 1 pt: без плашек и карточек.
    private var timesGroup: some View {
        HStack(alignment: .top, spacing: 0) {
            timeColumn(
                title: "Прибытие",
                planned: station?.arrival,
                actual: stationRuntime?.arrival
            )

            Rectangle()
                .fill(Theme.Color.divider)
                .frame(width: StationSheetMetrics.dividerWidth)
                .padding(.vertical, Theme.Space.xs)
                .accessibilityHidden(true)

            timeColumn(
                title: "Отправление",
                planned: station?.departure,
                actual: stationRuntime?.departure
            )
        }
    }

    private func timeColumn(title: String, planned: Date?, actual: Date?) -> some View {
        let showShift = isDelayed && actual != nil && planned != actual

        return VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(LocalizedStringKey(title))
                .font(Theme.Typo.caption)
                .textCase(.uppercase)
                .tracking(Theme.Metric.captionTracking)
                .foregroundStyle(Theme.Color.textTertiary)
                .lineLimit(1)

            if let actual {
                if showShift, let planned {
                    Text(clock(planned))
                        .font(StationSheetMetrics.plannedFont)
                        .foregroundStyle(Theme.Color.textTertiary)
                        .strikethrough(true, color: Theme.Color.textTertiary)
                        .lineLimit(1)

                    Text(clock(actual))
                        .font(StationSheetMetrics.timeFont)
                        .foregroundStyle(Theme.Color.late)
                        .lineLimit(1)
                } else {
                    Text(clock(actual))
                        .font(StationSheetMetrics.timeFont)
                        .foregroundStyle(Theme.Color.textPrimary)
                        .lineLimit(1)
                }
            } else {
                Text("—")
                    .font(StationSheetMetrics.timeFont)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Space.m)
    }

    // MARK: Platform

    private var platformSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            SectionLabel("Сторона платформы")

            platformControl
        }
    }

    /// Трек inset r8 h36, выбранный сегмент — raised с линией 1 pt.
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
            RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
                .fill(Theme.Color.inset)
        )
    }

    private var platformThumb: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
        return shape
            .fill(Theme.Color.raised)
            .overlay(shape.strokeBorder(Theme.Color.line, lineWidth: 1))
    }

    // MARK: Note

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            SectionLabel("Заметка", value: "\(note.count)/\(StationSheetMetrics.noteLimit)")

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
        .frame(minHeight: Theme.Metric.routeRowHeight)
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

/// Заметка: плоский утопленный блок, радиус 8, минимум 100, плейсхолдер капшеном.
private struct StationNoteField: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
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
                isFocused ? Theme.Color.accent : Theme.Color.line,
                lineWidth: StationSheetMetrics.border
            )
        )
        .animation(.easeOut(duration: StationSheetMetrics.focusAnimation), value: isFocused)
    }
}
