import Charts
import SwiftUI
import Core

// MARK: - Metrics

private enum HistoryMetrics {
    static let chartHeight: CGFloat = 48
    static let chartBars = 8
    static let chartBarWidth: CGFloat = 2
    static let chartAccentOpacity: Double = 0.6
    static let searchHeight: CGFloat = 40
    static let searchIcon: CGFloat = 14
    static let searchClearIcon: CGFloat = 12
    static let searchClearHit: CGFloat = 24
    static let border: CGFloat = 1
}

// MARK: - Screen

/// История — компактный список завершённых рейсов: по тихой карточке на рейс,
/// сгруппированных по месяцам. Сверху — тихий блок задержек.
struct HistoryScreen: View {
    /// Как показана история: вкладкой корня или шторкой из настроек.
    enum Presentation {
        /// Полный экран: свой `NavigationStack` и крупный заголовок.
        case tab
        /// Шторка: без навигации, компактная строка с «Готово».
        case sheet
    }

    @EnvironmentObject private var store: TripStore
    @Environment(\.dismiss) private var dismiss

    private let presentation: Presentation

    @State private var query = ""
    @State private var delayFilter: HistoryDelayFilter = .all
    @State private var shareURL: URL?
    @State private var isShareFailed = false

    init(presentation: Presentation = .tab) {
        self.presentation = presentation
    }

    var body: some View {
        Group {
            switch presentation {
            case .tab:
                tabLayout
            case .sheet:
                sheetLayout
            }
        }
    }

    // MARK: Layouts

    /// Вкладка: крупный заголовок навигации, контент под ним — как было.
    private var tabLayout: some View {
        NavigationStack {
            scroller(topPadding: Theme.Space.s)
                .screenBackground()
                .navigationTitle("История")
                .navigationBarTitleDisplayMode(.large)
                .appNavBarBackground()
                .task(id: store.history.count) {
                    await prepareShareFile()
                }
        }
    }

    /// Шторка: закреплённая строка «История» / «Готово» над прокруткой.
    private var sheetLayout: some View {
        VStack(spacing: 0) {
            sheetHeader

            Rule(color: Theme.Color.borderSubtle, height: Theme.Metric.hairline)

            scroller(topPadding: Theme.Space.screen)
                .scrollIndicators(.hidden)
        }
        .task(id: store.history.count) {
            await prepareShareFile()
        }
    }

