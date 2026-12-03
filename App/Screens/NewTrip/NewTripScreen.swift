import SwiftUI
import Core
import Dispatch

// MARK: - Draft models

private struct ManualStationDraft: Identifiable, Equatable {
    let id: UUID
    var name: String
    var timeZoneID: String
    var arrival: Date
    var departure: Date

    init(
        id: UUID = UUID(),
        name: String,
        timeZoneID: String,
        arrival: Date,
        departure: Date
    ) {
        self.id = id
        self.name = name
        self.timeZoneID = timeZoneID
        self.arrival = arrival
        self.departure = departure
    }
}

private struct ScheduleStationDraft: Identifiable {
    let id: UUID
    let name: String
    let timeZoneID: String
    let isTechnical: Bool
    var arrival: Date
    var departure: Date
}

private enum NewTripField: Hashable {
    case train
    case from
    case to
    case manual(UUID)
}

// MARK: - Metrics

private enum NewTripMetrics {
    /// Поле ввода: 40 pt по макету, не кнопка.
    static let fieldHeight: CGFloat = Theme.Metric.fieldHeight
    static let dropdownGap: CGFloat = Theme.Space.xs
    static let footerFade: CGFloat = 40
    static let animation: Double = 0.18
    static let timeColumn: CGFloat = Theme.Metric.timeColumn
    static let suggestionLimit: Int = 8
    static let trainSuggestionLimit: Int = 8
    /// Сколько поездов по выбранной станции/маршруту берём для фильтра подсказок.
    static let scopeTrainLimit: Int = 40
    /// Задержка перед пересчётом подсказок: пока печатают, фильтр не крутится.
    static let searchDebounce: Double = 0.12
    /// Анимируются только появление и исчезновение списка, но не его содержимое.
    static let searchAnimation: Double = 0.15
    /// Сколько совпадений вообще смотрим на один запрос.
    static let matchCap: Int = 40
    /// Сколько станций показываем в ручном редакторе.
    static let manualSuggestionLimit: Int = 6
    /// Сколько поездов из «Откуда» просматриваем для списка «Куда».
    static let reachableTrainLimit: Int = 200
    /// Строка подсказки — 44 pt, как строка маршрута на экране рейса.
    static let suggestionRowHeight: CGFloat = Theme.Metric.routeRowHeight
    /// Сколько строк показываем без прокрутки; дальше список фиксируется по высоте.
    static let suggestionVisibleRows: Int = 8
    static let trainNumberColumn: CGFloat = 56
    /// Строка таблицы графика и ручного маршрута: 40 pt.
    static let rowHeight: CGFloat = Theme.Metric.rowHeight
    /// Шаг строки вместе с волосяной линией — по нему считается перенос при перетаскивании.
    static let rowPitch: CGFloat = rowHeight + Theme.Metric.hairline
    /// Ширина ручки перетаскивания в ручной строке.
    static let gripWidth: CGFloat = 20
    /// Мини-плашка счётчика в строке подсказки поезда.
    static let countChipHeight: CGFloat = 18
    static let countChipHPadding: CGFloat = Theme.Space.inline
    /// Тап-цель крестика на плашке фильтра.
    static let chipClearTarget: CGFloat = 22

    /// Внутренняя высота списка без полей карточки: строки, но не больше восьми.
    static func suggestionListHeight(count: Int) -> CGFloat {
        CGFloat(min(count, suggestionVisibleRows)) * suggestionRowHeight
    }
}

// MARK: - Search models

/// Поезд с заранее свёрнутыми ключами: фильтр подсказок не пересчитывает
/// регистр и диакритику на каждое нажатие.
private struct NTTrainCandidate: Identifiable {
    let template: ScheduleTemplate
    /// Трёхзначная часть номера: «047», «016».
    let digits: String
    /// Буква номера в латинском начертании — «16a» находит «016А».
    let letterKey: String?
    let foldedRoute: String
    /// Слова маршрута (и остановок, если пул собран по маршруту).
    let words: [String]
    /// Свёрнутые остановки; у полного указателя пусто — там ищется номер и маршрут.
    let foldedStops: String

    init(template: ScheduleTemplate, includingStops: Bool) {
        self.template = template
        let parts = ntTrainNumberParts(template.trainNumber)
        self.digits = parts.digits
        self.letterKey = parts.letterKey
        self.foldedRoute = ntFolded(template.routeName)

        var words: [String] = []
        for word in ntWords(template.routeName) where !words.contains(word) {
            words.append(word)
        }

        var stopNames: [String] = []
        if includingStops {
            for stop in template.stops {
                let foldedName = ntFolded(stop.name)
                guard !foldedName.isEmpty else { continue }
                stopNames.append(foldedName)
                for word in ntWords(stop.name) where !words.contains(word) {
                    words.append(word)
                }
            }
        }
        self.words = words
        self.foldedStops = stopNames.joined(separator: " ")
    }

    var trainNumber: String { template.trainNumber }
    var id: String { trainNumber }
}

/// Станция с заблаговременно свёрнутым названием и словами.
private struct NTStationCandidate: Identifiable {
    let entry: StationEntry
    let foldedName: String
    let words: [String]

    init(entry: StationEntry) {
        self.entry = entry
        self.foldedName = ntFolded(entry.name)
        self.words = ntWords(entry.name)
    }

    var name: String { entry.name }
    var id: String { name }
}

/// Разобранный номер поезда: трёхзначная часть, компактные цифры и буква.
private struct NTTrainNumberParts {
    /// Дополнено нулями до трёх: «47» → «047».
    let digits: String
    /// Как набрано, без ведущих нулей: «047» → «47».
    let compact: String
    let letterKey: String?
}

/// Полный указатель станций: 353 свёртки один раз на старте экрана.
private enum NTStationCatalog {
    static let candidates: [NTStationCandidate] = StationCatalog.all.map {
        NTStationCandidate(entry: $0)
    }

    static let byFoldedName: [String: StationEntry] = {
        var lookup: [String: StationEntry] = [:]
        lookup.reserveCapacity(candidates.count)
        for candidate in candidates where lookup[candidate.foldedName] == nil {
            lookup[candidate.foldedName] = candidate.entry
        }
        return lookup
    }()
}

/// Полный указатель поездов: свёртки имён тяжёлые, поэтому строится в фоне.
private enum NTTrainCatalog {
    static let candidates: [NTTrainCandidate] = ScheduleCatalog.all.map {
        NTTrainCandidate(template: $0, includingStops: false)
    }
}

// MARK: - Screen

/// Создание рейса в два шага: поезд и дата из графика, затем маршрут.
struct NewTripScreen: View {
    let now: Date
    let onStart: (Trip) -> Void

    @Environment(\.dismiss) private var dismiss

    @State private var trainNumber: String = ""
    @State private var pickedTrain: ScheduleTemplate?
    @State private var date: Date
    /// Выбранный день отправления (без времени) для случая, когда поезд берётся из графика.
    @State private var departureDay: Date
    @State private var fromQuery: String = ""
    @State private var toQuery: String = ""
    @State private var fromStation: StationEntry?
    @State private var toStation: StationEntry?
    @State private var isEditingTimes: Bool = false
    @State private var editedStops: [ScheduleStationDraft] = []
    @State private var manualStops: [ManualStationDraft]

    /// Строка ручного маршрута, которую сейчас тянут за ручку, и накопленный сдвиг.
    @State private var draggingManualID: UUID?
    @State private var manualDragOffset: CGFloat = 0

    /// Запрос, по которому реально построены подсказки (с задержкой 0,12 с).
    @State private var debouncedFrom: String = ""
    @State private var debouncedTo: String = ""
    @State private var debouncedTrain: String = ""

    @State private var fromResults: [NTStationCandidate] = []
    @State private var toResults: [NTStationCandidate] = []
    @State private var trainResults: [NTTrainCandidate] = []

