import SwiftUI
import Core

// MARK: - Metrics

private enum StationSheetMetrics {
    static let titleFont = Font.system(size: 28, weight: .semibold)
    static let timeFont = Font.system(size: 28, weight: .semibold).monospacedDigit()
    static let segmentHeight: CGFloat = 44
    static let segmentInset: CGFloat = 4
    static let thumbRadius: CGFloat = 10
    static let border: CGFloat = 1
    static let noteLimit = 280
    static let animation: Double = 0.22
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
            VStack(alignment: .leading, spacing: Theme.Space.xl) {
                header
                timeCards
                platformSection
                noteSection
                reminderToggle
                Button("Готово") {
                    save()
                }
                .buttonStyle(PrimaryButton())
                .padding(.top, Theme.Space.s)
            }
            .padding(Theme.Space.screen)
            .padding(.bottom, Theme.Space.xxl)
        }
        .scrollIndicators(.hidden)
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
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Times

    private var timeCards: some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            timeCard(
                title: "Прибытие",
                planned: station?.arrival,
                actual: stationRuntime?.arrival
            )
            timeCard(
                title: "Отправление",
                planned: station?.departure,
                actual: stationRuntime?.departure
            )
        }
    }

    private func timeCard(title: String, planned: Date?, actual: Date?) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
        let showShift = isDelayed && actual != nil && planned != actual

        return VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(title)
                .font(Theme.Typo.caption)
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(Theme.Color.textTertiary)
                .lineLimit(1)

            if let actual {
                if showShift, let planned {
                    Text(clock(planned))
                        .font(StationSheetMetrics.timeFont)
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
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Space.l)
        .background(shape.fill(Theme.Color.surface2))
        .overlay(shape.strokeBorder(Theme.Color.stroke, lineWidth: StationSheetMetrics.border))
    }

    // MARK: Platform

    private var platformSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Сторона платформы")
                .sectionHeader()

            platformControl
        }
    }

    @ViewBuilder
    private var platformControl: some View {
        if #available(iOS 26.0, *) {
            Picker("Сторона платформы", selection: $platform) {
                ForEach(platformOptions, id: \.self) { side in
                    Text(title(for: side)).tag(side)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        } else {
            legacyPlatformPicker
        }
    }

    private var legacyPlatformPicker: some View {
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
                        .foregroundStyle(platform == side ? Theme.Color.onAccent : Theme.Color.textSecondary)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .frame(height: StationSheetMetrics.segmentHeight - StationSheetMetrics.segmentInset * 2)
                        .background {
                            if platform == side {
                                RoundedRectangle(cornerRadius: StationSheetMetrics.thumbRadius, style: .continuous)
                                    .fill(Theme.Color.accent)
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
                .fill(Theme.Color.surface3)
        )
    }

    // MARK: Note

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Заметка")
                    .sectionHeader()
                Spacer()
                Text("\(note.count)/\(StationSheetMetrics.noteLimit)")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .padding(.top, Theme.Space.xxl)
                    .padding(.bottom, Theme.Space.s)
            }

            StationNoteEditor(text: $note)
                .onChangeCompat(of: note) { newValue in
                    if newValue.count > StationSheetMetrics.noteLimit {
                        note = String(newValue.prefix(StationSheetMetrics.noteLimit))
                    }
                }
        }
    }

    // MARK: Reminder

    private var reminderToggle: some View {
        Toggle(isOn: $remind) {
            Text("Напомнить на этой станции")
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textPrimary)
        }
        .tint(Theme.Color.accent)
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
