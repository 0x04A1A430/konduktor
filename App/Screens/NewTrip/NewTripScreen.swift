import SwiftUI
import UIKit
import Core

// MARK: - Draft model

struct DraftStation: Identifiable {
    let id: UUID
    var name: String
    var arrival: Date
    var departure: Date
    var timeZoneID: String

    init(
        id: UUID = UUID(),
        name: String = "",
        arrival: Date,
        departure: Date,
        timeZoneID: String = "Europe/Moscow"
    ) {
        self.id = id
        self.name = name
        self.arrival = arrival
        self.departure = departure
        self.timeZoneID = timeZoneID
    }
}

// MARK: - Metrics

private enum NewTripMetrics {
    static let border: CGFloat = 1
    static let fieldMinHeight: CGFloat = 52
    static let rowMinHeight: CGFloat = 64
    static let footerFade: CGFloat = 40
    static let animation: Double = 0.2
}

// MARK: - NewTripScreen

/// Полноэкранное создание рейса: номер, дата, станции.
struct NewTripScreen: View {
    let now: Date
    let onStart: (Trip) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var trainNumber: String = ""
    @State private var date: Date
    @State private var stations: [DraftStation]
    @State private var editMode: EditMode = .inactive
    @State private var touched: Set<UUID> = []

    @FocusState private var focusedStation: UUID?
    @FocusState private var trainFieldFocused: Bool

    init(now: Date, onStart: @escaping (Trip) -> Void) {
        self.now = now
        self.onStart = onStart
        let base = NewTripScreen.roundedTime(now)
        _date = State(initialValue: Calendar.current.startOfDay(for: now))
        _stations = State(initialValue: NewTripScreen.initialStations(base: base))
    }

    /// Точка входа из стора: базовая дата берётся из `store.now`.
    init(store: TripStore, onStart: @escaping (Trip) -> Void) {
        self.init(now: store.now, onStart: onStart)
    }

    // MARK: Body

