import Core
import Foundation
import SwiftUI

// MARK: - Metrics

private enum NTMetrics {
    /// Поле формы: 40, а не 44 — форма должна читаться целиком.
    static let fieldHeight: CGFloat = 40
    /// Подпись поля 11 над рамкой.
    static let labelSpacing: CGFloat = 4
    static let fieldPadding: CGFloat = 12
    /// Строка подсказки и строки списка.
    static let rowHeight: CGFloat = 40
    /// Строка графика — плотнее подсказок.
    static let scheduleRowHeight: CGFloat = 36
    /// Блоки формы между собой.
    static let blockSpacing: CGFloat = 12
    /// Поле шторки.
    static let screenPadding: CGFloat = 14
    static let panelRadius: CGFloat = 12
    /// Отступ выпадающего списка от верха поля (40 + 2).
    static let overlayGap: CGFloat = 42
    static let stationLimit = 24
    static let trainLimit = 24
    /// Прокручиваемая высота выпадающего списка (5 строк).
    static let suggestionListHeight: CGFloat = rowHeight * 5
    static let pinnedLimit = 4
    static let routeTrainCap = 200
    /// Колонка номера поезда в живой строке РЖД.
    static let liveNumberColumn: CGFloat = 44
    /// Скелет загрузки: полоска вместо текста, без анимации.
    static let skeletonBar: CGFloat = 14
    static let skeletonRadius: CGFloat = 4
    /// Пауза перед сетевым поиском РЖД.
    static let searchDebounce: UInt64 = 400_000_000
}

// MARK: - RZD state

/// Живой график РЖД: `idle` → `loading` → `loaded` / `failed`.
private enum RZDState {
    case idle
    case loading
    case loaded(RZDTimetable)
    case failed(String)
}

/// Ключ поиска: смена любого поля отменяет предыдущий запрос.
private struct RZDQuery: Equatable {
    let enabled: Bool
    let from: String
    let to: String
    /// Год × 10000 + месяц × 100 + день выбранной даты.
    let day: Int
    /// Ручной повтор — тот же маршрут, новый запрос.
    let attempt: Int
}

// MARK: - Screen

/// Новый рейс: Откуда → Куда → Поезд → Дата отправления.
///
/// Время берётся только из графика (`TripBuilder.makeTrip(template:departureDay:)`),
/// ручного выбора времени нет. Поиск станций и поездов идёт по офлайн-каталогу
/// (`ScheduleCatalog`, `StationCatalog`) с подсказками с первого символа.
@MainActor
struct NewTripScreen: View {
    let now: Date
    let onStart: (Trip) -> Void

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var pinnedRoutes: PinnedRoutesStore

    @State private var fromStation: String?
    @State private var toStation: String?
    @State private var fromQuery: String = ""
    @State private var toQuery: String = ""
    @State private var trainQuery: String = ""
    @State private var selectedTemplate: ScheduleTemplate?
    @State private var departureDay: Date

    // Живой график РЖД.
    @State private var rzdState: RZDState = .idle
    @State private var rzdFallback = false
    @State private var rzdTripError: String?
    @State private var rzdAttempt = 0

    @FocusState private var focus: Field?

    private enum Field: Hashable {
        case from
        case to
        case train
    }

    init(now: Date, onStart: @escaping (Trip) -> Void) {
        self.now = now
        self.onStart = onStart
        _departureDay = State(initialValue: Calendar.current.startOfDay(for: now))
    }

    // MARK: Body