    /// Пул кандидатов пересобирается только на смену маршрута, не на печать.
    @State private var stationPool: [NTStationCandidate] = []
    @State private var toStationPool: [NTStationCandidate] = []
    @State private var trainPool: [NTTrainCandidate] = []
    @State private var isTrainPoolScoped: Bool = false

    @State private var debounceItems: [NewTripField: DispatchWorkItem] = [:]

    @FocusState private var focus: NewTripField?

    init(now: Date, onStart: @escaping (Trip) -> Void) {
        self.now = now
        self.onStart = onStart
        let base = NewTripScreen.roundedTime(now)
        _date = State(initialValue: base)
        _departureDay = State(initialValue: Calendar.current.startOfDay(for: base))
        _manualStops = State(initialValue: NewTripScreen.initialManualStops(base: base))
    }

    // MARK: Body

    var body: some View {
        VStack(spacing: 0) {
            header
            scrollContent
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .background(Theme.Color.bg.ignoresSafeArea())
        .onChangeCompat(of: date) { _ in
            clearTimeEdits()
        }
        .onChangeCompat(of: departureDay) { _ in
            syncScheduledDate()
        }
        .onChangeCompat(of: selectedTrain) { _ in
            syncScheduledDate()
        }
        .onChangeCompat(of: routeKey) { _ in
            clearTimeEdits()
        }
        .onChangeCompat(of: showsManualEditor) { visible in
            if visible { syncManualStops() }
        }
        .onChangeCompat(of: trainNumber) { scheduleSearch(field: .train, query: $0) }
        .onChangeCompat(of: fromQuery) { scheduleSearch(field: .from, query: $0) }
        .onChangeCompat(of: toQuery) { scheduleSearch(field: .to, query: $0) }
        .onChangeCompat(of: scopePoolKey) { _ in rebuildScopePools() }
        .onChangeCompat(of: focus) { focusChanged(to: $0) }
        .onAppear {
            stationPool = NTStationCatalog.candidates
            rebuildScopePools()
            // Тяжёлый указатель поездов готовим вне главного потока.
            DispatchQueue.global(qos: .userInitiated).async {
                _ = NTTrainCatalog.candidates.count
            }
        }
    }

    /// Шапка документа: «Отмена» слева, «Новый рейс» по центру, волосяная линия снизу.
    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s) {
                Button("Отмена") {
                    dismiss()
                }
                .font(Theme.Typo.button)
                .foregroundStyle(Theme.Color.accent)
                .buttonStyle(.plain)

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, minHeight: Theme.Metric.buttonHeight)
            .overlay {
                Text("Новый рейс")
                    .font(Theme.Typo.headline)
                    .foregroundStyle(Theme.Color.textPrimary)
            }
            .padding(.horizontal, Theme.Space.screen)
            .padding(.top, Theme.Space.s)