    /// Компактная шапка шторки: h2 слева, акцентное «Готово» справа.
    private var sheetHeader: some View {
        HStack(spacing: Theme.Space.s) {
            Text("История")
                .font(Theme.Typo.title1)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: Theme.Space.s)

            Button {
                dismiss()
            } label: {
                Text("Готово")
                    .font(Theme.Typo.button)
                    .foregroundStyle(Theme.Color.accent)
                    .frame(
                        minWidth: Theme.Metric.buttonHeight,
                        minHeight: Theme.Metric.buttonHeight
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, Theme.Space.screen)
        .padding(.top, Theme.Space.m)
        .padding(.bottom, Theme.Space.s)
    }

    // MARK: Scroll content

    /// Общее тело прокрутки: пустое состояние либо шапка, график и месяцы.
    private func scroller(topPadding: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.xxl) {
                if store.history.isEmpty {
                    emptyState
                } else {
                    header
                    if filteredRecords.isEmpty {
                        noResultsState
                    } else {
                        chartBlock
                        ForEach(groups) { group in
                            monthSection(group)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Space.screen)
            .padding(.top, topPadding)
            .padding(.bottom, Theme.Space.xxxl)
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            summaryLine
            HistorySearchField(text: $query)
            HStack(spacing: Theme.Space.s) {
                SegmentedBar(
                    items: HistoryDelayFilter.allCases,
                    selection: $delayFilter,
                    floating: false
                ) { $0.title }

                shareControl
            }

            if isShareFailed {
                Text("Не удалось подготовить файл")
                    .font(Theme.Typo.caption)
                    .foregroundStyle(Theme.Color.warning)
            }
        }
    }

    // MARK: Share

    @ViewBuilder
    private var shareControl: some View {
        if let shareURL {
            ShareLink(item: shareURL, preview: SharePreview("История рейсов")) {
                shareIcon
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Поделиться историей"))
        } else {
            Button {
                Task { await prepareShareFile() }
            } label: {
                shareIcon
            }
            .buttonStyle(.plain)
            .disabled(store.history.isEmpty)
            .accessibilityLabel(Text("Поделиться историей"))
        }
    }

    private var shareIcon: some View {
        Image(systemName: "square.and.arrow.up")
            .font(.system(size: 17, weight: .medium))
            .foregroundStyle(Theme.Color.textSecondary)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    /// CSV собирается в Task, а не на каждом рендере списка.
    @MainActor
    private func prepareShareFile() async {
        guard !store.history.isEmpty else {
            shareURL = nil
            isShareFailed = false
            return
        }

        let url = try? HistoryCSV.fileURL(records: store.history, now: store.now)
        guard !Task.isCancelled else { return }

        shareURL = url
        isShareFailed = url == nil
    }

    private var summaryLine: some View {
        let filtered = filteredRecords
        return HStack(spacing: Theme.Space.s) {
            Text(verbatim: countText(filteredCount: filtered.count, totalCount: store.history.count))

            if !filtered.isEmpty {
                Text(verbatim: "·")
                    .accessibilityHidden(true)

                Text("Средняя задержка \(TripFormat.signedMinutes(averageDelay(filtered)))")
            }
        }
        .font(Theme.Typo.footnote)
        .foregroundStyle(Theme.Color.textSecondary)
    }

    private func countText(filteredCount: Int, totalCount: Int) -> String {
        let noun = HistoryPlural.trip(totalCount)
        if filteredCount == totalCount {
            return "\(totalCount) \(noun)"
        }
        return String(localized: "\(filteredCount) из \(totalCount) \(noun)")
    }

    private func averageDelay(_ records: [TripRecord]) -> Int {
        guard !records.isEmpty else { return 0 }
        let total = records.reduce(0) { $0 + $1.delayMinutes }
        return Int((Double(total) / Double(records.count)).rounded())
    }

    // MARK: Filtering

    private var filteredRecords: [TripRecord] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.history.filter { record in
            delayFilter.matches(record)
                && (needle.isEmpty || matchesQuery(record, query: needle))
        }
    }

    private func matchesQuery(_ record: TripRecord, query: String) -> Bool {
        let stations = record.trip.stations
        let fields = [
            record.trip.trainNumber,
            stations.first?.name ?? "",
            stations.last?.name ?? "",
            record.trip.routeTitle
        ]
        return fields.contains { field in
            !field.isEmpty
                && field.range(
                    of: query,
                    options: [.caseInsensitive, .diacriticInsensitive]
                ) != nil
        }
    }

    private func resetFilters() {
        query = ""
        delayFilter = .all
    }

    private var noResultsState: some View {
        VStack(spacing: Theme.Space.s) {
            Text("Ничего не найдено")
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textSecondary)
                .multilineTextAlignment(.center)

            Button("Сбросить фильтры") {
                resetFilters()
            }
            .font(Theme.Typo.subhead.weight(.semibold))
            .foregroundStyle(Theme.Color.primary)
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Space.xl)
    }

    // MARK: Chart

    private var chartBlock: some View {
        let points = delayPoints
        return Panel {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                Text("Задержки за 8 рейсов")
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textSecondary)

                Chart {
                    ForEach(points) { point in
                        BarMark(
                            x: .value("Рейс", String(point.id)),
                            y: .value("Отставание", point.minutes),
                            width: .fixed(HistoryMetrics.chartBarWidth)
                        )
                        .foregroundStyle(
                            Theme.Color.accent.opacity(HistoryMetrics.chartAccentOpacity)
                        )
                    }
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
                .chartLegend(.hidden)
                .frame(height: HistoryMetrics.chartHeight)
                .accessibilityHidden(true)
            }
        }
    }

    private var delayPoints: [DelayPoint] {
        let recent = filteredRecords
            .sorted { $0.endedAt < $1.endedAt }
            .suffix(HistoryMetrics.chartBars)
        return recent.enumerated().map { index, record in
            DelayPoint(id: index, minutes: max(0, record.delayMinutes))
        }
    }

    // MARK: Empty

    private var emptyState: some View {
        VStack(spacing: Theme.Space.s) {
            Image(systemName: "clock.arrow.circlepath")
                .font(Theme.Typo.largeTitle)
                .foregroundStyle(Theme.Color.textTertiary)
                .accessibilityHidden(true)

            Text("Пока пусто")
                .font(Theme.Typo.title)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)

            Text("Завершённые рейсы появятся здесь")
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Theme.Space.xxxl)
    }