    var body: some View {
        VStack(spacing: 0) {
            topBar
            content
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .screenBackground()
        .sheetBackground()
    }

    private var topBar: some View {
        HStack {
            Button("Отмена") {
                dismiss()
            }
            .font(Theme.Typo.headline)
            .foregroundStyle(Theme.Color.accent)
            .buttonStyle(.plain)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .overlay {
            Text("Новый рейс")
                .font(Theme.Typo.headline)
                .foregroundStyle(Theme.Color.textPrimary)
        }
        .padding(.horizontal, Theme.Space.screen)
        .padding(.vertical, Theme.Space.s)
    }

    private var content: some View {
        List {
            trainNumberRow
            dateRow
            routeRow
            stationsHeaderRow

            ForEach(stations.indices, id: \.self) { index in
                stationRow(index)
            }
            .onDelete { offsets in
                stations.remove(atOffsets: offsets)
            }
            .onMove { from, to in
                stations.move(fromOffsets: from, toOffset: to)
            }

            addStationRow
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollDismissesKeyboard(.interactively)
        .environment(\.editMode, $editMode)
        .onChangeCompat(of: focusedStation) { newValue in
            if let newValue {
                touched.insert(newValue)
            }
        }
    }

    // MARK: Rows

    private var trainNumberRow: some View {
        fieldRow("Номер поезда") {
            TextField("016А", text: $trainNumber)
                .focused($trainFieldFocused)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .submitLabel(.done)
        }
    }

    private var dateRow: some View {
        fieldRow("Дата отправления") {
            DatePicker("", selection: $date, displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.compact)
                .environment(\.locale, Locale(identifier: "ru_RU"))
        }
    }

    private var routeRow: some View {
        fieldRow("Маршрут") {
            Text(routeText)
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(2)
        }
    }

    private var stationsHeaderRow: some View {
        HStack {
            Text("Станции")
                .font(Theme.Typo.caption)
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(Theme.Color.textTertiary)

            Spacer(minLength: 0)

            Button(editMode == .active ? "Готово" : "Правка") {
                withAnimation(.easeOut(duration: NewTripMetrics.animation)) {
                    editMode = editMode == .active ? .inactive : .active
                }
            }
            .font(Theme.Typo.footnote.weight(.semibold))
            .foregroundStyle(Theme.Color.accent)
            .buttonStyle(.plain)
        }
        .padding(.top, Theme.Space.xxl)
        .padding(.bottom, Theme.Space.s)
        .listRowInsets(EdgeInsets(top: 0, leading: Theme.Space.screen, bottom: 0, trailing: Theme.Space.screen))
        .listRowSeparator(.hidden)
    }

    private func stationRow(_ index: Int) -> some View {
        DraftStationRow(
            station: $stations[index],
            isFirst: index == 0,
            isLast: index == stations.count - 1,
            showsIssue: showsIssue(index),
            cityLabel: cityName(stations[index].timeZoneID),
            zoneLabel: zoneLabel(stations[index].timeZoneID, at: stations[index].departure),
            focus: $focusedStation
        )
        .listRowInsets(EdgeInsets(top: 0, leading: Theme.Space.screen, bottom: 0, trailing: Theme.Space.screen))
        .listRowSeparator(.hidden)
        .listRowBackground(
            StationRowShape(isFirst: index == 0, isLast: index == stations.count - 1)
                .fill(Theme.Color.surface)
        )
    }

    private var addStationRow: some View {
        Button {
            addStation()
        } label: {
            Label("Добавить станцию", systemImage: "plus")
        }
        .buttonStyle(GhostButton())
        .padding(.top, Theme.Space.s)
        .padding(.bottom, Theme.Space.l)
        .listRowInsets(EdgeInsets(top: 0, leading: Theme.Space.screen, bottom: 0, trailing: Theme.Space.screen))
        .listRowSeparator(.hidden)
    }

    // MARK: Footer

    private var footer: some View {
        Button("Начать рейс") {
            submit()
        }
        .buttonStyle(PrimaryButton())
        .disabled(!canSubmit)
        .padding(.horizontal, Theme.Space.screen)
        .padding(.top, Theme.Space.m)
        .padding(.bottom, Theme.Space.s)
        .background(alignment: .bottom) {
            LinearGradient(
                colors: [Theme.Color.bgBottom.opacity(0), Theme.Color.bgBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: NewTripMetrics.footerFade)
            .allowsHitTesting(false)
        }
    }

    // MARK: Field chrome

    private func fieldRow<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
        return VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(title)
                .font(Theme.Typo.caption)
                .textCase(.uppercase)
                .tracking(0.8)
                .foregroundStyle(Theme.Color.textTertiary)

            content()
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .tint(Theme.Color.accent)
                .padding(.horizontal, Theme.Space.l)
                .frame(maxWidth: .infinity, minHeight: NewTripMetrics.fieldMinHeight, alignment: .leading)
                .background(shape.fill(Theme.Color.surface2))
                .overlay(shape.strokeBorder(Theme.Color.stroke, lineWidth: NewTripMetrics.border))
        }
        .listRowInsets(EdgeInsets(top: Theme.Space.s, leading: Theme.Space.screen, bottom: Theme.Space.s, trailing: Theme.Space.screen))
        .listRowSeparator(.hidden)
    }

    // MARK: Derived

    private var trimmedNames: [String] {
        stations.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private var routeText: String {
        let names = trimmedNames.filter { !$0.isEmpty }
        guard let first = names.first, let last = names.last else { return "Заполнится по станциям" }
        if first == last { return first }
        return "\(first) → \(last)"
    }

    private var canSubmit: Bool {
        guard stations.count >= 2 else { return false }
        guard !trainNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        if trimmedNames.contains(where: { $0.isEmpty }) { return false }
        for index in stations.indices where timeIsInvalid(index) {
            return false
        }
        return true
    }

    private func timeIsInvalid(_ index: Int) -> Bool {
        guard index > 0 else { return false }
        return stations[index].arrival < stations[index - 1].departure
    }

    private func showsIssue(_ index: Int) -> Bool {
        guard touched.contains(stations[index].id) else { return false }
        if trimmedNames[index].isEmpty { return true }
        return timeIsInvalid(index)
    }

    // MARK: Actions

    private func addStation() {
        let timeZoneID = stations.first?.timeZoneID ?? "Europe/Moscow"
        let base = stations.last?.departure ?? NewTripScreen.roundedTime(now)
        let arrival = base.addingTimeInterval(30 * 60)
        let departure = arrival.addingTimeInterval(2 * 60)
        stations.append(
            DraftStation(name: "", arrival: arrival, departure: departure, timeZoneID: timeZoneID)
        )
    }

    private func submit() {
        guard canSubmit else { return }
        focusedStation = nil
        trainFieldFocused = false
        Haptics.impact()
        onStart(makeTrip())
        dismiss()
    }

    // MARK: Build

    private func makeTrip() -> Trip {
        let calendar = Calendar.current
        var previous = calendar.startOfDay(for: date)
        var built: [Station] = []

        for (index, draft) in stations.enumerated() {
            var arrival = combine(date, draft.arrival)
            var departure = combine(date, draft.departure)

            if index > 0, arrival < previous {
                arrival = calendar.date(byAdding: .day, value: 1, to: arrival) ?? arrival
            }
            if index > 0, departure < previous {
                departure = calendar.date(byAdding: .day, value: 1, to: departure) ?? departure
            }
            if departure < arrival {
                departure = arrival
            }
            previous = departure

            let isFirst = index == 0
            let isLast = index == stations.count - 1
            built.append(
                Station(
                    id: draft.id,
                    name: draft.name.trimmingCharacters(in: .whitespacesAndNewlines),
                    timeZoneID: draft.timeZoneID,
                    arrival: isFirst ? nil : arrival,
                    departure: isLast ? nil : departure,
                    platform: .unknown,
                    note: nil,
                    isTechnical: false
                )
            )
        }

        let startDate = built.first?.departure
            ?? built.first?.arrival
            ?? calendar.startOfDay(for: date)

        return Trip(
            trainNumber: trainNumber.trimmingCharacters(in: .whitespacesAndNewlines),
            startDate: startDate,
            stations: built
        )
    }

    private func combine(_ day: Date, _ time: Date) -> Date {
        let calendar = Calendar.current
        let dayParts = calendar.dateComponents([.year, .month, .day], from: day)
        let timeParts = calendar.dateComponents([.hour, .minute], from: time)
        var parts = DateComponents()
        parts.year = dayParts.year
        parts.month = dayParts.month
        parts.day = dayParts.day
        parts.hour = timeParts.hour
        parts.minute = timeParts.minute
        return calendar.date(from: parts) ?? day
    }

    // MARK: Formatting

    private func cityName(_ timeZoneID: String) -> String {
        switch timeZoneID {
        case "Europe/Moscow": return "Москва"
        case "Europe/Saratov": return "Саратов"
        case "Asia/Yekaterinburg": return "Екатеринбург"
        default: return timeZoneID.split(separator: "/").last.map(String.init) ?? timeZoneID
        }
    }

    private func zoneLabel(_ timeZoneID: String, at date: Date) -> String {
        let timeZone = TimeZone(identifier: timeZoneID) ?? TimeZone.current
        let seconds = timeZone.secondsFromGMT(for: date)
        let hours = seconds / 3600
        let minutes = abs(seconds % 3600) / 60
        let sign = hours >= 0 ? "+" : "−"
        if minutes == 0 {
            return "UTC\(sign)\(abs(hours))"
        }
        return "UTC\(sign)\(abs(hours)):\(String(format: "%02d", minutes))"
    }

    // MARK: Defaults

    private static func initialStations(base: Date) -> [DraftStation] {
        let firstArrival = base.addingTimeInterval(40 * 60)
        let firstDeparture = firstArrival.addingTimeInterval(2 * 60)
        return [
            DraftStation(name: "", arrival: base, departure: base),
            DraftStation(name: "", arrival: firstArrival, departure: firstDeparture),
        ]
    }

    private static func roundedTime(_ date: Date) -> Date {
        let calendar = Calendar.current
        var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let minute = parts.minute ?? 0
        parts.minute = minute + (5 - minute % 5) % 5
        parts.second = 0
        return calendar.date(from: parts) ?? date
    }
}

// MARK: - Row

private struct DraftStationRow: View {
    @Binding var station: DraftStation

    let isFirst: Bool
    let isLast: Bool
    let showsIssue: Bool
    let cityLabel: String
    let zoneLabel: String
    let focus: FocusState<UUID?>.Binding

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.Space.m) {
                HStack(spacing: Theme.Space.m) {
                    TextField("Название станции", text: $station.name)
                        .font(Theme.Typo.body)
                        .foregroundStyle(Theme.Color.textPrimary)
                        .tint(Theme.Color.accent)
                        .focused(focus, equals: station.id)

                    Chip(text: "\(cityLabel) \(zoneLabel)")
                }

                HStack(alignment: .bottom, spacing: Theme.Space.l) {
                    timeSlot("Прибытие", date: $station.arrival, available: !isFirst)
                    timeSlot("Отправление", date: $station.departure, available: !isLast)
                }

                if showsIssue {
                    Text("Укажи название и время")
                        .font(Theme.Typo.footnote)
                        .foregroundStyle(Theme.Color.late)
                }
            }
            .frame(maxWidth: .infinity, minHeight: NewTripMetrics.rowMinHeight, alignment: .leading)
            .padding(Theme.Space.l)
            .overlay {
                RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
                    .strokeBorder(Theme.Color.late, lineWidth: NewTripMetrics.border)
                    .padding(3)
                    .opacity(showsIssue ? 1 : 0)
                    .allowsHitTesting(false)
            }

            if !isLast {
                Rectangle()
                    .fill(Theme.Color.separator)
                    .frame(height: NewTripMetrics.border)
                    .padding(.leading, Theme.Space.l)
            }
        }
    }

    private func timeSlot(_ title: String, date: Binding<Date>, available: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(Theme.Typo.caption)
                .textCase(.uppercase)
                .tracking(0.6)
                .foregroundStyle(Theme.Color.textTertiary)

            if available {
                DatePicker("", selection: date, displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .environment(\.locale, Locale(identifier: "ru_RU"))
            } else {
                Text("—")
                    .font(Theme.Typo.subhead)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .frame(height: 32, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Row background

private struct StationRowShape: Shape {
    let isFirst: Bool
    let isLast: Bool

    func path(in rect: CGRect) -> Path {
        let radius = Theme.Radius.card
        var corners: UIRectCorner = []
        if isFirst {
            corners.insert(.topLeft)
            corners.insert(.topRight)
        }
        if isLast {
            corners.insert(.bottomLeft)
            corners.insert(.bottomRight)
        }
        let path = UIBezierPath(
            roundedRect: rect,
            byRoundingCorners: corners,
            cornerRadii: CGSize(width: radius, height: radius)
        )
        return Path(path.cgPath)
    }
}