            Rule(color: Theme.Color.line, height: Theme.Metric.hairline)
        }
    }

    private var scrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Порядок чтения: Откуда → Куда → Поезд → Дата.
                // Маршрут выбирается первым и сужает подсказки поездов.
                fromSection
                    .zIndex(fromResults.isEmpty ? 0 : 4)

                toSection
                    .zIndex(toResults.isEmpty ? 0 : 4)

                trainSection
                    .zIndex(isTrainDropdownVisible ? 3 : 0)

                dateSection

                scheduleSection
                    .zIndex(isManualFieldFocused ? 3 : 0)
            }
            .padding(.horizontal, Theme.Space.screen)
            .padding(.bottom, Theme.Space.xxxl)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: Train

    private var trainSection: some View {
        section("Поезд") {
            VStack(alignment: .leading, spacing: 0) {
                trainField

                if isScopeActive {
                    HStack(spacing: 0) {
                        trainScopeChip
                        Spacer(minLength: 0)
                    }
                    .padding(.top, Theme.Space.s)
                }

                if showsTrainScopeEmpty {
                    trainScopeEmptyNotice
                }

                if let selectedTrain {
                    HStack(spacing: 0) {
                        Chip(text: selectedTrain.routeName, tone: .neutral)
                        Spacer(minLength: 0)
                    }
                    .padding(.top, Theme.Space.s)
                }

                if showsTrainFootnote {
                    Text("График не найден — времена вводятся вручную")
                        .font(Theme.Typo.footnote)
                        .foregroundStyle(Theme.Color.textTertiary)
                        .padding(.top, Theme.Space.s)
                }
            }
        }
    }

    private var trainField: some View {
        fieldChrome(focused: focus == .train) {
            TextField("016А", text: $trainNumber)
                .focused($focus, equals: .train)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit { focus = nil }
        }
        .overlay(alignment: .top) {
            if isTrainDropdownVisible {
                ntSuggestionCard {
                    ntSuggestionList(count: trainResults.count) {
                        trainSuggestionRows
                    }
                }
                .padding(.top, NewTripMetrics.fieldHeight + NewTripMetrics.dropdownGap)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(
            .easeOut(duration: NewTripMetrics.searchAnimation),
            value: isTrainDropdownVisible
        )
    }

    @ViewBuilder
    private var trainSuggestionRows: some View {
        ForEach(trainResults, id: \.trainNumber) { candidate in
            Button {
                pickTrain(candidate.template)
            } label: {
                trainSuggestionRow(candidate)
            }
            .buttonStyle(SuggestionRowStyle())
            .overlay(alignment: .bottom) {
                if candidate.trainNumber != trainResults.last?.trainNumber {
                    ntSuggestionSeparator()
                }
            }
        }
    }

    /// Подсказка: номер моно 13 в колонке 56, маршрут 11, отправление и счётчик остановок справа.
    private func trainSuggestionRow(_ candidate: NTTrainCandidate) -> some View {
        HStack(spacing: Theme.Space.s) {
            ntHighlightedText(
                candidate.template.trainNumber,
                query: debouncedTrain,
                font: Theme.Typo.data
            )
            .lineLimit(1)
            .frame(width: NewTripMetrics.trainNumberColumn, alignment: .leading)

            ntHighlightedText(
                candidate.template.routeName,
                query: debouncedTrain,
                font: Theme.Typo.footnote,
                color: Theme.Color.textSecondary
            )
            .lineLimit(1)
            .truncationMode(.tail)

            Spacer(minLength: 0)

            Text(ntClockText(candidate.template.departureMinutes))
                .font(Theme.Typo.data)
                .foregroundStyle(Theme.Color.textTertiary)

            ntCountChip(candidate.template.stops.count)
        }
        .padding(.horizontal, Theme.Space.xl)
        .frame(height: NewTripMetrics.suggestionRowHeight)
        .contentShape(Rectangle())
    }

    /// Мини-счётчик остановок: «N ост.», 11 pt, ниже обычного чипа.
    private func ntCountChip(_ count: Int) -> some View {
        Text("\(count) ост.")
            .font(Theme.Typo.footnote.weight(.medium).monospacedDigit())
            .foregroundStyle(Theme.Color.textTertiary)
            .lineLimit(1)
            .padding(.horizontal, NewTripMetrics.countChipHPadding)
            .frame(height: NewTripMetrics.countChipHeight)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.sm, style: .continuous)
                    .fill(Theme.Color.surface3)
            )
    }

    /// Плашка активного фильтра: «из Саратова-1», крестик сбрасывает «Откуда».
    private var trainScopeChip: some View {
        HStack(spacing: Theme.Space.xs) {
            Text("из \(scopeFromName)")
                .font(Theme.Typo.footnote.weight(.semibold))
                .foregroundStyle(Theme.Color.accent)
                .lineLimit(1)

            Button {
                clearFromScope()
            } label: {
                Image(systemName: "xmark")
                    .font(Theme.Typo.caption2.weight(.semibold))
                    .foregroundStyle(Theme.Color.accent)
                    .frame(
                        width: NewTripMetrics.chipClearTarget,
                        height: NewTripMetrics.chipClearTarget
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Сбросить «Откуда»"))
        }
        .padding(.leading, Theme.Space.m)
        .padding(.trailing, Theme.Space.xs)
        .frame(minHeight: Theme.Metric.chipHeight)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.chip, style: .continuous)
                .fill(Theme.Color.accentSoft)
        )
    }

    /// Фильтр не расширяем молча: если в выбранном маршруте номера нет — так и говорим.
    @ViewBuilder
    private var trainScopeEmptyNotice: some View {
        Group {
            if hasToScope {
                Text("Из \(scopeFromName) в \(scopeToName) поездов нет")
            } else {
                Text("Нет поездов из \(scopeFromName) с таким номером")
            }
        }
        .font(Theme.Typo.footnote)
        .foregroundStyle(Theme.Color.textSecondary)
        .padding(.top, Theme.Space.s)
        .padding(.leading, Theme.Space.xs)
    }

    // MARK: Date

    private var dateSection: some View {
        section("Дата") {
            VStack(alignment: .leading, spacing: 0) {
                fieldChrome {
                    if scheduleTimeText != nil {
                        DatePicker(
                            "",
                            selection: $departureDay,
                            displayedComponents: [.date]
                        )
                        .labelsHidden()
                        .datePickerStyle(.compact)
                        .environment(\.locale, Locale(identifier: "ru_RU"))
                    } else {
                        DatePicker(
                            "",
                            selection: $date,
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        .labelsHidden()
                        .datePickerStyle(.compact)
                        .environment(\.locale, Locale(identifier: "ru_RU"))
                    }
                }

                if scheduleTimeText != nil {
                    scheduledTimeLine
                }
            }
        }
    }

    /// Время отправления из графика — строка без плашки, только капс и данные.
    private var scheduledTimeLine: some View {
        HStack(spacing: Theme.Space.s) {
            Text("ОТПРАВЛЕНИЕ ПО ГРАФИКУ")
                .font(Theme.Typo.caption)
                .tracking(Theme.Metric.captionTracking)
                .foregroundStyle(Theme.Color.textTertiary)
                .lineLimit(1)

            Text(scheduleTimeText ?? "—")
                .font(Theme.Typo.data)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)

            Spacer(minLength: 0)

            Text("из графика РЖД")
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textTertiary)
                .lineLimit(1)
        }
        .padding(.top, Theme.Space.s)
    }

    // MARK: Route

    private var fromSection: some View {
        section("Откуда") {
            stationField(text: $fromQuery, target: .from)
        }
    }

    private var toSection: some View {
        section("Куда") {
            stationField(text: $toQuery, target: .to)
        }
    }

    private func stationField(
        text: Binding<String>,
        target: NewTripField
    ) -> some View {
        let results = stationResults(for: target)
        let query = stationQuery(for: target)
        let isVisible = focus == target && !results.isEmpty

        return fieldChrome(focused: focus == target) {
            TextField("Название станции", text: text)
                .focused($focus, equals: target)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.words)
                .submitLabel(.next)
        }
        .overlay(alignment: .top) {
            if isVisible {
                ntSuggestionCard {
                    ntSuggestionList(count: results.count) {
                        ForEach(results, id: \.name) { candidate in
                            Button {
                                pickStation(candidate.entry, target: target)
                            } label: {
                                ntStationSuggestionRow(candidate.entry, query: query)
                            }
                            .buttonStyle(SuggestionRowStyle())
                            .overlay(alignment: .bottom) {
                                if candidate.name != results.last?.name {
                                    ntSuggestionSeparator()
                                }
                            }
                        }
                    }
                }
                .padding(.top, NewTripMetrics.fieldHeight + NewTripMetrics.dropdownGap)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(
            .easeOut(duration: NewTripMetrics.searchAnimation),
            value: isVisible
        )
    }

    // MARK: Schedule

    @ViewBuilder
    private var scheduleSection: some View {
        if matchedTemplate != nil {
            scheduleTable
        } else if showsManualEditor {
            manualTable
        }
    }

    /// График — таблица: строка итогов, волосяные линии, строки 40, справа «Изменить».
    private var scheduleTable: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                scheduleHeaderLine
                    .font(Theme.Typo.caption)
                    .tracking(Theme.Metric.captionTracking)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .truncationMode(.tail)

                Spacer(minLength: 0)

                if !isEditingTimes {
                    Button("Изменить") {
                        beginTimeEditing()
                    }
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.accent)
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text("Изменить время"))
                }
            }
            .padding(.top, Theme.Space.xl)
            .padding(.bottom, Theme.Space.inline)

            Rule(color: Theme.Color.line, height: Theme.Metric.hairline)

            if isEditingTimes {
                editableRows
            } else {
                lockedRows
            }
        }
    }

    /// «ГРАФИК · N станций · X ч Y мин · Z км» — итоги той же строкой.
    private var scheduleHeaderLine: Text {
        Text("ГРАФИК")
            + Text(" · ")
            + scheduleFootlineText
    }

    @ViewBuilder
    private var lockedRows: some View {
        let stations = scheduleTrip?.stations ?? []
        ForEach(stations.indices, id: \.self) { index in
            let station = stations[index]
            HStack(spacing: Theme.Space.s) {
                Text(lockedTimeText(station))
                    .font(Theme.Typo.data)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
                    .frame(width: NewTripMetrics.timeColumn, alignment: .leading)

                Text(station.name)
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)

                if station.isTechnical {
                    Text("тех.")
                        .font(Theme.Typo.caption)
                        .textCase(.uppercase)
                        .tracking(Theme.Metric.captionTracking)
                        .foregroundStyle(Theme.Color.textTertiary)
                        .lineLimit(1)
                }

                if let glyph = lockedPlatformGlyph(station.platform) {
                    Image(systemName: glyph)
                        .font(Theme.Typo.caption2)
                        .foregroundStyle(Theme.Color.textTertiary)
                        .accessibilityLabel(lockedPlatformLabel(station.platform))
                }
            }
            .frame(height: NewTripMetrics.rowHeight)

            if index < stations.count - 1 {
                hairline
            }
        }
    }

    /// В колонке 44 — время выхода со станции; у конечной показываем прибытие.
    private func lockedTimeText(_ station: Station) -> String {
        ntTimeText(station.departure ?? station.arrival, timeZoneID: station.timeZoneID)
    }

    private func lockedPlatformGlyph(_ side: PlatformSide) -> String? {
        switch side {
        case .left: return "arrow.left"
        case .right: return "arrow.right"
        case .unknown: return nil
        }
    }

    private func lockedPlatformLabel(_ side: PlatformSide) -> LocalizedStringKey {
        switch side {
        case .left: return "Платформа слева"
        case .right: return "Платформа справа"
        case .unknown: return ""
        }
    }

    @ViewBuilder
    private var editableRows: some View {
        ForEach(editedStops.indices, id: \.self) { index in
            ScheduleStopEditRow(
                stop: $editedStops[index],
                isFirst: index == 0,
                isLast: index == editedStops.count - 1
            )
            .frame(height: NewTripMetrics.rowHeight)

            if index < editedStops.count - 1 {
                hairline
            }
        }

        Button("Вернуть данные графика") {
            restoreSchedule()
        }
        .font(Theme.Typo.footnote)
        .foregroundStyle(Theme.Color.accent)
        .buttonStyle(.plain)
        .frame(minHeight: Theme.Metric.rowHeight, alignment: .leading)
        .padding(.top, Theme.Space.s)
    }

    // MARK: Manual fallback

    /// Ручной маршрут — та же таблица: строки 44, волосяные линии, время компактными пикерами.
    private var manualTable: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel("ГРАФИК")
                .padding(.top, Theme.Space.xl)
                .padding(.bottom, Theme.Space.inline)

            Rule(color: Theme.Color.line, height: Theme.Metric.hairline)

            Text("Маршрут не найден в офлайн-графике")
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textSecondary)
                .padding(.top, Theme.Space.s)

            ForEach(manualStops.indices, id: \.self) { index in
                ManualStopRow(
                    stop: $manualStops[index],
                    isFirst: index == 0,
                    isLast: index == manualStops.count - 1,
                    canDelete: manualStops.count > 2,
                    isDragging: draggingManualID == manualStops[index].id,
                    dragOffset: manualDragOffset,
                    focus: $focus,
                    onDelete: { deleteManualStop(at: index) },
                    onDragChanged: { beginManualDrag(index: index, translation: $0) },
                    onDragEnded: { endManualDrag(index: index, translation: $0) }
                )
                .zIndex(manualRowZIndex(at: index))

                if index < manualStops.count - 1 {
                    hairline
                }
            }

            Button {
                addManualStop()
            } label: {
                HStack(spacing: Theme.Space.inline) {
                    Image(systemName: "plus")
                        .font(Theme.Typo.caption2.weight(.semibold))
                    Text("Добавить станцию")
                        .font(Theme.Typo.button)
                }
                .foregroundStyle(Theme.Color.accent)
                .frame(maxWidth: .infinity, minHeight: Theme.Metric.rowHeight, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    /// Подсказка открытого поля рисуется поверх следующих строк таблицы.
    private func manualRowZIndex(at index: Int) -> Double {
        guard manualStops.indices.contains(index) else { return 0 }
        let id = manualStops[index].id
        if draggingManualID == id { return 10 }
        if focus == .manual(id) { return 5 }
        return 0
    }

    // MARK: Footer

    private var footer: some View {
        Button("Начать рейс") {
            submit()
        }
        .buttonStyle(PrimaryButton())
        .disabled(!canStart)
        .padding(.horizontal, Theme.Space.screen)
        .padding(.top, Theme.Space.m)
        .padding(.bottom, Theme.Space.s)
        .frame(maxWidth: .infinity)
        .background(alignment: .bottom) {
            LinearGradient(
                colors: [Theme.Color.bg.opacity(0), Theme.Color.bg],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: NewTripMetrics.footerFade)
            .allowsHitTesting(false)
        }
    }

    // MARK: Chrome

    /// Секция документа: капс-заголовок, линия до края, поле под ним.
    private func section<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionLabel(title)
                .padding(.top, Theme.Space.xl)
                .padding(.bottom, Theme.Space.inline)

            Rule(color: Theme.Color.line, height: Theme.Metric.hairline)

            content()
                .padding(.top, Theme.Space.s)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Поле формы: 40 pt, радиус 8, утопленная заливка, линия 1 pt (по фокусу — accent).
    private func fieldChrome<Content: View>(
        focused: Bool = false,
        @ViewBuilder content: () -> Content
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
        return content()
            .font(Theme.Typo.body)
            .foregroundStyle(Theme.Color.textPrimary)
            .tint(Theme.Color.accent)
            .padding(.horizontal, Theme.Space.m)
            .frame(maxWidth: .infinity, minHeight: NewTripMetrics.fieldHeight, alignment: .leading)
            .background(shape.fill(Theme.Color.inset))
            .overlay(
                shape.strokeBorder(
                    focused ? Theme.Color.accent : Theme.Color.line,
                    lineWidth: 1
                )
            )
            .contentShape(shape)
    }

    /// Волосяная линия между строками таблицы.
    private var hairline: some View {
        Rule(color: Theme.Color.divider, height: Theme.Metric.hairline)
    }

    // MARK: Derived

    private var trimmedTrain: String {
        trainNumber.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var routeKey: String {
        "\(trainNumber)|\(fromQuery)|\(toQuery)"
    }

    /// Ключ пула: подсказки сужает только выбранная станция, а не недопечатанный текст.
    private var scopePoolKey: String {
        "\(resolvedFrom?.name ?? "")|\(resolvedTo?.name ?? "")"
    }

    private var isTrainDropdownVisible: Bool {
        focus == .train && !trainResults.isEmpty
    }

    /// Какие поезда вообще разрешены маршрутом: собранный один раз пул,
    /// либо полный указатель, когда маршрут не выбран.
    private var trainSearchPool: [NTTrainCandidate] {
        isTrainPoolScoped ? trainPool : NTTrainCatalog.candidates
    }

    private var showsTrainScopeEmpty: Bool {
        guard focus == .train, isScopeActive else { return false }
        guard trainResults.isEmpty else { return false }
        if isTrainPoolScoped && trainPool.isEmpty { return true }
        return !debouncedTrain.isEmpty
    }

    /// Поезд из графика: выбранный в подсказках или разрешённый по введённому номеру.
    private var selectedTrain: ScheduleTemplate? {
        if let pickedTrain, pickedTrain.trainNumber == trimmedTrain {
            return pickedTrain
        }
        guard trimmedTrain.count >= 2 else { return nil }
        return ScheduleCatalog.template(for: trimmedTrain)
    }

    /// Время отправления из графика в виде «ЧЧ:ММ» по часовому поясу первой станции.
    private var scheduleTimeText: String? {
        guard let template = selectedTrain else { return nil }
        return ntClockText(template.departureMinutes)
    }

    /// Держит `date` равным моменту отправления по выбранному дню и времени графика.
    private func syncScheduledDate() {
        guard let template = selectedTrain else { return }
        let trip = TripBuilder.makeTrip(template: template, departureDay: departureDay)
        if date != trip.startDate {
            date = trip.startDate
        }
    }

    private var showsTrainFootnote: Bool {
        guard !trimmedTrain.isEmpty else { return false }
        guard !isTrainDropdownVisible else { return false }
        guard !showsTrainScopeEmpty else { return false }
        return ScheduleCatalog.template(for: trimmedTrain) == nil
    }

    private func stationResults(for target: NewTripField) -> [NTStationCandidate] {
        switch target {
        case .from: return fromResults
        case .to: return toResults
        default: return []
        }
    }

    private func stationQuery(for target: NewTripField) -> String {
        target == .from ? debouncedFrom : debouncedTo
    }

    private var isManualFieldFocused: Bool {
        guard let focus else { return false }
        if case .manual = focus { return true }
        return false
    }

    private var resolvedFrom: StationEntry? {
        let query = fromQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        if let fromStation, fromStation.name == query { return fromStation }
        return ntStationEntry(named: query)
    }

    private var resolvedTo: StationEntry? {
        let query = toQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        if let toStation, toStation.name == query { return toStation }
        return ntStationEntry(named: query)
    }

    /// Пункт отправления, который сужает подсказки поездов и список «Куда».
    private var scopeFromName: String {
        resolvedFrom?.name ?? fromQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var scopeToName: String {
        resolvedTo?.name ?? toQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isScopeActive: Bool {
        !scopeFromName.isEmpty
    }

    private var hasToScope: Bool {
        !scopeToName.isEmpty
    }

    private var matchedTemplate: ScheduleTemplate? {
        guard let template = selectedTrain else { return nil }
        let from = resolvedFrom?.name ?? fromQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let to = resolvedTo?.name ?? toQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        // Пока маршрут не введён, показываем весь график найденного поезда.
        if from.isEmpty && to.isEmpty { return template }
        guard !from.isEmpty, !to.isEmpty else { return nil }
        return ScheduleCatalog.match(trainNumber: trimmedTrain, from: from, to: to)
    }

    private var showsManualEditor: Bool {
        guard matchedTemplate == nil else { return false }
        let from = fromQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let to = toQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return !from.isEmpty && !to.isEmpty
    }

    private var scheduleTrip: Trip? {
        guard let template = matchedTemplate else { return nil }
        return TripBuilder.makeTrip(template: template, departureDay: departureDay)
    }

    private var scheduleStationCount: Int {
        if isEditingTimes, !editedStops.isEmpty { return editedStops.count }
        return scheduleTrip?.stations.count ?? 0
    }

    private var scheduleDurationText: String {
        guard let trip = scheduleTrip,
              let first = trip.firstDeparture,
              let last = trip.lastArrival
        else { return "—" }

        let minutes = max(0, Int(last.timeIntervalSince(first) / 60))
        let hours = minutes / 60
        let remainder = minutes % 60
        if hours == 0 { return "\(remainder) мин" }
        if remainder == 0 { return "\(hours) ч" }
        return "\(hours) ч \(remainder) мин"
    }

    /// Итоговая строка под таблицей: «N станций · X ч Y мин · Z км».
    /// Километры появляются, только если геометрия маршрута их знает.
    private var scheduleFootlineText: Text {
        var text = Text("\(scheduleStationCount) \(ntStationWord(scheduleStationCount))")
            + Text(" · ")
            + Text(scheduleDurationText)

        if let kilometres = scheduleKilometresText {
            text = text + Text(" · ") + Text(kilometres)
        }
        return text
    }

    private var scheduleKilometresText: String? {
        guard let trip = scheduleTrip else { return nil }
        let kilometres = RouteGeometry.totalKilometres(RouteGeometry.coordinates(for: trip))
        guard kilometres > 0 else { return nil }
        return "\(Int(kilometres.rounded())) км"
    }

    private var canStart: Bool {
        buildTrip() != nil
    }

    // MARK: Search

    /// Копит нажатия: подсказки пересчитываются через 0,12 с после последнего символа.
    /// Очередной запрос отменяет предыдущий, набранный текст живёт в `@State`.
    private func scheduleSearch(field: NewTripField, query: String) {
        debounceItems[field]?.cancel()
        debounceItems[field] = nil

        guard focus == field else {
            clearResults(for: field)
            return
        }

        let trimmed = trimmedQuery(query)
        guard !trimmed.isEmpty else {
            // Пустой запрос гасит список сразу, без ожидания и остатков прошлого.
            clearResults(for: field)
            return
        }

        let screen = self
        let item = DispatchWorkItem {
            screen.applySearch(field: field, query: trimmed)
        }
        debounceItems[field] = item
        DispatchQueue.main.asyncAfter(
            deadline: .now() + NewTripMetrics.searchDebounce,
            execute: item
        )
    }

    /// Фильтр идёт по готовому пулу с дешёвой проверкой префикса; вьюха ничего не считает.
    private func applySearch(field: NewTripField, query: String) {
        guard currentQuery(for: field) == query else { return }

        switch field {
        case .train:
            debouncedTrain = query
            trainResults = ntFilterTrains(
                pool: trainSearchPool,
                query: query,
                limit: NewTripMetrics.trainSuggestionLimit
            )
        case .from:
            debouncedFrom = query
            fromResults = ntFilterStations(
                pool: stationPool,
                query: query,
                limit: NewTripMetrics.suggestionLimit
            )
        case .to:
            debouncedTo = query
            toResults = ntFilterStations(
                pool: toStationPool,
                query: query,
                limit: NewTripMetrics.suggestionLimit
            )
        case .manual:
            break
        }
    }

    private func currentQuery(for field: NewTripField) -> String {
        switch field {
        case .train: return trimmedQuery(trainNumber)
        case .from: return trimmedQuery(fromQuery)
        case .to: return trimmedQuery(toQuery)
        case .manual: return ""
        }
    }

    private func clearResults(for field: NewTripField) {
        debounceItems[field]?.cancel()
        debounceItems[field] = nil

        switch field {
        case .train:
            debouncedTrain = ""
            trainResults = []
        case .from:
            debouncedFrom = ""
            fromResults = []
        case .to:
            debouncedTo = ""
            toResults = []
        case .manual:
            break
        }
    }

    /// Смена поля: чужой список сбрасываем, своему сразу показываем готовый результат.
    private func focusChanged(to newFocus: NewTripField?) {
        if newFocus != .from { clearResults(for: .from) }
        if newFocus != .to { clearResults(for: .to) }
        if newFocus != .train { clearResults(for: .train) }

        switch newFocus {
        case .train: applySearch(field: .train, query: trimmedQuery(trainNumber))
        case .from: applySearch(field: .from, query: trimmedQuery(fromQuery))
        case .to: applySearch(field: .to, query: trimmedQuery(toQuery))
        case .manual, .none: break
        }
    }

    /// Пул пересобирается только когда меняется выбранная станция, не на каждый символ.
    private func rebuildScopePools() {
        let from = resolvedFrom?.name
        let to = resolvedTo?.name

        if let from, let to {
            trainPool = ScheduleCatalog
                .trains(from: from, to: to, limit: NewTripMetrics.scopeTrainLimit)
                .map { NTTrainCandidate(template: $0, includingStops: true) }
            toStationPool = reachableStations(from: from)
            isTrainPoolScoped = true
        } else if let from {
            trainPool = ScheduleCatalog
                .trains(from: from, limit: NewTripMetrics.scopeTrainLimit)
                .map { NTTrainCandidate(template: $0, includingStops: true) }
            toStationPool = reachableStations(from: from)
            isTrainPoolScoped = true
        } else {
            trainPool = []
            toStationPool = stationPool
            isTrainPoolScoped = false
        }

        // Открытое поле сразу получает подсказки под новый маршрут.
        switch focus {
        case .train: applySearch(field: .train, query: trimmedQuery(trainNumber))
        case .from: applySearch(field: .from, query: trimmedQuery(fromQuery))
        case .to: applySearch(field: .to, query: trimmedQuery(toQuery))
        case .manual, .none: break
        }
    }

    /// «Куда» при заданном «Откуда»: остановки после пункта отправления, свёрнутые один раз.
    private func reachableStations(from station: String) -> [NTStationCandidate] {
        let originKey = ntFolded(station)
        guard !originKey.isEmpty else { return stationPool }

        var seen = Set<String>()
        var result: [NTStationCandidate] = []

        let templates = ScheduleCatalog.trains(
            from: station,
            limit: NewTripMetrics.reachableTrainLimit
        )

        for template in templates {
            guard let originIndex = ntOriginIndex(in: template.stops, key: originKey) else { continue }
            for stop in template.stops[(originIndex + 1)...] {
                let foldedName = ntFolded(stop.name)
                guard !foldedName.isEmpty, seen.insert(foldedName).inserted else { continue }

                let entry = NTStationCatalog.byFoldedName[foldedName]
                    ?? StationEntry(name: stop.name, timeZoneID: stop.timeZoneID)
                result.append(NTStationCandidate(entry: entry))
            }
        }

        return result.sorted { $0.foldedName < $1.foldedName }
    }

    private func trimmedQuery(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: Actions

    private func pickTrain(_ template: ScheduleTemplate) {
        trainNumber = template.trainNumber
        pickedTrain = template

        if let first = template.stops.first {
            fromQuery = first.name
            fromStation = ntStationEntry(named: first.name)
        }

        if let last = template.stops.last {
            toQuery = last.name
            toStation = ntStationEntry(named: last.name)
        }

        // День остаётся тем, что выбрал пользователь; время берётся из графика.
        syncScheduledDate()

        focus = nil
        Haptics.selection()
    }

    private func pickStation(_ entry: StationEntry, target: NewTripField) {
        switch target {
        case .from:
            fromQuery = entry.name
            fromStation = entry
        case .to:
            toQuery = entry.name
            toStation = entry
        case .train, .manual:
            break
        }

        focus = nil
        Haptics.selection()
    }

    /// Снимает фильтр «Откуда» (крестик на плашке); «Куда» остаётся как есть.
    private func clearFromScope() {
        fromQuery = ""
        fromStation = nil
        focus = nil
        Haptics.selection()
    }

    private func beginTimeEditing() {
        guard let trip = scheduleTrip else { return }
        editedStops = trip.stations.map { station in
            ScheduleStationDraft(
                id: station.id,
                name: station.name,
                timeZoneID: station.timeZoneID,
                isTechnical: station.isTechnical,
                arrival: station.arrival ?? station.departure ?? now,
                departure: station.departure ?? station.arrival ?? now
            )
        }
        withAnimation(.easeOut(duration: NewTripMetrics.animation)) {
            isEditingTimes = true
        }
        focus = nil
        Haptics.selection()
    }

    private func restoreSchedule() {
        withAnimation(.easeOut(duration: NewTripMetrics.animation)) {
            isEditingTimes = false
        }
        editedStops = []
        Haptics.selection()
    }

    private func clearTimeEdits() {
        isEditingTimes = false
        editedStops = []
    }

    /// Тянем строку за ручку: подсвечиваем её и запоминаем, насколько ушли от места.
    private func beginManualDrag(index: Int, translation: CGFloat) {
        guard manualStops.indices.contains(index) else { return }
        if draggingManualID == nil {
            draggingManualID = manualStops[index].id
            Haptics.selection()
        }
        manualDragOffset = translation
    }

    /// Отпустили ручку: переносим строку на число строк, равное сдвигу в шагах 41 pt.
    private func endManualDrag(index: Int, translation: CGFloat) {
        defer {
            draggingManualID = nil
            manualDragOffset = 0
        }
        guard manualStops.indices.contains(index) else { return }
        let delta = Int((translation / NewTripMetrics.rowPitch).rounded())
        let target = max(0, min(manualStops.count - 1, index + delta))
        guard target != index else { return }

        let moved = manualStops.remove(at: index)
        manualStops.insert(moved, at: target)
        Haptics.selection()
    }

    private func deleteManualStop(at index: Int) {
        guard manualStops.indices.contains(index), manualStops.count > 2 else { return }
        manualStops.remove(at: index)
        Haptics.selection()
    }

    private func addManualStop() {
        let base = manualStops.last?.departure ?? date
        let arrival = base.addingTimeInterval(45 * 60)
        manualStops.append(
            ManualStationDraft(
                name: "",
                timeZoneID: manualStops.last?.timeZoneID ?? resolvedFrom?.timeZoneID ?? "Europe/Moscow",
                arrival: arrival,
                departure: arrival.addingTimeInterval(5 * 60)
            )
        )
        Haptics.selection()
    }

    private func syncManualStops() {
        let base = NewTripScreen.roundedTime(now)
        let fromName = resolvedFrom?.name ?? fromQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let toName = resolvedTo?.name ?? toQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let fromZone = resolvedFrom?.timeZoneID ?? "Europe/Moscow"
        let toZone = resolvedTo?.timeZoneID ?? fromZone

        manualStops = [
            ManualStationDraft(
                name: fromName,
                timeZoneID: fromZone,
                arrival: base,
                departure: base.addingTimeInterval(5 * 60)
            ),
            ManualStationDraft(
                name: toName,
                timeZoneID: toZone,
                arrival: base.addingTimeInterval(3 * 60 * 60),
                departure: base.addingTimeInterval(3 * 60 * 60 + 5 * 60)
            ),
        ]
    }

    private func submit() {
        guard let trip = buildTrip() else { return }
        focus = nil
        Haptics.impact()
        onStart(trip)
        dismiss()
    }

    // MARK: Build

    private func buildTrip() -> Trip? {
        if let template = matchedTemplate {
            if isEditingTimes {
                return editedTrip()
            }
            return TripBuilder.makeTrip(template: template, departureDay: departureDay)
        }
        return manualDraftTrip()
    }

    private func editedTrip() -> Trip? {
        guard editedStops.count >= 2 else { return nil }
        let lastIndex = editedStops.count - 1

        let stations: [Station] = editedStops.enumerated().map { pair in
            let index = pair.offset
            let stop = pair.element
            return Station(
                id: stop.id,
                name: stop.name,
                timeZoneID: stop.timeZoneID,
                arrival: index == 0 ? nil : stop.arrival,
                departure: index == lastIndex ? nil : stop.departure,
                platform: .unknown,
                note: nil,
                isTechnical: stop.isTechnical
            )
        }

        guard let first = stations.first else { return nil }
        let start = first.departure ?? first.arrival ?? date
        return Trip(trainNumber: trimmedTrain, startDate: start, stations: stations)
    }

    private func manualDraftTrip() -> Trip? {
        guard showsManualEditor else { return nil }
        guard !trimmedTrain.isEmpty else { return nil }
        guard manualStops.count >= 2 else { return nil }

        let calendar = Calendar.current
        var built: [Station] = []
        var previous: Date?

        for (index, row) in manualStops.enumerated() {
            let name = row.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { return nil }

            var arrival = ntCombine(day: date, time: row.arrival)
            var departure = ntCombine(day: date, time: row.departure)

            if let previous {
                if arrival < previous {
                    arrival = calendar.date(byAdding: .day, value: 1, to: arrival) ?? arrival
                }
                if departure < arrival {
                    departure = arrival
                }
            } else if departure < arrival {
                departure = arrival
            }
            previous = departure

            let isFirst = index == 0
            let isLast = index == manualStops.count - 1

            built.append(
                Station(
                    name: name,
                    timeZoneID: row.timeZoneID,
                    arrival: isFirst ? nil : arrival,
                    departure: isLast ? nil : departure,
                    platform: .unknown,
                    note: nil,
                    isTechnical: false
                )
            )
        }

        guard let first = built.first else { return nil }
        let start = first.departure ?? first.arrival ?? date
        return Trip(trainNumber: trimmedTrain, startDate: start, stations: built)
    }

    // MARK: Defaults

    private static func roundedTime(_ value: Date) -> Date {
        let calendar = Calendar.current
        var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: value)
        let minute = parts.minute ?? 0
        parts.minute = minute + (5 - minute % 5) % 5
        parts.second = 0
        return calendar.date(from: parts) ?? value
    }

    private static func initialManualStops(base: Date) -> [ManualStationDraft] {
        [
            ManualStationDraft(
                name: "",
                timeZoneID: "Europe/Moscow",
                arrival: base,
                departure: base.addingTimeInterval(5 * 60)
            ),
            ManualStationDraft(
                name: "",
                timeZoneID: "Europe/Moscow",
                arrival: base.addingTimeInterval(3 * 60 * 60),
                departure: base.addingTimeInterval(3 * 60 * 60 + 5 * 60)
            ),
        ]
    }
}

// MARK: - Editable schedule row

/// Строка правки графика: название слева, компактные пикеры времени справа.
private struct ScheduleStopEditRow: View {
    @Binding var stop: ScheduleStationDraft
    let isFirst: Bool
    let isLast: Bool

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            Text(stop.name)
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)

            if stop.isTechnical {
                Chip(text: "тех.", tone: .neutral)
            }

            Spacer(minLength: 0)

            if !isFirst {
                HourMinuteField(value: stop.arrival, label: "Прибытие") { newValue in
                    stop.arrival = stop.arrival.mergingTime(from: newValue)
                }
            }

            if !isLast {
                HourMinuteField(value: stop.departure, label: "Отправление") { newValue in
                    stop.departure = stop.departure.mergingTime(from: newValue)
                }
            }
        }
    }
}

// MARK: - Manual station row

/// Строка ручного маршрута: ручка переноса, название, компактные пикеры времени и удаление.
private struct ManualStopRow: View {
    @Binding var stop: ManualStationDraft
    let isFirst: Bool
    let isLast: Bool
    let canDelete: Bool
    let isDragging: Bool
    let dragOffset: CGFloat
    var focus: FocusState<NewTripField?>.Binding
    var onDelete: () -> Void
    var onDragChanged: (CGFloat) -> Void
    var onDragEnded: (CGFloat) -> Void

    @State private var debouncedName: String = ""
    @State private var rows: [NTStationCandidate] = []
    @State private var searchWork: DispatchWorkItem?

    private var isDropdownVisible: Bool {
        focus.wrappedValue == .manual(stop.id) && !rows.isEmpty
    }

    var body: some View {
        HStack(spacing: Theme.Space.s) {
            grip

            TextField("Название станции", text: $stop.name)
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .tint(Theme.Color.accent)
                .focused(focus, equals: .manual(stop.id))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.words)
                .submitLabel(.done)

            if !isFirst {
                HourMinuteField(value: stop.arrival, label: "Прибытие") { newValue in
                    stop.arrival = stop.arrival.mergingTime(from: newValue)
                }
            }

            if !isLast {
                HourMinuteField(value: stop.departure, label: "Отправление") { newValue in
                    stop.departure = stop.departure.mergingTime(from: newValue)
                }
            }

            if canDelete {
                Button {
                    onDelete()
                } label: {
                    Image(systemName: "minus")
                        .font(Theme.Typo.caption2.weight(.semibold))
                        .foregroundStyle(Theme.Color.textSecondary)
                        .frame(width: NewTripMetrics.gripWidth + Theme.Space.s, height: NewTripMetrics.rowHeight)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Удалить станцию"))
            }
        }
        .frame(height: NewTripMetrics.rowHeight)
        .background(Theme.Color.inset.opacity(isDragging ? 1 : 0))
        .offset(y: isDragging ? dragOffset : 0)
        .overlay(alignment: .top) {
            if isDropdownVisible {
                ntSuggestionCard {
                    ntSuggestionList(count: rows.count) {
                        ForEach(rows, id: \.name) { candidate in
                            Button {
                                stop.name = candidate.name
                                stop.timeZoneID = candidate.entry.timeZoneID
                                focus.wrappedValue = nil
                                Haptics.selection()
                            } label: {
                                ntStationSuggestionRow(candidate.entry, query: debouncedName)
                            }
                            .buttonStyle(SuggestionRowStyle())
                            .overlay(alignment: .bottom) {
                                if candidate.name != rows.last?.name {
                                    ntSuggestionSeparator()
                                }
                            }
                        }
                    }
                }
                .padding(.top, NewTripMetrics.rowHeight + NewTripMetrics.dropdownGap)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.easeOut(duration: NewTripMetrics.searchAnimation), value: isDropdownVisible)
        .onChangeCompat(of: stop.name) { scheduleSearch($0) }
        .onChangeCompat(of: focus.wrappedValue) { newValue in
            if newValue == .manual(stop.id) { scheduleSearch(stop.name) }
        }
    }

    /// Ручка переноса: тянем строку вверх/вниз, порядок меняется на отпускании.
    private var grip: some View {
        Image(systemName: "line.3.horizontal")
            .font(Theme.Typo.caption2)
            .foregroundStyle(Theme.Color.textTertiary)
            .frame(width: NewTripMetrics.gripWidth, height: NewTripMetrics.rowHeight)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        onDragChanged(value.translation.height)
                    }
                    .onEnded { value in
                        onDragEnded(value.translation.height)
                    }
            )
            .accessibilityLabel(Text("Переместить"))
    }

    private func scheduleSearch(_ value: String) {
        searchWork?.cancel()
        searchWork = nil

        guard focus.wrappedValue == .manual(stop.id) else {
            debouncedName = ""
            rows = []
            return
        }

        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            debouncedName = ""
            rows = []
            return
        }

        let screen = self
        let item = DispatchWorkItem { screen.applySearch(trimmed) }
        searchWork = item
        DispatchQueue.main.asyncAfter(
            deadline: .now() + NewTripMetrics.searchDebounce,
            execute: item
        )
    }

    private func applySearch(_ query: String) {
        guard stop.name.trimmingCharacters(in: .whitespacesAndNewlines) == query else { return }
        debouncedName = query
        rows = ntFilterStations(
            pool: NTStationCatalog.candidates,
            query: query,
            limit: NewTripMetrics.manualSuggestionLimit
        )
    }
}