    var body: some View {
        let query = rzdQuery

        return VStack(spacing: 0) {
            header

            ScrollView {
                VStack(alignment: .leading, spacing: NTMetrics.blockSpacing) {
                    if isDraftEmpty {
                        pinnedSection
                    }
                    fieldsBlock
                    if hasRoute {
                        trainResultsBlock
                    }
                    if let template = selectedTemplate {
                        schedulePreview(template)
                    }
                }
                .padding(NTMetrics.screenPadding)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .background(Theme.Color.bg.ignoresSafeArea())
        .safeAreaInset(edge: .bottom, spacing: 0) {
            footer
        }
        .onChangeCompat(of: fromQuery) { _ in reconcileStations() }
        .onChangeCompat(of: toQuery) { _ in reconcileStations() }
        .onChangeCompat(of: trainQuery) { value in
            if let selected = selectedTemplate, value != selected.trainNumber {
                selectedTemplate = nil
            }
        }
        // Один запрос на ключ: смена откуда/куда/даты отменяет предыдущий.
        .task(id: query) {
            await runRZDSearch(query)
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 0) {
            Button {
                dismiss()
            } label: {
                Text("Отмена")
                    .font(Theme.Typo.button)
                    .foregroundStyle(Theme.Color.primary)
                    .frame(height: NTMetrics.fieldHeight)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Отмена"))

            Spacer(minLength: 0)
        }
        .frame(minHeight: NTMetrics.fieldHeight)
        .overlay {
            Text("Новый рейс")
                .font(Theme.Typo.title1)
                .foregroundStyle(Theme.Color.textPrimary)
        }
        .padding(.horizontal, NTMetrics.screenPadding)
        .padding(.top, 2)
        .padding(.bottom, 6)
        .background(Theme.Color.bg)
        .overlay(alignment: .bottom) {
            Rule(color: Theme.Color.outlineVariant, height: 0.5)
        }
    }

    // MARK: Pinned

    private var pinnedSection: some View {
        let routes = Array(pinnedRoutes.routes.prefix(NTMetrics.pinnedLimit))
        return VStack(alignment: .leading, spacing: 0) {
            if !routes.isEmpty {
                SectionLabel("Закреплённые")
                    .padding(.bottom, 6)

                Panel(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(routes.indices), id: \.self) { index in
                            pinnedRow(routes[index])
                            if index < routes.count - 1 {
                                Rule(color: Theme.Color.outlineVariant, height: 0.5)
                            }
                        }
                    }
                }
            }
        }
    }

    private func pinnedRow(_ route: SavedRoute) -> some View {
        Button {
            apply(route)
        } label: {
            HStack(spacing: 8) {
                if let number = route.trainNumber, !number.isEmpty {
                    Text(verbatim: number)
                        .font(Theme.Typo.data)
                        .foregroundStyle(Theme.Color.accentText)
                }

                Text(verbatim: "\(route.from) → \(route.to)")
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, NTMetrics.fieldPadding)
            .frame(height: NTMetrics.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(role: .destructive) {
                pinnedRoutes.unpin(route)
            } label: {
                Text("Открепить")
            }
        }
    }

    // MARK: Fields

    private var fieldsBlock: some View {
        VStack(alignment: .leading, spacing: NTMetrics.blockSpacing) {
            stationField(.from, title: "Откуда")
            stationField(.to, title: "Куда")
            trainField
            dateField
        }
    }

    private func stationField(_ field: Field, title: String) -> some View {
        let query = binding(for: field)
        let isActive = focus == field

        return VStack(alignment: .leading, spacing: NTMetrics.labelSpacing) {
            fieldLabel(title)

            HStack(spacing: 8) {
                TextField(LocalizedStringKey("Станция"), text: query)
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .tint(Theme.Color.primary)
                    .focused($focus, equals: field)
                    .submitLabel(.done)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .onSubmit { focus = nil }

                if !query.wrappedValue.isEmpty {
                    clearButton {
                        query.wrappedValue = ""
                        setStation(field, nil)
                    }
                }
            }
            .padding(.horizontal, NTMetrics.fieldPadding)
            .frame(height: NTMetrics.fieldHeight)
            .background(fieldShape.fill(Theme.Color.field))
            .overlay(
                fieldShape.strokeBorder(
                    isActive ? Theme.Color.primary : Theme.Color.outlineVariant,
                    lineWidth: isActive ? 1.5 : 1
                )
            )
            .overlay(alignment: .topLeading) {
                if showsStationOverlay(field) {
                    stationOverlay(field)
                        .offset(y: NTMetrics.overlayGap)
                }
            }
        }
        .zIndex(isActive ? 2 : 0)
    }

    private var trainField: some View {
        let isActive = focus == .train

        return VStack(alignment: .leading, spacing: NTMetrics.labelSpacing) {
            fieldLabel("Поезд")

            HStack(spacing: 8) {
                TextField(LocalizedStringKey("Номер поезда"), text: $trainQuery)
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .tint(Theme.Color.primary)
                    .focused($focus, equals: .train)
                    .submitLabel(.done)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .onSubmit { focus = nil }

                if !trainQuery.isEmpty {
                    clearButton {
                        trainQuery = ""
                        selectedTemplate = nil
                    }
                }
            }
            .padding(.horizontal, NTMetrics.fieldPadding)
            .frame(height: NTMetrics.fieldHeight)
            .background(fieldShape.fill(Theme.Color.field))
            .overlay(
                fieldShape.strokeBorder(
                    isActive ? Theme.Color.primary : Theme.Color.outlineVariant,
                    lineWidth: isActive ? 1.5 : 1
                )
            )
            .overlay(alignment: .topLeading) {
                if showsTrainOverlay {
                    trainOverlay
                        .offset(y: NTMetrics.overlayGap)
                }
            }
        }
        .zIndex(isActive ? 2 : 0)
    }

    private var dateField: some View {
        VStack(alignment: .leading, spacing: NTMetrics.labelSpacing) {
            fieldLabel("Дата отправления")

            HStack(spacing: 8) {
                DatePicker(
                    "",
                    selection: $departureDay,
                    displayedComponents: .date
                )
                .labelsHidden()
                .datePickerStyle(.compact)
                .font(Theme.Typo.body)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, NTMetrics.fieldPadding)
            .frame(height: NTMetrics.fieldHeight)
            .background(fieldShape.fill(Theme.Color.field))
            .overlay(
                fieldShape.strokeBorder(Theme.Color.outlineVariant, lineWidth: 1)
            )
        }
    }

    private func fieldLabel(_ title: String) -> some View {
        Text(LocalizedStringKey(title))
            .font(Theme.Typo.caption)
            .foregroundStyle(Theme.Color.textSecondary)
    }

    private func clearButton(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 16))
                .foregroundStyle(Theme.Color.textTertiary)
                .frame(width: 24, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text("Очистить"))
    }