    // MARK: Groups

    private var groups: [HistoryGroup] {
        let calendar = Calendar.current
        let sorted = filteredRecords.sorted { $0.endedAt > $1.endedAt }

        var order: [Int] = []
        var buckets: [Int: [TripRecord]] = [:]

        for record in sorted {
            let components = calendar.dateComponents([.year, .month], from: record.endedAt)
            let key = (components.year ?? 0) * 100 + (components.month ?? 0)
            if buckets[key] == nil {
                order.append(key)
            }
            buckets[key, default: []].append(record)
        }

        return order.compactMap { key in
            guard let records = buckets[key], let first = records.first else { return nil }
            return HistoryGroup(
                id: key,
                title: HistoryMonth.title(first.endedAt),
                records: records
            )
        }
    }

    private func monthSection(_ group: HistoryGroup) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.l) {
            VStack(alignment: .leading, spacing: Theme.Space.s) {
                Text(group.title)
                    .font(Theme.Typo.sectionTitle)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .accessibilityAddTraits(.isHeader)

                Rule(color: Theme.Color.borderSubtle, height: Theme.Metric.hairline)
            }

            VStack(spacing: Theme.Space.gap) {
                ForEach(group.records) { record in
                    HistoryTripCard(record: record)
                        .contentShape(Rectangle())
                        .contextMenu {
                            Button(role: .destructive) {
                                delete(record)
                            } label: {
                                Label("Удалить", systemImage: "trash")
                            }
                        }
                }
            }
        }
    }

    private func delete(_ record: TripRecord) {
        guard let index = store.history.firstIndex(where: { $0.id == record.id }) else { return }
        store.deleteHistory(at: IndexSet(integer: index))
    }
}

// MARK: - Search field

/// Поиск по истории: утопленное поле 40pt, лупа слева, очистка справа.
private struct HistorySearchField: View {
    @Binding var text: String
    @FocusState private var isFocused: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.field, style: .continuous)

        HStack(spacing: Theme.Space.s) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: HistoryMetrics.searchIcon))
                .foregroundStyle(Theme.Color.textTertiary)
                .accessibilityHidden(true)

            TextField(LocalizedStringKey("Поезд или станция"), text: $text)
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .tint(Theme.Color.primary)
                .focused($isFocused)
                .submitLabel(.search)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit { isFocused = false }

            if !text.isEmpty {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: HistoryMetrics.searchClearIcon, weight: .semibold))
                        .foregroundStyle(Theme.Color.textTertiary)
                        .frame(
                            width: HistoryMetrics.searchClearHit,
                            height: HistoryMetrics.searchClearHit
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Очистить поиск"))
            }
        }
        .padding(.horizontal, Theme.Space.l)
        .frame(
            maxWidth: .infinity,
            minHeight: HistoryMetrics.searchHeight,
            alignment: .leading
        )
        .background(shape.fill(Theme.Color.inset))
        .overlay(shape.strokeBorder(Theme.Color.outlineVariant, lineWidth: HistoryMetrics.border))
    }
}

// MARK: - Models

private struct DelayPoint: Identifiable {
    let id: Int
    let minutes: Int
}

private struct HistoryGroup: Identifiable {
    let id: Int
    let title: String
    let records: [TripRecord]
}

/// Сегмент фильтра по задержке: отрицательная задержка считается «по графику».
private enum HistoryDelayFilter: String, CaseIterable, Hashable {
    case all
    case late
    case onTime

    var title: String {
        switch self {
        case .all: return "Все"
        case .late: return "С задержкой"
        case .onTime: return "По графику"
        }
    }

    func matches(_ record: TripRecord) -> Bool {
        switch self {
        case .all: return true
        case .late: return record.delayMinutes > 0
        case .onTime: return record.delayMinutes <= 0
        }
    }
}