// MARK: - Time field

/// Компактный пикер «ЧЧ:ММ» без видимой подписи: подпись живёт в accessibility.
private struct HourMinuteField: View {
    let value: Date
    let label: LocalizedStringKey
    let onChange: (Date) -> Void

    var body: some View {
        DatePicker(
            "",
            selection: Binding(get: { value }, set: onChange),
            displayedComponents: .hourAndMinute
        )
        .labelsHidden()
        .datePickerStyle(.compact)
        .environment(\.locale, Locale(identifier: "ru_RU"))
        .accessibilityLabel(label)
    }
}

// MARK: - Shared pieces

/// Выпадающий список подсказок: плоская panel-поверхность, радиус 8, линия 1 pt, без тени.
private func ntSuggestionCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
    return VStack(spacing: 0) {
        content()
    }
    .background(shape.fill(Theme.Color.surface2))
    .clipShape(shape)
    .overlay(shape.strokeBorder(Theme.Color.line, lineWidth: 1))
}

/// Список подсказок: до восьми строк высота «по содержимому», дальше — прокрутка.
@ViewBuilder
private func ntSuggestionList<Content: View>(
    count: Int,
    @ViewBuilder content: () -> Content
) -> some View {
    if count > NewTripMetrics.suggestionVisibleRows {
        ScrollView {
            VStack(spacing: 0) {
                content()
            }
        }
        .frame(height: NewTripMetrics.suggestionListHeight(count: count))
    } else {
        VStack(spacing: 0) {
            content()
        }
    }
}