    private var fieldShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: NTMetrics.panelRadius, style: .continuous)
    }

    // MARK: Station suggestions

    /// Подсказки появляются с первого символа и не висят на выбранной станции.
    private func showsStationOverlay(_ field: Field) -> Bool {
        guard focus == field, !isStationChosen(field) else { return false }

        let query = trimmed(field == .from ? fromQuery : toQuery)
        if !query.isEmpty { return true }
        return field == .to && fromStation != nil
    }

    private func isStationChosen(_ field: Field) -> Bool {
        let station = field == .from ? fromStation : toStation
        guard let station else { return false }
        let query = field == .from ? fromQuery : toQuery
        return folded(station) == folded(query)
    }

    private func stationOverlay(_ field: Field) -> some View {
        let items = stationSuggestions(field)
        let shape = RoundedRectangle(cornerRadius: NTMetrics.panelRadius, style: .continuous)

        return ScrollView(.vertical, showsIndicators: true) {
            VStack(spacing: 0) {
            if items.isEmpty {
                emptyRow
            } else {
                ForEach(Array(items.indices), id: \.self) { index in
                    Button {
                        pickStation(field, items[index])
                    } label: {
                        Text(verbatim: items[index])
                            .font(Theme.Typo.body)
                            .foregroundStyle(Theme.Color.textPrimary)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, NTMetrics.fieldPadding)
                            .frame(height: NTMetrics.rowHeight)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if index < items.count - 1 {
                        Rule(color: Theme.Color.outlineVariant, height: 0.5)
                    }
                }
            }
            }
        }
        .frame(maxHeight: NTMetrics.suggestionListHeight)
        .scrollIndicators(.visible)
        .background(shape.fill(Theme.Color.elevated))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Color.outlineVariant, lineWidth: 1))
        .shadow(color: Theme.Color.shadowSoft, radius: 12, x: 0, y: 4)
    }

    private func stationSuggestions(_ field: Field) -> [String] {
        let query = trimmed(field == .from ? fromQuery : toQuery)

        if !query.isEmpty {
            return StationCatalog.suggest(query, limit: NTMetrics.stationLimit).map(\.name)
        }

        if field == .to, let from = fromStation {
            return destinations(from: from)
        }

        return []
    }

    /// Куда реально ходят поезда из выбранной станции: конечные остановки,
    /// по алфавиту, первые 8 — поле «Куда» никогда не остаётся пустым.
    private func destinations(from station: String) -> [String] {
        let trains = ScheduleCatalog.trains(from: station, limit: NTMetrics.routeTrainCap)
        var names: [String] = []
        var seen = Set<String>()

        for template in trains {
            guard let last = template.stops.last else { continue }
            let key = folded(last.name)
            guard key != folded(station), seen.insert(key).inserted else { continue }
            names.append(last.name)
        }

        return Array(
            names.sorted { folded($0) < folded($1) }.prefix(NTMetrics.stationLimit)
        )
    }

    // MARK: Train suggestions

    private var showsTrainOverlay: Bool {
        focus == .train && !hasRoute && !trimmed(trainQuery).isEmpty
    }

    private var trainOverlay: some View {
        let items = ScheduleCatalog.suggestTrains(trainQuery, limit: NTMetrics.trainLimit)
        let shape = RoundedRectangle(cornerRadius: NTMetrics.panelRadius, style: .continuous)

        return ScrollView(.vertical, showsIndicators: true) {
            VStack(spacing: 0) {
                if items.isEmpty {
                    emptyRow
                } else {
                    ForEach(Array(items.indices), id: \.self) { index in
                        trainRow(items[index], selected: selectedTemplate == items[index]) {
                            pickTrain(items[index])
                        }
                        if index < items.count - 1 {
                            Rule(color: Theme.Color.outlineVariant, height: 0.5)
                        }
                    }
                }
            }
        }
        .frame(maxHeight: NTMetrics.suggestionListHeight)
        .scrollIndicators(.visible)
        .background(shape.fill(Theme.Color.elevated))
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Color.outlineVariant, lineWidth: 1))
        .shadow(color: Theme.Color.shadowSoft, radius: 12, x: 0, y: 4)
    }

    /// «Поезда»: живой график РЖД, когда источник включён, иначе офлайн-список.
    private var trainResultsBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            if rzdEnabled {
                rzdHeader
                    .padding(.bottom, 6)

                rzdBody
            } else {
                SectionLabel("Поезда")
                    .padding(.bottom, 6)

                offlinePanel
            }
        }
    }

    private func trainRow(
        _ template: ScheduleTemplate,
        selected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(verbatim: template.trainNumber)
                    .font(Theme.Typo.data)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .frame(width: 48, alignment: .leading)

                Text(verbatim: template.routeName)
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: 6)

                Text(verbatim: departureClock(template))
                    .font(Theme.Typo.time)
                    .foregroundStyle(Theme.Color.textTertiary)
            }
            .padding(.horizontal, NTMetrics.fieldPadding)
            .frame(height: NTMetrics.rowHeight)
            .background(selected ? Theme.Color.selected : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var emptyRow: some View {
        Text("Ничего не найдено")
            .font(Theme.Typo.body)
            .foregroundStyle(Theme.Color.textSecondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, NTMetrics.fieldPadding)
            .frame(height: NTMetrics.rowHeight)
    }

    // MARK: Offline schedule

    /// Офлайн-график маршрута из бандла: строки поездов, выбор — `pickTrain`.
    @ViewBuilder
    private var offlinePanel: some View {
        let trains = visibleTrains

        if trains.isEmpty {
            Text("Для этого маршрута нет графика")
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, NTMetrics.fieldPadding)
                .frame(height: NTMetrics.rowHeight)
        } else {
            Panel(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(trains.indices), id: \.self) { index in
                        trainRow(trains[index], selected: selectedTemplate == trains[index]) {
                            pickTrain(trains[index])
                        }
                        if index < trains.count - 1 {
                            Rule(color: Theme.Color.outlineVariant, height: 0.5)
                        }
                    }
                }
            }
        }
    }

    // MARK: RZD live

    private var rzdEnabled: Bool { RZDScheduleService.isEnabled }

    /// Ключ поиска: всё, что делает запрос другим.
    private var rzdQuery: RZDQuery {
        RZDQuery(
            enabled: rzdEnabled,
            from: trimmed(fromStation ?? ""),
            to: trimmed(toStation ?? ""),
            day: rzdDayKey,
            attempt: rzdAttempt
        )
    }

    /// День выбранной даты — компоненты календаря `now`, без `Date()`.
    private var rzdDayKey: Int {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: departureDay)
        let year = parts.year ?? 0
        let month = parts.month ?? 0
        let day = parts.day ?? 0
        return year * 10_000 + month * 100 + day
    }

    /// Дата запроса в часовом поясе РЖД: тот же день, полдень-безопасная сборка.
    private var rzdSearchDate: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = RZDScheduleService.timeZone
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: departureDay)
        return calendar.date(from: parts) ?? departureDay
    }

    private var rzdHeader: some View {
        HStack(spacing: Theme.Space.s) {
            SectionLabel("Поезда · РЖД")
            Chip(text: "онлайн", tone: .accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var rzdBody: some View {
        switch rzdState {
        case .idle:
            EmptyView()
        case .loading:
            rzdSkeleton
        case .loaded(let timetable):
            rzdLoaded(timetable)
        case .failed(let reason):
            rzdFailed(reason)
        }
    }

    // MARK: RZD states

    private var rzdSkeleton: some View {
        Panel(padding: 0) {
            VStack(spacing: 0) {
                rzdSkeletonRow
                Rule(color: Theme.Color.outlineVariant, height: 0.5)
                rzdSkeletonRow
            }
        }
    }

    private var rzdSkeletonRow: some View {
        let shape = RoundedRectangle(cornerRadius: NTMetrics.skeletonRadius, style: .continuous)

        return HStack(spacing: 8) {
            shape
                .fill(Theme.Color.surfaceSubtle)
                .frame(width: NTMetrics.liveNumberColumn, height: NTMetrics.skeletonBar)

            shape
                .fill(Theme.Color.surfaceSubtle)
                .frame(height: NTMetrics.skeletonBar)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, NTMetrics.fieldPadding)
        .frame(height: NTMetrics.rowHeight)
        .accessibilityHidden(true)
    }

    private func rzdLoaded(_ timetable: RZDTimetable) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if timetable.trains.isEmpty {
                Text("РЖД не вернули поездов")
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, NTMetrics.fieldPadding)
                    .frame(height: NTMetrics.rowHeight)

                if !rzdFallback {
                    Button {
                        rzdFallback = true
                    } label: {
                        Text("Офлайн-график")
                    }
                    .buttonStyle(QuietButton())
                }
            } else {
                Panel(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(timetable.trains.indices), id: \.self) { index in
                            rzdRow(timetable.trains[index])
                            if index < timetable.trains.count - 1 {
                                Rule(color: Theme.Color.outlineVariant, height: 0.5)
                            }
                        }
                    }
                }

                if let error = rzdTripError {
                    Text(verbatim: error)
                        .font(Theme.Typo.footnote)
                        .foregroundStyle(Theme.Color.error)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                }
            }

            if timetable.offline {
                Text("из кеша · обновлено ранее")
                    .font(Theme.Typo.caption2)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .padding(.top, 6)
            }

            if rzdFallback {
                rzdOfflineFallback
            }
        }
    }

    private func rzdFailed(_ reason: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: reason)
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.error)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                rzdAttempt += 1
            } label: {
                Text("Повторить")
            }
            .buttonStyle(QuietButton())

            if rzdFallback {
                rzdOfflineFallback
            }
        }
    }

    /// Офлайн-график ниже живого блока: ошибка или ручной выбор пользователя.
    private var rzdOfflineFallback: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Показан офлайн-график")
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textTertiary)
                .padding(.top, 8)
                .padding(.bottom, 6)

            offlinePanel
        }
    }

    private func rzdRow(_ train: RZDTrain) -> some View {
        Button {
            pickRZDTrain(train)
        } label: {
            HStack(spacing: 8) {
                Text(verbatim: train.number)
                    .font(Theme.Typo.data)
                    .foregroundStyle(Theme.Color.accentText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: NTMetrics.liveNumberColumn, alignment: .leading)

                Text(verbatim: "\(rzdClock(train.time0)) → \(rzdClock(train.time1))")
                    .font(Theme.Typo.time)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)

                Spacer(minLength: 6)

                if rzdArrivesNextDay(train) {
                    Text("+1 д")
                        .font(Theme.Typo.caption)
                        .foregroundStyle(Theme.Color.textTertiary)
                }
            }
            .padding(.horizontal, NTMetrics.fieldPadding)
            .frame(height: NTMetrics.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            Text(verbatim: "\(train.number), \(rzdClock(train.time0)) → \(rzdClock(train.time1))")
        )
    }

    private func rzdClock(_ text: String) -> String {
        let value = trimmed(text)
        return value.isEmpty ? "—" : value
    }

    /// Прибытие на следующие сутки: сначала даты РЖД, иначе время через полночь.
    private func rzdArrivesNextDay(_ train: RZDTrain) -> Bool {
        let departure = trimmed(train.date0)
        let arrival = trimmed(train.date1)
        if !departure.isEmpty, !arrival.isEmpty { return departure != arrival }

        guard let dep = rzdMinutes(train.time0), let arr = rzdMinutes(train.time1) else {
            return false
        }
        return arr < dep
    }

    private func rzdMinutes(_ text: String) -> Int? {
        let parts = trimmed(text).split(separator: ":")
        guard parts.count >= 2, let hours = Int(parts[0]), let minutes = Int(parts[1]) else {
            return nil
        }
        guard (0..<24).contains(hours), (0..<60).contains(minutes) else { return nil }
        return hours * 60 + minutes
    }

    // MARK: RZD actions

    /// Дебаунс 0.4 с и один запрос на ключ: `.task(id:)` отменяет предыдущий.
    private func runRZDSearch(_ query: RZDQuery) async {
        rzdTripError = nil

        guard query.enabled, !query.from.isEmpty, !query.to.isEmpty else {
            rzdState = .idle
            rzdFallback = false
            return
        }

        rzdState = .loading
        rzdFallback = false

        do {
            try await Task.sleep(nanoseconds: NTMetrics.searchDebounce)
        } catch {
            return
        }
        guard !Task.isCancelled else { return }

        do {
            let timetable = try await RZDScheduleService.search(
                from: query.from,
                to: query.to,
                date: rzdSearchDate
            )
            guard !Task.isCancelled else { return }
            rzdState = .loaded(timetable)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            rzdState = .failed(RZDScheduleService.describe(error))
            rzdFallback = true
        }
    }

    private func pickRZDTrain(_ train: RZDTrain) {
        guard case .loaded(let timetable) = rzdState else { return }
        guard let from = fromStation, let to = toStation else { return }

        rzdTripError = nil

        guard let trip = RZDScheduleService.trip(
            from: timetable,
            train: train,
            from: from,
            to: to,
            date: rzdSearchDate
        ) else {
            rzdTripError = "Не удалось собрать рейс по этому поезду"
            return
        }

        focus = nil
        Haptics.impact()
        onStart(trip)
        dismiss()
    }

    // MARK: Schedule preview

    private func schedulePreview(_ template: ScheduleTemplate) -> some View {
        let start = TripBuilder.makeTrip(template: template, departureDay: departureDay).startDate
        let clock = TripFormat.clock(start, in: zone(for: template.stops.first))
        let stops = template.stops

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(verbatim: template.trainNumber)
                    .font(Theme.Typo.data)
                    .foregroundStyle(Theme.Color.accentText)

                Text(verbatim: template.routeName)
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.bottom, 4)

            Text("Отправление \(clock) · по графику")
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textSecondary)
                .padding(.bottom, 10)

            SectionLabel("График")
                .padding(.bottom, 6)

            Panel(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(Array(stops.indices), id: \.self) { index in
                        stopRow(stops[index], start: start)
                        if index < stops.count - 1 {
                            Rule(color: Theme.Color.outlineVariant, height: 0.5)
                        }
                    }
                }
            }
        }
    }

    private func stopRow(_ stop: ScheduleStop, start: Date) -> some View {
        let offset = stop.departureOffset ?? stop.arrivalOffset ?? 0
        let stamp = start.addingTimeInterval(TimeInterval(offset * 60))
        let time = TripFormat.clock(stamp, in: zone(for: stop))
        let isEdge = matchesStation(stop.name, station: fromStation)
            || matchesStation(stop.name, station: toStation)

        return HStack(spacing: 10) {
            Text(verbatim: time)
                .font(Theme.Typo.time)
                .foregroundStyle(isEdge ? Theme.Color.accentText : Theme.Color.textPrimary)
                .frame(width: 44, alignment: .leading)

            Text(verbatim: stop.name)
                .font(Theme.Typo.body)
                .foregroundStyle(isEdge ? Theme.Color.accentText : Theme.Color.textPrimary)
                .lineLimit(1)

            Spacer(minLength: 6)
        }
        .padding(.horizontal, NTMetrics.fieldPadding)
        .frame(height: NTMetrics.scheduleRowHeight)
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 8) {
            if showsNoSchedule {
                Text("Для этого маршрута нет графика")
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            Button {
                start()
            } label: {
                Text("Начать рейс")
            }
            .buttonStyle(PrimaryButton())
            .frame(height: Theme.Metric.buttonHeight)
            .opacity(canStart ? 1 : 0.4)
            .disabled(!canStart)
        }
        .padding(.horizontal, NTMetrics.screenPadding)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(Theme.Color.bg)
        .overlay(alignment: .top) {
            Rule(color: Theme.Color.outlineVariant, height: 0.5)
        }
    }

    // MARK: State

    private var isDraftEmpty: Bool {
        fromStation == nil
            && toStation == nil
            && selectedTemplate == nil
            && fromQuery.isEmpty
            && toQuery.isEmpty
            && trainQuery.isEmpty
    }

    private var hasRoute: Bool {
        fromStation != nil && toStation != nil
    }

    /// Поезда выбранного маршрута; закреплённые маршруты — первыми.
    private var routeTrains: [ScheduleTemplate] {
        guard let from = fromStation, let to = toStation, folded(from) != folded(to) else {
            return []
        }

        let base = ScheduleCatalog.trains(from: from, to: to, limit: NTMetrics.routeTrainCap)
        guard !base.isEmpty else { return [] }
        return SavedRoutesMatcher.order(base, pinned: pinnedRoutes.routes)
    }

    /// Список под полем «Поезд»: без запроса — первые поезда маршрута,
    /// с запросом — фильтр по номеру/маршруту/остановке.
    private var visibleTrains: [ScheduleTemplate] {
        let all = routeTrains
        guard !all.isEmpty else { return [] }

        let query = trimmed(trainQuery)
        if query.isEmpty {
            return Array(all.prefix(NTMetrics.trainLimit))
        }
        return ScheduleCatalog.suggestTrains(query, in: all, limit: NTMetrics.trainLimit)
    }

    private var showsNoSchedule: Bool {
        hasRoute && routeTrains.isEmpty
    }

    private var canStart: Bool {
        guard let template = selectedTemplate else { return false }
        guard let from = fromStation, let to = toStation else { return false }
        return serves(template, from: from, to: to)
    }

    // MARK: Actions

    private func binding(for field: Field) -> Binding<String> {
        field == .from ? $fromQuery : $toQuery
    }

    private func setStation(_ field: Field, _ value: String?) {
        if field == .from {
            fromStation = value
        } else {
            toStation = value
        }
    }

    private func pickStation(_ field: Field, _ name: String) {
        if field == .from {
            fromStation = name
            fromQuery = name
        } else {
            toStation = name
            toQuery = name
        }

        Haptics.selection()
        focus = nil
    }

    private func pickTrain(_ template: ScheduleTemplate) {
        selectedTemplate = template
        trainQuery = template.trainNumber

        if fromStation == nil, let first = template.stops.first {
            fromStation = first.name
            fromQuery = first.name
        }
        if toStation == nil, let last = template.stops.last {
            toStation = last.name
            toQuery = last.name
        }

        Haptics.selection()
        focus = nil
    }

    private func apply(_ route: SavedRoute) {
        fromStation = route.from
        fromQuery = route.from
        toStation = route.to
        toQuery = route.to
        selectedTemplate = nil
        trainQuery = ""

        let pool = ScheduleCatalog.trains(
            from: route.from,
            to: route.to,
            limit: NTMetrics.routeTrainCap
        )
        if let template = pool.first(where: { SavedRoutesMatcher.matches($0, route: route) }) {
            selectedTemplate = template
            trainQuery = template.trainNumber
        }

        pinnedRoutes.touch(route, now: now)
        Haptics.selection()
        focus = nil
    }

    private func start() {
        guard let template = selectedTemplate else { return }

        let trip = TripBuilder.makeTrip(template: template, departureDay: departureDay)

        if let route = pinnedRoutes.routes.first(where: {
            SavedRoutesMatcher.matches(template, route: $0)
        }) {
            pinnedRoutes.touch(route, now: now)
        }

        focus = nil
        Haptics.impact()
        onStart(trip)
        dismiss()
    }

    /// Правка текста поля снимает выбор станции; выбранный поезд живёт,
    /// только пока маршрут его обслуживает.
    private func reconcileStations() {
        if let station = fromStation, folded(station) != folded(fromQuery) {
            fromStation = nil
        }
        if let station = toStation, folded(station) != folded(toQuery) {
            toStation = nil
        }

        guard let template = selectedTemplate else { return }

        let stillServes: Bool
        if let from = fromStation, let to = toStation {
            stillServes = serves(template, from: from, to: to)
        } else {
            stillServes = false
        }

        if !stillServes {
            selectedTemplate = nil
            trainQuery = ""
        }
    }

    // MARK: Helpers

    private func serves(_ template: ScheduleTemplate, from: String, to: String) -> Bool {
        let names = template.stops.map { folded($0.name) }
        guard let start = names.firstIndex(of: folded(from)) else { return false }
        guard let end = names.lastIndex(of: folded(to)) else { return false }
        return start < end
    }

    private func matchesStation(_ name: String, station: String?) -> Bool {
        guard let station, !station.isEmpty else { return false }
        return folded(name) == folded(station)
    }

    private func departureClock(_ template: ScheduleTemplate) -> String {
        let minutes = min(1439, max(0, template.departureMinutes))
        return String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    private func zone(for stop: ScheduleStop?) -> TimeZone {
        guard let stop else { return TimeZone.current }
        if let identifier = ScheduleCatalog.timeZoneID(forStop: stop.name),
           let resolved = TimeZone(identifier: identifier) {
            return resolved
        }
        return stop.timeZone
    }

    private func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func folded(_ text: String) -> String {
        trimmed(text).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
