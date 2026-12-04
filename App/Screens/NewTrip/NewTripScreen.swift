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
    static let stationLimit = 24
    static let trainLimit = 24
    /// Куда можно уехать из выбранной станции: столько подсказок — не больше.
    static let destinationLimit = 8
    /// Строка встроенного списка подсказок — просторнее поля формы.
    static let suggestionRowHeight: CGFloat = 44
    /// Прокрутка включается только с девятой строки; до восьми — по контенту.
    static let suggestionMaxRows = 8
    static let pinnedLimit = 4
    static let routeTrainCap = 200
    /// Колонка номера поезда в живой строке tutu.ru.
    static let liveNumberColumn: CGFloat = 44
    /// Скелет загрузки: полоска вместо текста, без анимации.
    static let skeletonBar: CGFloat = 14
    static let skeletonRadius: CGFloat = 4
    /// Пауза перед сетевым поиском tutu.ru.
    static let searchDebounce: UInt64 = 400_000_000
    /// Шеврон строки даты.
    static let chevronSize: CGFloat = 12
}

// MARK: - tutu state

/// Живой график tutu.ru: `idle` → `loading` → `loaded` / `failed`.
private enum TutuState {
    case idle
    case loading
    case loaded(TutuSchedule)
    case failed(String)
}

/// Ключ поиска: смена любого поля отменяет предыдущий запрос.
private struct TutuQuery: Equatable {
    let enabled: Bool
    let from: String
    let to: String
    /// Год × 10000 + месяц × 100 + день выбранной даты.
    let day: Int
    /// Ручной повтор — тот же маршрут, новый запрос.
    let attempt: Int
}

// MARK: - Screen