private func ntSuggestionSeparator() -> some View {
    Rule(color: Theme.Color.divider, height: Theme.Metric.hairline)
        .padding(.leading, Theme.Space.xl)
}

private struct SuggestionRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                Theme.Color.surface3.opacity(configuration.isPressed ? 1 : 0)
            )
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private func ntStationSuggestionRow(_ entry: StationEntry, query: String) -> some View {
    HStack(spacing: Theme.Space.s) {
        ntHighlightedText(
            entry.name,
            query: query,
            font: Theme.Typo.body.weight(.semibold)
        )
        .lineLimit(1)

        Spacer(minLength: 0)

        Text("\(ntCityName(entry.timeZoneID)) \(ntZoneLabel(entry.timeZoneID))")
            .font(Theme.Typo.caption.monospaced())
            .foregroundStyle(Theme.Color.textTertiary)
            .lineLimit(1)
            .truncationMode(.head)
            .multilineTextAlignment(.trailing)
    }
    .padding(.horizontal, Theme.Space.xl)
    .frame(height: NewTripMetrics.suggestionRowHeight)
    .contentShape(Rectangle())
}

// MARK: - Search helpers

/// Текст подсказки: совпавшая часть — акцентом, остальное обычным цветом.
private func ntHighlightedText(
    _ text: String,
    query: String,
    font: Font,
    color: Color = Theme.Color.textPrimary
) -> Text {
    let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !needle.isEmpty,
          let range = text.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive])
    else {
        return Text(text)
            .font(font)
            .foregroundColor(color)
    }

    let head = String(text[..<range.lowerBound])
    let hit = String(text[range])
    let tail = String(text[range.upperBound...])

    return Text(head)
        .font(font)
        .foregroundColor(color) +
        Text(hit)
            .font(font)
            .foregroundColor(Theme.Color.accent) +
        Text(tail)
            .font(font)
            .foregroundColor(color)
}

