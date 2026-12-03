import SwiftUI
import Core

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
    static let inputHeight: CGFloat = 52
    static let manualInputHeight: CGFloat = 44
    static let dropdownGap: CGFloat = 4
    static let footerFade: CGFloat = 40
    static let animation: Double = 0.18
    static let timeColumn: CGFloat = 54
    static let suggestionLimit: Int = 8
    static let trainSuggestionLimit: Int = 8
    /// Сколько поездов по выбранной станции/маршруту берём для фильтра подсказок.
    static let scopeTrainLimit: Int = 40
    /// Глубина поиска по номеру внутри выбранного маршрута.
    static let scopeMatchLimit: Int = 200
    /// Сколько поездов из «Откуда» просматриваем для списка «Куда».
    static let reachableTrainLimit: Int = 200
    static let suggestionRowHeight: CGFloat = Theme.Metric.rowHeight
    /// Сколько строк показываем без прокрутки; дальше список фиксируется по высоте.
    static let suggestionVisibleRows: Int = 8
    static let suggestionCardPadding: CGFloat = 4
    static let suggestionSeparatorInset: CGFloat = 16
    static let separatorHeight: CGFloat = 1
    static let trainNumberColumn: CGFloat = 64
    static let border: CGFloat = 1

    /// Внутренняя высота списка без полей карточки: строки, но не больше восьми.
    static func suggestionListHeight(count: Int) -> CGFloat {
        CGFloat(min(count, suggestionVisibleRows)) * suggestionRowHeight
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
        .background(Theme.Color.bgBottom.ignoresSafeArea())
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
    }

    private var header: some View {
        HStack(spacing: Theme.Space.s) {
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

    private var scrollContent: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                // Порядок чтения: Откуда → Куда → Поезд → Дата.
                // Маршрут выбирается первым и сужает подсказки поездов.
                routeSection
                    .zIndex(hasStationSuggestions ? 4 : 0)

                trainSection
                    .zIndex(hasTrainSuggestions ? 3 : 0)

                dateSection

                scheduleSection
                    .zIndex(isManualFieldFocused ? 3 : 0)
            }
            .padding(.horizontal, Theme.Space.screen)
            .padding(.top, Theme.Space.xs)
            .padding(.bottom, Theme.Space.xxxl)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: Train

    private var trainSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("ПОЕЗД")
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
                    .padding(.leading, Theme.Space.xs)
            }
        }
    }

    private var trainField: some View {
        inputChrome {
            TextField("016А", text: $trainNumber)
                .focused($focus, equals: .train)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit { focus = nil }
        }
        .overlay(alignment: .top) {
            if hasTrainSuggestions {
                ntSuggestionCard {
                    ntSuggestionList(count: trainSuggestions.count) {
                        trainSuggestionRows
                    }
                }
                .padding(.top, NewTripMetrics.inputHeight + NewTripMetrics.dropdownGap)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.easeOut(duration: NewTripMetrics.animation), value: trainSuggestions.count)
    }

    @ViewBuilder
    private var trainSuggestionRows: some View {
        ForEach(trainSuggestions.indices, id: \.self) { index in
            let template = trainSuggestions[index]
            Button {
                pickTrain(template)
            } label: {
                trainSuggestionRow(template)
            }
            .buttonStyle(SuggestionRowStyle())
            .overlay(alignment: .bottom) {
                if index < trainSuggestions.count - 1 {
                    ntSuggestionSeparator()
                }
            }
        }
    }

    /// Подсказка: номер с буквой в моноширинном начертании, маршрут сноской, время отправления справа.
    private func trainSuggestionRow(_ template: ScheduleTemplate) -> some View {
        HStack(alignment: .center, spacing: Theme.Space.m) {
            Text(template.trainNumber)
                .font(Theme.Typo.headline.monospaced())
                .foregroundStyle(Theme.Color.textPrimary)
                .frame(width: NewTripMetrics.trainNumberColumn, alignment: .leading)

            Text(template.routeName)
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(1)

            Spacer(minLength: 0)

            Text(ntClockText(template.departureMinutes))
                .font(Theme.Typo.footnote.monospacedDigit())
                .foregroundStyle(Theme.Color.textTertiary)
        }
        .padding(.horizontal, NewTripMetrics.suggestionSeparatorInset)
        .frame(height: NewTripMetrics.suggestionRowHeight)
        .contentShape(Rectangle())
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
                    .frame(width: 22, height: 22)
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
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("ДАТА ОТПРАВЛЕНИЯ")

            if scheduleTimeText != nil {
                inputChrome {
                    DatePicker(
                        "",
                        selection: $departureDay,
                        displayedComponents: [.date]
                    )
                    .labelsHidden()
                    .datePickerStyle(.compact)
                    .environment(\.locale, Locale(identifier: "ru_RU"))
                }

                scheduledTimeRow
                    .padding(.top, Theme.Space.s)
            } else {
                inputChrome {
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
        }
    }

    private var scheduledTimeRow: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text("ОТПРАВЛЕНИЕ ПО ГРАФИКУ")
                .font(Theme.Typo.caption)
                .textCase(.uppercase)
                .tracking(0.6)
                .foregroundStyle(Theme.Color.textTertiary)

            Text(scheduleTimeText ?? "—")
                .font(Theme.Typo.time)
                .foregroundStyle(Theme.Color.textPrimary)

            Text("из графика РЖД")
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textTertiary)
        }
        .padding(.horizontal, Theme.Space.l)
        .padding(.vertical, Theme.Space.m)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
                .fill(Theme.Color.surface2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
                .strokeBorder(Theme.Color.stroke, lineWidth: NewTripMetrics.border)
        )
    }

    // MARK: Route

    private var routeSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionTitle("МАРШРУТ")

            stationField(
                title: "Откуда",
                text: $fromQuery,
                target: .from,
                suggestions: fromSuggestions
            )
            .zIndex(fromSuggestions.isEmpty ? 0 : 1)

            stationField(
                title: "Куда",
                text: $toQuery,
                target: .to,
                suggestions: toSuggestions
            )
            .padding(.top, Theme.Space.s)
        }
    }

    private func stationField(
        title: LocalizedStringKey,
        text: Binding<String>,
        target: NewTripField,
        suggestions: [StationEntry]
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text(title)
                .font(Theme.Typo.caption)
                .foregroundStyle(Theme.Color.textTertiary)
                .padding(.leading, Theme.Space.xs)

            inputChrome {
                TextField("Название станции", text: text)
                    .focused($focus, equals: target)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.words)
                    .submitLabel(.next)
            }
            .overlay(alignment: .top) {
                if !suggestions.isEmpty {
                    ntSuggestionCard {
                        ntSuggestionList(count: suggestions.count) {
                            ForEach(suggestions.indices, id: \.self) { index in
                                let entry = suggestions[index]
                                Button {
                                    pickStation(entry, target: target)
                                } label: {
                                    ntStationSuggestionRow(entry)
                                }
                                .buttonStyle(SuggestionRowStyle())
                                .overlay(alignment: .bottom) {
                                    if index < suggestions.count - 1 {
                                        ntSuggestionSeparator()
                                    }
                                }
                            }
                        }
                    }
                    .padding(.top, NewTripMetrics.inputHeight + NewTripMetrics.dropdownGap)
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
            .animation(.easeOut(duration: NewTripMetrics.animation), value: suggestions.count)
        }
    }

    // MARK: Schedule

    @ViewBuilder
    private var scheduleSection: some View {
        if let template = matchedTemplate {
            scheduleSummary(template)
        } else if showsManualEditor {
            manualEditor
        }
    }

    private func scheduleSummary(_ template: ScheduleTemplate) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s) {
                Text("Данные графика")
                    .font(Theme.Typo.caption)
                    .textCase(.uppercase)
                    .tracking(0.8)
                    .foregroundStyle(Theme.Color.textTertiary)

                Chip(text: "РЖД", tone: .accent)

                Spacer(minLength: 0)

                if !isEditingTimes {
                    Button("Изменить время") {
                        beginTimeEditing()
                    }
                    .font(Theme.Typo.footnote.weight(.semibold))
                    .foregroundStyle(Theme.Color.accent)
                    .buttonStyle(.plain)
                }
            }
            .padding(.top, Theme.Space.xl)
            .padding(.bottom, Theme.Space.s)
            .padding(.leading, Theme.Space.xs)

            scheduleCard

            Text("Данные графика РЖД · \(scheduleStationCount) \(ntStationWord(scheduleStationCount)) · \(scheduleDurationText)")
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textTertiary)
                .padding(.top, Theme.Space.s)
                .padding(.leading, Theme.Space.xs)
        }
    }

    private var scheduleCard: some View {
        VStack(spacing: 0) {
            if isEditingTimes {
                editableRows
            } else {
                lockedRows
            }
        }
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.Color.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Color.stroke, lineWidth: NewTripMetrics.border)
        )
    }

    @ViewBuilder
    private var lockedRows: some View {
        let stations = scheduleTrip?.stations ?? []
        ForEach(stations.indices, id: \.self) { index in
            let station = stations[index]
            HStack(alignment: .top, spacing: Theme.Space.m) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(ntTimeText(station.arrival, timeZoneID: station.timeZoneID))
                        .font(Theme.Typo.time)
                        .foregroundStyle(Theme.Color.textSecondary)
                    Text(ntTimeText(station.departure, timeZoneID: station.timeZoneID))
                        .font(Theme.Typo.footnote)
                        .foregroundStyle(Theme.Color.textTertiary)
                }
                .frame(width: NewTripMetrics.timeColumn, alignment: .trailing)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: Theme.Space.s) {
                        Text(station.name)
                            .font(Theme.Typo.body)
                            .foregroundStyle(Theme.Color.textPrimary)
                            .lineLimit(1)

                        if station.isTechnical {
                            Chip(text: "техническая", tone: .neutral)
                        }

                        Spacer(minLength: 0)
                    }

                    Text("\(ntCityName(station.timeZoneID)) \(ntZoneLabel(station.timeZoneID))")
                        .font(Theme.Typo.footnote)
                        .foregroundStyle(Theme.Color.textTertiary)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.m)

            if index < stations.count - 1 {
                Rectangle()
                    .fill(Theme.Color.separator)
                    .frame(height: NewTripMetrics.border)
                    .padding(.leading, Theme.Space.l)
            }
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
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.m)

            if index < editedStops.count - 1 {
                Rectangle()
                    .fill(Theme.Color.separator)
                    .frame(height: NewTripMetrics.border)
                    .padding(.leading, Theme.Space.l)
            }
        }

        Button("Вернуть данные графика") {
            restoreSchedule()
        }
        .font(Theme.Typo.footnote.weight(.semibold))
        .foregroundStyle(Theme.Color.accent)
        .buttonStyle(.plain)
        .padding(.horizontal, Theme.Space.l)
        .padding(.top, Theme.Space.s)
        .padding(.bottom, Theme.Space.l)
    }

    // MARK: Manual fallback

    private var manualEditor: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Маршрут не найден в офлайн-графике")
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textSecondary)
                .padding(.top, Theme.Space.xl)
                .padding(.bottom, Theme.Space.s)
                .padding(.leading, Theme.Space.xs)

            VStack(spacing: Theme.Space.s) {
                ForEach(manualStops.indices, id: \.self) { index in
                    ManualStopRow(
                        stop: $manualStops[index],
                        isFirst: index == 0,
                        isLast: index == manualStops.count - 1,
                        focus: $focus
                    )
                }
            }

            Button {
                addManualStop()
            } label: {
                Label("Добавить станцию", systemImage: "plus")
            }
            .buttonStyle(GhostButton())
            .padding(.top, Theme.Space.s)
        }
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

    // MARK: Chrome

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(Theme.Typo.caption)
            .textCase(.uppercase)
            .tracking(0.8)
            .foregroundStyle(Theme.Color.textTertiary)
            .padding(.top, Theme.Space.xl)
            .padding(.bottom, Theme.Space.s)
            .padding(.leading, Theme.Space.xs)
    }

    private func inputChrome<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .font(Theme.Typo.body)
            .foregroundStyle(Theme.Color.textPrimary)
            .tint(Theme.Color.accent)
            .padding(.horizontal, Theme.Space.l)
            .frame(maxWidth: .infinity, minHeight: NewTripMetrics.inputHeight, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
                    .fill(Theme.Color.surface2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
                    .strokeBorder(Theme.Color.stroke, lineWidth: NewTripMetrics.border)
            )
            .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous))
    }

    // MARK: Derived

    private var trimmedTrain: String {
        trainNumber.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var routeKey: String {
        "\(trainNumber)|\(fromQuery)|\(toQuery)"
    }

    /// Поезда, разрешённые выбранным маршрутом: только «Откуда», «Откуда→Куда»
    /// или `nil`, когда фильтра нет и работает весь график.
    private var scopedTemplates: [ScheduleTemplate]? {
        if hasToScope {
            return ScheduleCatalog.trains(
                from: scopeFromName,
                to: scopeToName,
                limit: NewTripMetrics.scopeTrainLimit
            )
        }
        if isScopeActive {
            return ScheduleCatalog.trains(
                from: scopeFromName,
                limit: NewTripMetrics.scopeTrainLimit
            )
        }
        return nil
    }

    private var trainSuggestions: [ScheduleTemplate] {
        guard focus == .train else { return [] }
        let query = trimmedTrain

        if let pool = scopedTemplates {
            guard !query.isEmpty else {
                return Array(pool.prefix(NewTripMetrics.trainSuggestionLimit))
            }
            let allowed = Set(pool.map { $0.trainNumber })
            let matches = ScheduleCatalog.suggestTrains(
                query,
                limit: NewTripMetrics.scopeMatchLimit
            )
            return Array(
                matches
                    .filter { allowed.contains($0.trainNumber) }
                    .prefix(NewTripMetrics.trainSuggestionLimit)
            )
        }

        guard !query.isEmpty else { return [] }
        return ScheduleCatalog.suggestTrains(query, limit: NewTripMetrics.trainSuggestionLimit)
    }

    private var hasTrainSuggestions: Bool {
        !trainSuggestions.isEmpty
    }

    private var showsTrainScopeEmpty: Bool {
        guard focus == .train, isScopeActive else { return false }
        guard !hasTrainSuggestions else { return false }
        if let pool = scopedTemplates, pool.isEmpty { return true }
        return !trimmedTrain.isEmpty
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
        guard !hasTrainSuggestions else { return false }
        guard !showsTrainScopeEmpty else { return false }
        return ScheduleCatalog.template(for: trimmedTrain) == nil
    }

    private var fromSuggestions: [StationEntry] {
        stationSuggestions(for: fromQuery, target: .from)
    }

    private var toSuggestions: [StationEntry] {
        stationSuggestions(for: toQuery, target: .to)
    }

    private func stationSuggestions(for query: String, target: NewTripField) -> [StationEntry] {
        guard focus == target else { return [] }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }
        if target == .to, isScopeActive {
            return reachableStationSuggestions(from: scopeFromName, matching: trimmed)
        }
        return StationCatalog.suggest(trimmed, limit: NewTripMetrics.suggestionLimit)
    }

    /// «Куда» при заданном «Откуда»: только остановки, идущие после пункта отправления.
    private func reachableStationSuggestions(from station: String, matching query: String) -> [StationEntry] {
        let originKey = ntFolded(station)
        let needle = ntFolded(query)
        guard !originKey.isEmpty, !needle.isEmpty else { return [] }

        var seen = Set<String>()
        var result: [StationEntry] = []

        let templates = ScheduleCatalog.trains(
            from: station,
            limit: NewTripMetrics.reachableTrainLimit
        )

        for template in templates {
            guard let originIndex = ntOriginIndex(in: template.stops, key: originKey) else { continue }
            for stop in template.stops[(originIndex + 1)...] {
                let key = ntFolded(stop.name)
                guard !key.isEmpty, !seen.contains(key) else { continue }
                let matches = key.hasPrefix(needle)
                    || ntWords(stop.name).contains(where: { $0.hasPrefix(needle) })
                guard matches else { continue }

                seen.insert(key)
                result.append(
                    StationCatalog.exact(stop.name)
                        ?? StationEntry(name: stop.name, timeZoneID: stop.timeZoneID)
                )
                if result.count >= NewTripMetrics.suggestionLimit { return result }
            }
        }

        return result
    }

    private var hasStationSuggestions: Bool {
        !fromSuggestions.isEmpty || !toSuggestions.isEmpty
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
        return StationCatalog.exact(query)
    }

    private var resolvedTo: StationEntry? {
        let query = toQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return nil }
        if let toStation, toStation.name == query { return toStation }
        return StationCatalog.exact(query)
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

    private var canStart: Bool {
        buildTrip() != nil
    }

    // MARK: Actions

    private func pickTrain(_ template: ScheduleTemplate) {
        trainNumber = template.trainNumber
        pickedTrain = template

        if let first = template.stops.first {
            fromQuery = first.name
            fromStation = StationCatalog.exact(first.name)
        }

        if let last = template.stops.last {
            toQuery = last.name
            toStation = StationCatalog.exact(last.name)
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

private struct ScheduleStopEditRow: View {
    @Binding var stop: ScheduleStationDraft
    let isFirst: Bool
    let isLast: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            HStack(spacing: Theme.Space.s) {
                Text(stop.name)
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)

                if stop.isTechnical {
                    Chip(text: "техническая", tone: .neutral)
                }

                Spacer(minLength: 0)
            }

            HStack(spacing: Theme.Space.l) {
                if !isFirst {
                    HourMinuteField(title: "Прибытие", value: stop.arrival) { newValue in
                        stop.arrival = stop.arrival.mergingTime(from: newValue)
                    }
                }

                if !isLast {
                    HourMinuteField(title: "Отправление", value: stop.departure) { newValue in
                        stop.departure = stop.departure.mergingTime(from: newValue)
                    }
                }
            }
        }
    }
}