// MARK: - Plurals

/// Русские формы счётчика станций в строке истории.
private enum HistoryPlural {
    static func station(_ count: Int) -> String {
        let last = count % 10
        let lastTwo = count % 100
        if last == 1 && lastTwo != 11 { return "станция" }
        if (2...4).contains(last) && !(12...14).contains(lastTwo) { return "станции" }
        return "станций"
    }

    static func trip(_ count: Int) -> String {
        let last = count % 10
        let lastTwo = count % 100
        if last == 1 && lastTwo != 11 { return String(localized: "рейс") }
        if (2...4).contains(last) && !(12...14).contains(lastTwo) {
            return String(localized: "рейса")
        }
        return String(localized: "рейсов")
    }
}

// MARK: - Month title

@MainActor
private enum HistoryMonth {
    static let formatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "LLLL yyyy"
        return formatter
    }()

    /// «Декабрь 2026»: предложение с заглавной, без капса.
    static func title(_ date: Date) -> String {
        let raw = formatter.string(from: date)
        guard let first = raw.first else { return raw }
        return first.uppercased() + raw.dropFirst()
    }
}

// MARK: - Trip card

/// Тихая карточка рейса: номер и дата, маршрут со стрелкой,
/// снизу — число станций, время отправления/прибытия и статус.
private struct HistoryTripCard: View {
    let record: TripRecord

    private var stationCount: Int {
        record.trip.stations.count
    }

    private var delayTone: ChipTone {
        record.delayMinutes > 0 ? .late : .ok
    }

    private var dateText: String {
        let zone = record.trip.stations.last?.timeZone ?? .current
        return TripFormat.shortDate(record.endedAt, in: zone)
    }

    private var stationLabel: String {
        "\(stationCount) \(HistoryPlural.station(stationCount))"
    }

    private var routeNames: [String] {
        record.trip.stations.map(\.name).filter { !$0.isEmpty }
    }

    private var departureTime: String? {
        guard let station = record.trip.stations.first(where: { $0.departure != nil }),
              let date = station.departure else { return nil }
        return TimeDisplay.clock(date, at: station.timeZone)
    }

    private var arrivalTime: String? {
        guard let station = record.trip.stations.last(where: { $0.arrival != nil }),
              let date = station.arrival else { return nil }
        return TimeDisplay.clock(date, at: station.timeZone)
    }

    private var timesText: String? {
        guard let departure = departureTime, let arrival = arrivalTime else { return nil }
        return "\(departure) → \(arrival)"
    }

    var body: some View {
        Panel {
            VStack(alignment: .leading, spacing: Theme.Space.l) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s) {
                    Text(record.trip.trainNumber)
                        .font(Theme.Typo.headline)
                        .foregroundStyle(Theme.Color.textPrimary)
                        .lineLimit(1)

                    Spacer(minLength: Theme.Space.s)

                    Text(dateText)
                        .font(Theme.Typo.footnote)
                        .foregroundStyle(Theme.Color.textTertiary)
                        .lineLimit(1)
                }

                route

                HStack(spacing: Theme.Space.s) {
                    Text(stationLabel)
                        .font(Theme.Typo.footnote)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(1)

                    if let timesText {
                        Text(verbatim: timesText)
                            .font(Theme.Typo.monoSmall)
                            .foregroundStyle(Theme.Color.textTertiary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: Theme.Space.xs)

                    Chip(
                        text: TripFormat.signedMinutes(record.delayMinutes),
                        tone: delayTone
                    )
                }
            }
        }
    }

    @ViewBuilder
    private var route: some View {
        let names = routeNames
        if let first = names.first {
            HStack(spacing: Theme.Space.xs) {
                Text(first)
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if names.count > 1, let last = names.last {
                    Image(systemName: "arrow.right")
                        .font(Theme.Typo.footnote)
                        .foregroundStyle(Theme.Color.textTertiary)
                        .accessibilityHidden(true)

                    Text(last)
                        .font(Theme.Typo.body)
                        .foregroundStyle(Theme.Color.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
            }
        } else {
            Text(verbatim: record.trip.routeTitle)
                .font(Theme.Typo.body)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
        }
    }
}