/// Отбор поездов идёт по готовому пулу: сначала номер и начало слов маршрута,
/// затем вхождение. После сорока совпадений поиск останавливается.
private func ntFilterTrains(
    pool: [NTTrainCandidate],
    query: String,
    limit: Int
) -> [NTTrainCandidate] {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, limit > 0 else { return [] }

    let text = ntFolded(trimmed)
    let parts = ntTrainNumberParts(trimmed)
    let hasDigits = !parts.digits.isEmpty
    guard hasDigits || !text.isEmpty else { return [] }

    var matches: [(rank: Int, index: Int, candidate: NTTrainCandidate)] = []
    matches.reserveCapacity(NewTripMetrics.matchCap)
    var seen = Set<String>()

    for (index, candidate) in pool.enumerated() {
        if matches.count >= NewTripMetrics.matchCap { break }

        let rank: Int
        if hasDigits, candidate.digits == parts.digits {
            rank = parts.letterKey == nil || candidate.letterKey == parts.letterKey ? 0 : 1
        } else if hasDigits, candidate.digits.hasPrefix(parts.compact) {
            rank = 2
        } else if !text.isEmpty,
                  candidate.foldedRoute.hasPrefix(text) ||
                    candidate.words.contains(where: { $0.hasPrefix(text) }) {
            rank = 3
        } else if !text.isEmpty,
                  candidate.foldedRoute.contains(text) ||
                    candidate.foldedStops.contains(text) {
            rank = 4
        } else {
            continue
        }

        guard seen.insert(candidate.trainNumber).inserted else { continue }
        matches.append((rank: rank, index: index, candidate: candidate))
    }

    matches.sort { lhs, rhs in
        if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
        return lhs.index < rhs.index
    }

    return matches.prefix(limit).map { $0.candidate }
}