// MARK: - Manual station row

private struct ManualStopRow: View {
    @Binding var stop: ManualStationDraft
    let isFirst: Bool
    let isLast: Bool
    var focus: FocusState<NewTripField?>.Binding

    private var trimmedName: String {
        stop.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var suggestions: [StationEntry] {
        guard focus.wrappedValue == .manual(stop.id) else { return [] }
        guard trimmedName.count >= 2 else { return [] }
        return StationCatalog.suggest(trimmedName, limit: 6)
    }

    private var resolved: StationEntry? {
        StationCatalog.exact(trimmedName)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            stationInput

            if let resolved {
                HStack(spacing: Theme.Space.s) {
                    Chip(text: "\(ntCityName(resolved.timeZoneID)) \(ntZoneLabel(resolved.timeZoneID))")
                    Spacer(minLength: 0)
                }
            }

            HStack(spacing: Theme.Space.l) {
                if !isFirst {
                    HourMinuteField(title: "Прибытие", value: stop.arrival) { newValue in
                        stop.arrival = stop.arrival.mergingTime(from: newValue)
                    }
                }

                if !isLast {
                    HourMinuteField(title: "Отправление", value: stop.departure) { newValue in
                        stop.departure = stop.departure.mergingTime(from: newValue)
                    }
                }
            }
        }
        .padding(Theme.Space.l)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Theme.Color.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(Theme.Color.stroke, lineWidth: NewTripMetrics.border)
        )
        .zIndex(suggestions.isEmpty ? 0 : 1)
    }

    private var stationInput: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Название станции", text: $stop.name)
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .tint(Theme.Color.accent)
                .focused(focus, equals: .manual(stop.id))
                .autocorrectionDisabled()
                .textInputAutocapitalization(.words)
                .submitLabel(.done)
        }
        .padding(.horizontal, Theme.Space.m)
        .frame(
            maxWidth: .infinity,
            minHeight: NewTripMetrics.manualInputHeight,
            alignment: .leading
        )
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
                .fill(Theme.Color.surface2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
                .strokeBorder(Theme.Color.stroke, lineWidth: NewTripMetrics.border)
        )
        .overlay(alignment: .top) {
            if !suggestions.isEmpty {
                ntSuggestionCard {
                    ntSuggestionList(count: suggestions.count) {
                        ForEach(suggestions.indices, id: \.self) { index in
                            let entry = suggestions[index]
                            Button {
                                stop.name = entry.name
                                stop.timeZoneID = entry.timeZoneID
                                focus.wrappedValue = nil
                                Haptics.selection()
                            } label: {
                                ntStationSuggestionRow(entry)
                            }
                            .buttonStyle(SuggestionRowStyle())
                            .overlay(alignment: .bottom) {
                                if index < suggestions.count - 1 {
                                    ntSuggestionSeparator()
                                }
                            }
                        }
                    }
                }
                .padding(.top, NewTripMetrics.manualInputHeight + NewTripMetrics.dropdownGap)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.easeOut(duration: NewTripMetrics.animation), value: suggestions.count)
    }
}