/// Новый рейс: Поезд → Откуда → Куда → Дата отправления.
///
/// Время берётся только из графика (`TripBuilder.makeTrip(template:departureDay:)`),
/// ручного выбора времени нет. Поиск станций и поездов идёт по офлайн-каталогу
/// (`ScheduleCatalog`, `StationCatalog`) с подсказками с первого символа.
/// Номер поезда можно ввести первым: точное совпадение с графиком сразу
/// подставляет конечные станции и показывает расписание.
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
    /// Номер введён вручную (а не выбран из списка): правка станций его не стирает.
    @State private var typedTrainNumber = false
    @State private var selectedTemplate: ScheduleTemplate?
    @State private var departureDay: Date
    /// Шторка с графическим календарём.
    @State private var isDateSheetPresented = false

    // Живой график tutu.ru.
    @State private var tutuState: TutuState = .idle
    @State private var tutuFallback = false
    @State private var tutuTripError: String?
    @State private var tutuAttempt = 0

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
        let query = tutuQuery

        return VStack(spacing: 0) {
            header

            ScrollView {
                VStack(alignment: .leading, spacing: NTMetrics.blockSpacing) {
                    if isDraftEmpty {
                        pinnedSection
                    }
                    fieldsBlock
                    if hasRoute, tutuEnabled {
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
        .sheet(isPresented: $isDateSheetPresented) {
            dateSheet
        }
        .onChangeCompat(of: fromQuery) { _ in reconcileStations() }
        .onChangeCompat(of: toQuery) { _ in reconcileStations() }
        .onChangeCompat(of: trainQuery) { value in
            if let selected = selectedTemplate, value != selected.trainNumber {
                selectedTemplate = nil
            }
            typedTrainNumber = !trimmed(value).isEmpty && value != selectedTemplate?.trainNumber
            // Номер введён первым: точное совпадение сразу даёт маршрут и график.
            predictRoute(for: value)
        }
        // Один запрос на ключ: смена откуда/куда/даты отменяет предыдущий.
        .task(id: query) {
            await runTutuSearch(query)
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
            trainField
            stationField(.from, title: "Откуда")
            stationField(.to, title: "Куда")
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

            if showsStationPanel(field) {
                suggestionsPanel(field)
                    .padding(.top, NTMetrics.blockSpacing - NTMetrics.labelSpacing)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: showsStationPanel(field))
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

            if showsTrainPanel {
                suggestionsPanel(.train)
                    .padding(.top, NTMetrics.blockSpacing - NTMetrics.labelSpacing)
            }
        }
        .animation(.easeInOut(duration: 0.15), value: showsTrainPanel)
    }

    /// Дата отправления: компактная строка «ср, 4 декабря» с шевроном открывает
    /// шторку с календарём; под строкой — быстрые дни. Времени нет, оно из графика.
    private var dateField: some View {
        VStack(alignment: .leading, spacing: NTMetrics.labelSpacing) {
            fieldLabel("Дата отправления")

            Button {
                focus = nil
                isDateSheetPresented = true
            } label: {
                HStack(spacing: 8) {
                    Text(verbatim: dayTitle(departureDay))
                        .font(Theme.Typo.body)
                        .foregroundStyle(Theme.Color.textPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 0)

                    Image(systemName: "chevron.down")
                        .font(.system(size: NTMetrics.chevronSize, weight: .semibold))
                        .foregroundStyle(Theme.Color.textTertiary)
                }
                .padding(.horizontal, NTMetrics.fieldPadding)
                .frame(height: NTMetrics.fieldHeight)
                .background(fieldShape.fill(Theme.Color.field))
                .overlay(
                    fieldShape.strokeBorder(Theme.Color.outlineVariant, lineWidth: 1)
                )
                .contentShape(fieldShape)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Дата отправления"))
            .accessibilityValue(Text(verbatim: dayTitle(departureDay)))

            quickDateChips
                .padding(.top, 2)
        }
    }

    /// Быстрые дни от `now`: сегодня, завтра, послезавтра. Выбранный — accentSoft.
    private var quickDateChips: some View {
        let days = quickDays

        return HStack(spacing: Theme.Space.s) {
            ForEach(Array(days.indices), id: \.self) { index in
                Chip(
                    text: days[index].title,
                    tone: isSameDay(departureDay, days[index].day) ? .accent : .neutral,
                    onTap: { selectDay(days[index].day) }
                )
            }

            Spacer(minLength: 0)
        }
    }

    // MARK: Date sheet

    /// Шторка даты: заголовок с «Готово» и графический календарь на пол-экрана.
    private var dateSheet: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Text("Дата отправления")
                    .font(Theme.Typo.title1)
                    .foregroundStyle(Theme.Color.textPrimary)

                Spacer(minLength: 0)

                Button {
                    isDateSheetPresented = false
                } label: {
                    Text("Готово")
                        .font(Theme.Typo.button)
                        .foregroundStyle(Theme.Color.primary)
                        .frame(height: NTMetrics.fieldHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Готово"))
            }
            .padding(.horizontal, NTMetrics.screenPadding)
            .padding(.top, 6)
            .padding(.bottom, 2)

            ScrollView {
                DatePicker(
                    "",
                    selection: $departureDay,
                    displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(Theme.Color.primary)
                .padding(.horizontal, NTMetrics.screenPadding)
                .padding(.bottom, NTMetrics.screenPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
        }
        .presentationDetents([.medium])
        .sheetBackground()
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

    // MARK: Suggestion panels

    /// Общая панель подсказок для всех трёх полей: карточка в потоке прямо под
    /// полем. Раньше список рисовался оверлеем и получал в предложение рамку
    /// поля — 40 pt, поэтому влезала ровно одна строка.
    private func suggestionsPanel(_ field: Field) -> some View {
        let rows = suggestionRows(field)

        return Panel(padding: 0) {
            if rows > NTMetrics.suggestionMaxRows {
                ScrollView(.vertical) {
                    suggestionRowsStack(field)
                }
                .frame(
                    maxHeight: CGFloat(NTMetrics.suggestionMaxRows)
                        * NTMetrics.suggestionRowHeight
                )
            } else {
                suggestionRowsStack(field)
            }
        }
        .transition(.opacity)
        .animation(.easeInOut(duration: 0.15), value: rows)
    }

    /// Строк в панели — то же число двигает анимацию высоты.
    private func suggestionRows(_ field: Field) -> Int {
        field == .train ? trainSuggestions.count : stationSuggestions(field).count
    }

    @ViewBuilder
    private func suggestionRowsStack(_ field: Field) -> some View {
        if field == .train {
            trainSuggestionRows
        } else {
            stationSuggestionRows(field)
        }
    }

    private func stationSuggestionRows(_ field: Field) -> some View {
        let items = stationSuggestions(field)

        return VStack(spacing: 0) {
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
                            .frame(height: NTMetrics.suggestionRowHeight)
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

    private var trainSuggestionRows: some View {
        let items = trainSuggestions

        return VStack(spacing: 0) {
            if items.isEmpty {
                emptyRow
            } else {
                ForEach(Array(items.indices), id: \.self) { index in
                    trainRow(
                        items[index],
                        selected: selectedTemplate == items[index],
                        height: NTMetrics.suggestionRowHeight
                    ) {
                        chooseTrain(items[index])
                    }
                    if index < items.count - 1 {
                        Rule(color: Theme.Color.outlineVariant, height: 0.5)
                    }
                }
            }
        }
    }

    /// Подсказки станции: с первого символа, а «Куда» — ещё и до ввода,
    /// если «Откуда» уже выбрана (достижимые конечные).
    private func showsStationPanel(_ field: Field) -> Bool {
        guard focus == field else { return false }

        let query = trimmed(field == .from ? fromQuery : toQuery)
        if !query.isEmpty { return true }
        return field == .to && fromStation != nil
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

    /// Куда реально ходят поезда из выбранной станции: все станции, которые
    /// встречаются ПОСЛЕ неё хотя бы в одном графике, по алфавиту, первые 8 —
    /// не только конечные, поезд может останавливаться и дальше по пути.
    private func destinations(from station: String) -> [String] {
        let stationKey = folded(station)
        let trains = ScheduleCatalog.trains(from: station, limit: NTMetrics.routeTrainCap)
        var names: [String] = []
        var seen = Set<String>()

        for template in trains {
            guard
                let start = template.stops.firstIndex(where: { folded($0.name) == stationKey })
            else { continue }

            for stop in template.stops.dropFirst(start + 1) {
                let key = folded(stop.name)
                guard key != stationKey, seen.insert(key).inserted else { continue }
                names.append(stop.name)
            }
        }

        return Array(
            names.sorted { folded($0) < folded($1) }.prefix(NTMetrics.destinationLimit)
        )
    }

    // MARK: Train suggestions

    /// Маршрут выбран — список поездов виден всегда, а ввод фильтрует его
    /// сверху. Пока маршрута нет, список появляется на ввод номера.
    private var showsTrainPanel: Bool {
        if let selected = selectedTemplate, trimmed(trainQuery) == selected.trainNumber {
            return false
        }
        if hasRoute { return !routeTrains.isEmpty }
        return focus == .train && !trimmed(trainQuery).isEmpty
    }

    private var trainSuggestions: [ScheduleTemplate] {
        if hasRoute { return visibleTrains }

        let query = trimmed(trainQuery)
        guard !query.isEmpty else { return [] }
        return ScheduleCatalog.suggestTrains(query, limit: NTMetrics.trainLimit)
    }

    /// «Поезда · tutu»: живой график. Когда источник выключен, поезда маршрута
    /// живут карточкой прямо под полем «Поезд».
    private var trainResultsBlock: some View {
        VStack(alignment: .leading, spacing: 0) {
            tutuHeader
                .padding(.bottom, 2)

            sourceLine
                .padding(.bottom, 6)

            tutuBody
        }
    }

    /// Статус источника: живой tutu.ru либо явная подпись об ошибке,
    /// когда ниже показан вшитый график.
    private var sourceLineText: String {
        if case .failed = tutuState {
            return "офлайн-график · tutu.ru недоступен"
        }
        return "онлайн · tutu.ru"
    }

    /// Тихая строка источника: 11 pt, третичный тон, без цвета статуса.
    private var sourceLine: some View {
        Text(LocalizedStringKey(sourceLineText))
            .font(Theme.Typo.caption)
            .foregroundStyle(Theme.Color.textTertiary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }

    /// «04.12» из ISO-даты каталога: без `Date()` и форматтеров.
    private var bundledDataShortDate: String {
        let parts = ScheduleCatalog.dataVersionDate.split(separator: "-")
        guard parts.count == 3 else { return ScheduleCatalog.dataVersionDate }
        return "\(parts[2]).\(parts[1])"
    }

    /// «офлайн-график от 04.12» над строками вшитого расписания.
    private var bundledSourceLabel: some View {
        Text(LocalizedStringKey("офлайн-график от \(bundledDataShortDate)"))
            .font(Theme.Typo.caption)
            .foregroundStyle(Theme.Color.textTertiary)
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }

    private func trainRow(
        _ template: ScheduleTemplate,
        selected: Bool,
        height: CGFloat = NTMetrics.rowHeight,
        action: @escaping () -> Void
    ) -> some View {
        let segment = segmentTiming(template)

        return Button(action: action) {
            HStack(spacing: 8) {
                Text(verbatim: template.trainNumber)
                    .font(Theme.Typo.data)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .frame(width: 48, alignment: .leading)

                if let segment {
                    Spacer(minLength: 6)

                    Text("отпр. \(segment.departure)")
                        .font(Theme.Typo.time)
                        .foregroundStyle(Theme.Color.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Text("приб. \(segment.arrival)")
                        .font(Theme.Typo.time)
                        .foregroundStyle(Theme.Color.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    if segment.nextDay {
                        Text("+1 д")
                            .font(Theme.Typo.caption2)
                            .foregroundStyle(Theme.Color.textTertiary)
                            .lineLimit(1)
                    }
                } else {
                    Text(verbatim: template.routeName)
                        .font(Theme.Typo.body)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)

                    Spacer(minLength: 6)

                    Text(verbatim: departureClock(template))
                        .font(Theme.Typo.time)
                        .foregroundStyle(Theme.Color.textTertiary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, NTMetrics.fieldPadding)
            .frame(height: height)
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
            .frame(height: NTMetrics.suggestionRowHeight)
    }

    // MARK: Offline schedule

    /// Офлайн-график маршрута из бандла: строки поездов, выбор — `chooseTrain`.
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
                            chooseTrain(trains[index])
                        }
                        if index < trains.count - 1 {
                            Rule(color: Theme.Color.outlineVariant, height: 0.5)
                        }
                    }
                }
            }
        }
    }

    // MARK: tutu live

    private var tutuEnabled: Bool { TutuScheduleService.isEnabled }

    /// Ключ поиска: всё, что делает запрос другим.
    private var tutuQuery: TutuQuery {
        TutuQuery(
            enabled: tutuEnabled,
            from: trimmed(fromStation ?? ""),
            to: trimmed(toStation ?? ""),
            day: tutuDayKey,
            attempt: tutuAttempt
        )
    }

    /// День выбранной даты — компоненты календаря `now`, без `Date()`.
    private var tutuDayKey: Int {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: departureDay)
        let year = parts.year ?? 0
        let month = parts.month ?? 0
        let day = parts.day ?? 0
        return year * 10_000 + month * 100 + day
    }

    /// Дата запроса в часовом поясе расписания: тот же день, полдень-безопасная сборка.
    private var tutuSearchDate: Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TutuScheduleService.timeZone
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: departureDay)
        return calendar.date(from: parts) ?? departureDay
    }

    /// Заголовок блока: источник («онлайн» или «офлайн») живёт строкой ниже,
    /// чтобы название и статус не дублировались чипом.
    private var tutuHeader: some View {
        SectionLabel("Поезда · tutu")
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var tutuBody: some View {
        switch tutuState {
        case .idle:
            EmptyView()
        case .loading:
            tutuSkeleton
        case .loaded(let schedule):
            tutuLoaded(schedule)
        case .failed(let reason):
            tutuFailed(reason)
        }
    }

    // MARK: tutu states

    private var tutuSkeleton: some View {
        Panel(padding: 0) {
            VStack(spacing: 0) {
                tutuSkeletonRow
                Rule(color: Theme.Color.outlineVariant, height: 0.5)
                tutuSkeletonRow
            }
        }
    }

    private var tutuSkeletonRow: some View {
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

    private func tutuLoaded(_ schedule: TutuSchedule) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if schedule.trains.isEmpty {
                Text("tutu.ru не вернул поездов")
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, NTMetrics.fieldPadding)
                    .frame(height: NTMetrics.rowHeight)

                if !tutuFallback {
                    Button {
                        tutuFallback = true
                    } label: {
                        Text("Офлайн-график")
                    }
                    .buttonStyle(QuietButton())
                }
            } else {
                Panel(padding: 0) {
                    VStack(spacing: 0) {
                        ForEach(Array(schedule.trains.indices), id: \.self) { index in
                            tutuRow(schedule.trains[index])
                            if index < schedule.trains.count - 1 {
                                Rule(color: Theme.Color.outlineVariant, height: 0.5)
                            }
                        }
                    }
                }

                if let error = tutuTripError {
                    Text(verbatim: error)
                        .font(Theme.Typo.footnote)
                        .foregroundStyle(Theme.Color.error)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                }
            }

            if schedule.offline {
                Text("из кеша · обновлено ранее")
                    .font(Theme.Typo.caption2)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .padding(.top, 6)
            }

            if tutuFallback {
                tutuOfflineFallback
            }
        }
    }

    private func tutuFailed(_ reason: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: reason)
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.error)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            Button {
                tutuAttempt += 1
            } label: {
                Text("Повторить")
            }
            .buttonStyle(QuietButton())

            if tutuFallback {
                tutuOfflineFallback
            }
        }
    }

    /// Офлайн-график ниже живого блока: ошибка или ручной выбор пользователя.
    private var tutuOfflineFallback: some View {
        VStack(alignment: .leading, spacing: 0) {
            bundledSourceLabel
                .padding(.top, 8)
                .padding(.bottom, 4)

            offlinePanel
        }
    }

    /// Строка доски tutu.ru: номер, маршрут, время отправления со станции
    /// (у конечной в доске есть только прибытие).
    private func tutuRow(_ train: TutuTrain) -> some View {
        let clock = tutuClock(train.departure ?? train.arrival)

        return Button {
            Task { await pickTutuTrain(train) }
        } label: {
            HStack(spacing: 8) {
                Text(verbatim: train.number)
                    .font(Theme.Typo.data)
                    .foregroundStyle(Theme.Color.accentText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(width: NTMetrics.liveNumberColumn, alignment: .leading)

                Text(verbatim: train.route.isEmpty ? "—" : train.route)
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Spacer(minLength: 6)

                Text(verbatim: clock)
                    .font(Theme.Typo.time)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
            }
            .padding(.horizontal, NTMetrics.fieldPadding)
            .frame(height: NTMetrics.rowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(train.number), \(clock)"))
    }

    private func tutuClock(_ text: String?) -> String {
        guard let text else { return "—" }
        let value = trimmed(text)
        return value.isEmpty ? "—" : value
    }

    // MARK: tutu actions

    /// Дебаунс 0.4 с и один запрос на ключ: `.task(id:)` отменяет предыдущий.
    private func runTutuSearch(_ query: TutuQuery) async {
        tutuTripError = nil

        guard query.enabled, !query.from.isEmpty, !query.to.isEmpty else {
            tutuState = .idle
            tutuFallback = false
            return
        }

        tutuState = .loading
        tutuFallback = false

        do {
            try await Task.sleep(nanoseconds: NTMetrics.searchDebounce)
        } catch {
            return
        }
        guard !Task.isCancelled else { return }

        do {
            let schedule = try await TutuScheduleService.search(
                from: query.from,
                to: query.to,
                day: tutuSearchDate
            )
            guard !Task.isCancelled else { return }
            tutuState = .loaded(schedule)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            tutuState = .failed(TutuScheduleService.describe(error))
            tutuFallback = true
        }
    }

    /// Выбор поезда: страница маршрута подтягивается асинхронно, рейс
    /// открывается только после того, как он собрался.
    private func pickTutuTrain(_ train: TutuTrain) async {
        guard case .loaded(let schedule) = tutuState else { return }
        guard let from = fromStation, let to = toStation else { return }

        tutuTripError = nil

        let trip: Trip?
        do {
            trip = try await TutuScheduleService.trip(
                from: schedule,
                train: train,
                from: from,
                to: to,
                day: tutuSearchDate
            )
        } catch is CancellationError {
            return
        } catch {
            tutuTripError = TutuScheduleService.describe(error)
            return
        }

        guard let trip = trip else {
            tutuTripError = "Не удалось собрать рейс по этому поезду"
            return
        }

        focus = nil
        Haptics.impact()
        onStart(trip)
        dismiss()
    }

    // MARK: Schedule preview

    // MARK: - Дни курсирования

    /// ISO-номер дня недели (1 — понедельник … 7 — воскресенье).
    private func isoWeekday(_ date: Date) -> Int {
        let weekday = Calendar.current.component(.weekday, from: date)
        return weekday == 1 ? 7 : weekday - 1
    }

    /// Ходит ли поезд в выбранную дату. `nil` — данных о днях нет.
    private func runs(on day: Date, template: ScheduleTemplate) -> Bool? {
        let parts = Calendar.current.dateComponents([.month, .day], from: day)
        guard let month = parts.month, let dayOfMonth = parts.day else { return nil }
        return ScheduleCatalog.runsOn(
            template.trainNumber,
            weekday: isoWeekday(day),
            month: month,
            day: dayOfMonth
        )
    }

    private func showsNotRunningWarning(_ template: ScheduleTemplate) -> Bool {
        runs(on: departureDay, template: template) == false
    }

    /// Ближайшая дата в пределах месяца, когда поезд ходит.
    private func nearestRunningDay(_ template: ScheduleTemplate) -> Date? {
        for offset in 1...31 {
            guard let candidate = Calendar.current.date(byAdding: .day, value: offset, to: departureDay) else {
                break
            }
            if runs(on: candidate, template: template) == true { return candidate }
        }
        return nil
    }

    private func notRunningWarning(_ template: ScheduleTemplate) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.Color.warning)

                Text("В эту дату поезд не ходит")
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.warning)
            }

            if let nearest = nearestRunningDay(template) {
                Button {
                    departureDay = Calendar.current.startOfDay(for: nearest)
                } label: {
                    HStack(spacing: 4) {
                        Text("Ближайший рейс · \(dayTitle(nearest))")
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                }
                .buttonStyle(QuietButton())
            }
        }
    }

    private func schedulePreview(_ template: ScheduleTemplate) -> some View {
        let start = TripBuilder.makeTrip(template: template, departureDay: departureDay).startDate
        let clock = TimeDisplay.clock(start, at: zone(for: template.stops.first))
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

            if showsNotRunningWarning(template) {
                notRunningWarning(template)
                    .padding(.bottom, 10)
            }

            SectionLabel("График")
                .padding(.bottom, 2)

            bundledSourceLabel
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
        let time = TimeDisplay.clock(stamp, at: zone(for: stop))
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
    /// с номером — фильтр того же списка по номеру (допускается «47», «047»,
    /// «47ж», «047Ж»), с текстом — поиск по маршруту/остановкам.
    private var visibleTrains: [ScheduleTemplate] {
        let all = routeTrains
        guard !all.isEmpty else { return [] }

        let query = trimmed(trainQuery)
        if query.isEmpty {
            return Array(all.prefix(NTMetrics.trainLimit))
        }

        let wanted = ScheduleCatalog.normalizeTrainNumber(query)
        guard !wanted.isEmpty else {
            return ScheduleCatalog.suggestTrains(query, in: all, limit: NTMetrics.trainLimit)
        }

        return Array(
            all.filter {
                let number = ScheduleCatalog.normalizeTrainNumber($0.trainNumber)
                return number == wanted || number.hasPrefix(wanted)
            }
            .prefix(NTMetrics.trainLimit)
        )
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

        adoptEndpoints(template)

        Haptics.selection()
        focus = nil
    }

    /// Тап по поезду списка: рейс собирается по отрезку «Откуда → Куда» и
    /// сразу начинается. Поезд не обязан стартовать на «Откуда» — достаточно,
    /// что он там останавливается. Без пары станций (номер введён первым) —
    /// прежний выбор поезда с показом графика.
    private func chooseTrain(_ template: ScheduleTemplate) {
        guard let from = fromStation, let to = toStation else {
            pickTrain(template)
            return
        }

        guard let trip = TripBuilder.makeTrip(
            template: template,
            from: from,
            to: to,
            departureDay: departureDay
        ) else {
            pickTrain(template)
            return
        }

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

    /// Номер введён первым: точное совпадение с графиком сразу подставляет
    /// конечные станции и показывает расписание. Выбранные вручную станции
    /// не трогаются — маршрут уважается.
    private func predictRoute(for number: String) {
        let text = trimmed(number)
        guard !text.isEmpty, selectedTemplate == nil else { return }

        // Поле с текстом, но без выбранной станции: пользователь ещё печатает.
        guard !(fromStation == nil && !trimmed(fromQuery).isEmpty),
              !(toStation == nil && !trimmed(toQuery).isEmpty) else { return }

        let match = ScheduleCatalog
            .suggestTrains(text, limit: NTMetrics.trainLimit)
            .first { folded($0.trainNumber) == folded(text) }
        guard let template = match else { return }

        // Станции уже выбраны: поезд подходит, только если он их обслуживает.
        if let from = fromStation, let to = toStation, !serves(template, from: from, to: to) {
            return
        }

        selectedTemplate = template
        adoptEndpoints(template)
    }

    /// Пустые «Откуда»/«Куда» заполняются конечными станциями поезда;
    /// поле, которое пользователь в этот момент печатает, не перезаписывается.
    private func adoptEndpoints(_ template: ScheduleTemplate) {
        if fromStation == nil, trimmed(fromQuery).isEmpty, let first = template.stops.first {
            fromStation = first.name
            fromQuery = first.name
        }
        if toStation == nil, trimmed(toQuery).isEmpty, let last = template.stops.last {
            toStation = last.name
            toQuery = last.name
        }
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

        let trip: Trip
        if let from = fromStation,
           let to = toStation,
           let segment = TripBuilder.makeTrip(
               template: template,
               from: from,
               to: to,
               departureDay: departureDay
           ) {
            trip = segment
        } else {
            trip = TripBuilder.makeTrip(template: template, departureDay: departureDay)
        }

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

        guard let template = selectedTemplate else {
            // Номер введён, поезд ещё не выбран: маршрут мог сложиться заново.
            if typedTrainNumber, hasRoute {
                predictRoute(for: trainQuery)
            }
            return
        }

        let stillServes: Bool
        if let from = fromStation, let to = toStation {
            stillServes = serves(template, from: from, to: to)
        } else {
            stillServes = false
        }

        guard !stillServes else { return }

        selectedTemplate = nil
        // Введённый вручную номер остаётся: маршрут ещё может подойти.
        if typedTrainNumber {
            if hasRoute { predictRoute(for: trainQuery) }
        } else {
            trainQuery = ""
        }
    }

    // MARK: Helpers

    /// Быстрые дни от `now`: сегодня, завтра, послезавтра — без `Date()`.
    private var quickDays: [(title: String, day: Date)] {
        let calendar = Calendar.current
        let base = calendar.startOfDay(for: now)
        let titles = ["Сегодня", "Завтра", "Послезавтра"]

        return titles.enumerated().map { offset, title in
            let day = calendar.date(byAdding: .day, value: offset, to: base) ?? base
            return (title, day)
        }
    }

    /// «ср, 4 декабря» — день недели и полная дата в текущем поясе.
    private func dayTitle(_ date: Date) -> String {
        let zone = TimeZone.current
        return DayBoundaries.weekdayShort(date, in: zone)
            + ", "
            + DayBoundaries.fullDate(date, in: zone)
    }

    private func isSameDay(_ lhs: Date, _ rhs: Date) -> Bool {
        Calendar.current.isDate(lhs, inSameDayAs: rhs)
    }

    private func selectDay(_ day: Date) {
        departureDay = Calendar.current.startOfDay(for: day)
        focus = nil
    }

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

    /// Времена выбранного отрезка: отправление на «Откуда», прибытие на «Куда»
    /// и признак перехода на следующий день. nil — отрезка в графике нет.
    private struct SegmentTiming {
        let departure: String
        let arrival: String
        let nextDay: Bool
    }

    private func segmentTiming(_ template: ScheduleTemplate) -> SegmentTiming? {
        guard let from = fromStation, let to = toStation else { return nil }
        guard
            let trip = TripBuilder.makeTrip(
                template: template,
                from: from,
                to: to,
                departureDay: departureDay
            ),
            let first = trip.stations.first,
            let departure = first.departure,
            let last = trip.stations.last,
            let arrival = last.arrival
        else { return nil }

        let fromZone = TimeZone(identifier: first.timeZoneID) ?? TimeZone.current
        let toZone = TimeZone(identifier: last.timeZoneID) ?? TimeZone.current

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeDisplay.zone(for: toZone)
        let nextDay = !calendar.isDate(arrival, inSameDayAs: departure)

        return SegmentTiming(
            departure: TimeDisplay.clock(departure, at: fromZone),
            arrival: TimeDisplay.clock(arrival, at: toZone),
            nextDay: nextDay
        )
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