/// Отбор станций: начало названия, затем начало слова; тот же предел в сорок совпадений.
private func ntFilterStations(
    pool: [NTStationCandidate],
    query: String,
    limit: Int
) -> [NTStationCandidate] {
    let needle = ntFolded(query)
    guard needle.count >= 2, limit > 0 else { return [] }

    var matches: [(rank: Int, index: Int, candidate: NTStationCandidate)] = []
    matches.reserveCapacity(NewTripMetrics.matchCap)
    var seen = Set<String>()

    for (index, candidate) in pool.enumerated() {
        if matches.count >= NewTripMetrics.matchCap { break }
        guard !candidate.foldedName.isEmpty else { continue }

        let rank: Int
        if candidate.foldedName.hasPrefix(needle) {
            rank = 0
        } else if candidate.words.contains(where: { $0.hasPrefix(needle) }) {
            rank = 1
        } else {
            continue
        }

        guard seen.insert(candidate.foldedName).inserted else { continue }
        matches.append((rank: rank, index: index, candidate: candidate))
    }

    matches.sort { lhs, rhs in
        if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
        if lhs.candidate.name.count != rhs.candidate.name.count {
            return lhs.candidate.name.count < rhs.candidate.name.count
        }
        return lhs.index < rhs.index
    }

    return matches.prefix(limit).map { $0.candidate }
}