// MARK: - Time field

private struct HourMinuteField: View {
    let title: LocalizedStringKey
    let value: Date
    let onChange: (Date) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(Theme.Typo.caption)
                .textCase(.uppercase)
                .tracking(0.6)
                .foregroundStyle(Theme.Color.textTertiary)

            DatePicker(
                "",
                selection: Binding(get: { value }, set: onChange),
                displayedComponents: .hourAndMinute
            )
            .labelsHidden()
            .datePickerStyle(.compact)
            .environment(\.locale, Locale(identifier: "ru_RU"))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Shared pieces

private func ntSuggestionCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
    VStack(spacing: 0) {
        content()
    }
    .padding(.vertical, NewTripMetrics.suggestionCardPadding)
    .background(
        RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
            .fill(Theme.Color.surface2)
    )
    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous))
    .overlay(
        RoundedRectangle(cornerRadius: Theme.Radius.md, style: .continuous)
            .strokeBorder(Theme.Color.stroke, lineWidth: NewTripMetrics.border)
    )
    .shadow(color: Theme.Color.heroShadow, radius: 16, x: 0, y: 8)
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
    Rectangle()
        .fill(Theme.Color.separator)
        .frame(height: NewTripMetrics.separatorHeight)
        .padding(.leading, NewTripMetrics.suggestionSeparatorInset)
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

private func ntStationSuggestionRow(_ entry: StationEntry) -> some View {
    HStack(spacing: Theme.Space.m) {
        Text(entry.name)
            .font(Theme.Typo.subhead.weight(.medium))
            .foregroundStyle(Theme.Color.textPrimary)
            .lineLimit(1)

        Spacer(minLength: 0)

        Text("\(ntCityName(entry.timeZoneID)) \(ntZoneLabel(entry.timeZoneID))")
            .font(Theme.Typo.caption2)
            .foregroundStyle(Theme.Color.textTertiary)
            .lineLimit(1)
    }
    .padding(.horizontal, NewTripMetrics.suggestionSeparatorInset)
    .frame(height: NewTripMetrics.suggestionRowHeight)
    .contentShape(Rectangle())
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