/// Станция по точному имени: один словарь вместо перебора всего каталога.
private func ntStationEntry(named name: String) -> StationEntry? {
    let key = ntFolded(name)
    guard !key.isEmpty else { return nil }
    return NTStationCatalog.byFoldedName[key]
}

/// Кириллические буквы, совпадающие с латинскими: «16a» находит «016А».
private let ntLatinLookalikes: [Character: Character] = [
    "А": "A", "В": "B", "С": "C", "Е": "E", "Н": "H", "І": "I",
    "Ј": "J", "К": "K", "М": "M", "О": "O", "Р": "P", "Ѕ": "S",
    "Т": "T", "У": "Y", "Х": "X",
]

private func ntTrainNumberParts(_ raw: String) -> NTTrainNumberParts {
    var digits = ""
    var suffix = ""
    var sawDigit = false

    for character in raw.uppercased() {
        if character.isNumber {
            digits.append(character)
            sawDigit = true
        } else if character.isLetter, sawDigit, suffix.count < 3 {
            suffix.append(character)
        }
    }

    guard !digits.isEmpty else {
        return NTTrainNumberParts(digits: "", compact: "", letterKey: nil)
    }

    var compact = digits
    while compact.count > 1, compact.first == "0" { compact.removeFirst() }

    var padded = digits
    while padded.count > 3, padded.first == "0" { padded.removeFirst() }
    while padded.count < 3 { padded = "0" + padded }

    return NTTrainNumberParts(
        digits: padded,
        compact: compact,
        letterKey: suffix.isEmpty ? nil : String(suffix.map { ntLatinLookalikes[$0] ?? $0 })
    )
}

// MARK: - Formatting

private let ntReferenceDate = Date(timeIntervalSince1970: 1_700_000_000)

private let ntTimeFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "ru_RU")
    formatter.dateFormat = "HH:mm"
    return formatter
}()

private let ntCityNames: [String: String] = [
    "Europe/Moscow": "Москва",
    "Europe/Kaliningrad": "Калининград",
    "Europe/Samara": "Самара",
    "Europe/Saratov": "Саратов",
    "Europe/Volgograd": "Волгоград",
    "Europe/Ulyanovsk": "Ульяновск",
    "Europe/Astrakhan": "Астрахань",
    "Europe/Kirov": "Киров",
    "Asia/Yekaterinburg": "Екатеринбург",
    "Asia/Omsk": "Омск",
    "Asia/Novosibirsk": "Новосибирск",
    "Asia/Barnaul": "Барнаул",
    "Asia/Tomsk": "Томск",
    "Asia/Krasnoyarsk": "Красноярск",
    "Asia/Irkutsk": "Иркутск",
    "Asia/Chita": "Чита",
    "Asia/Yakutsk": "Якутск",
    "Asia/Vladivostok": "Владивосток",
    "Asia/Magadan": "Магадан",
    "Asia/Sakhalin": "Южно-Сахалинск",
    "Asia/Kamchatka": "Петропавловск-Камчатский",
]

private func ntCityName(_ timeZoneID: String) -> String {
    if let city = ntCityNames[timeZoneID] { return city }
    return timeZoneID.split(separator: "/").last.map(String.init) ?? timeZoneID
}

private func ntZoneLabel(_ timeZoneID: String) -> String {
    let zone = TimeZone(identifier: timeZoneID) ?? TimeZone.current
    let seconds = zone.secondsFromGMT(for: ntReferenceDate)
    let hours = seconds / 3600
    let minutes = abs(seconds % 3600) / 60
    let sign = hours >= 0 ? "+" : "−"
    if minutes == 0 {
        return "UTC\(sign)\(abs(hours))"
    }
    return "UTC\(sign)\(abs(hours)):\(String(format: "%02d", minutes))"
}

/// «ЧЧ:ММ» из минут от полуночи.
private func ntClockText(_ minutes: Int) -> String {
    let normalized = ((minutes % 1440) + 1440) % 1440
    return String(format: "%02d:%02d", normalized / 60, normalized % 60)
}

/// Регистро- и диакритико-независимая форма имени станции.
private func ntFolded(_ text: String) -> String {
    text
        .trimmingCharacters(in: .whitespacesAndNewlines)
        .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
}

private func ntWords(_ name: String) -> [String] {
    name.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        .map { ntFolded(String($0)) }
        .filter { !$0.isEmpty }
}

/// Индекс остановки «Откуда» внутри шаблона: точное имя, иначе префикс от трёх знаков.
private func ntOriginIndex(in stops: [ScheduleStop], key: String) -> Int? {
    if let exact = stops.firstIndex(where: { ntFolded($0.name) == key }) { return exact }
    guard key.count >= 3 else { return nil }
    return stops.firstIndex(where: { ntFolded($0.name).hasPrefix(key) })
}

private func ntTimeText(_ value: Date?, timeZoneID: String) -> String {
    guard let value else { return "—" }
    ntTimeFormatter.timeZone = TimeZone(identifier: timeZoneID) ?? TimeZone.current
    return ntTimeFormatter.string(from: value)
}

private func ntStationWord(_ count: Int) -> String {
    let tens = count % 100
    if tens >= 11 && tens <= 14 { return "станций" }
    switch count % 10 {
    case 1: return "станция"
    case 2, 3, 4: return "станции"
    default: return "станций"
    }
}

private func ntCombine(day: Date, time: Date) -> Date {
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

private extension Date {
    /// Переносит часы и минуты из другого значения, сохраняя календарный день.
    func mergingTime(from other: Date) -> Date {
        let calendar = Calendar.current
        let time = calendar.dateComponents([.hour, .minute], from: other)

        var parts = calendar.dateComponents([.year, .month, .day, .second], from: self)
        parts.hour = time.hour
        parts.minute = time.minute
        return calendar.date(from: parts) ?? self
    }
}
