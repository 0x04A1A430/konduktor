import Charts
import SwiftUI
import Core

// MARK: - Metrics

private enum HistoryMetrics {
    static let chartHeight: CGFloat = 48
    static let chartBars = 8
    static let chartBarWidth: CGFloat = 2
    static let chartGap: CGFloat = 4
    static let rowMinHeight: CGFloat = 44
    static let dateSpacing: CGFloat = 2

    /// 8 полос по 2pt с зазором 4pt: ширина полосы + зазор на каждую.
    static func chartWidth(bars: Int) -> CGFloat {
        guard bars > 0 else { return 0 }
        return CGFloat(bars) * (chartBarWidth + chartGap)
    }
}

// MARK: - Screen

/// История — документ: заголовок, сводка, hairline, таблица рейсов.
/// Никаких карточек в карточках: только строки, линии и чипы статусов.
struct HistoryScreen: View {
    @EnvironmentObject private var store: TripStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header

                    if store.history.isEmpty {
                        emptyState
                    } else {
                        chartBlock
                        ForEach(groups) { group in
                            monthSection(group)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, Theme.Space.xxl)
            }
            .screenBackground()
            .navigationTitle("История")
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text("История")
                    .font(Theme.Typo.largeTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                if !store.history.isEmpty {
                    summaryText
                        .font(Theme.Typo.data)
                        .foregroundStyle(Theme.Color.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Theme.Space.screen)
            .padding(.top, Theme.Space.s)
            .padding(.bottom, Theme.Space.m)

            hairline(Theme.Color.line)
                .padding(.horizontal, Theme.Space.screen)
        }
    }

    // MARK: Summary

    private var summaryText: Text {
        let trips = store.history.count
        let stations = store.history.reduce(0) { $0 + $1.trip.stations.count }
        return Text("\(trips) \(HistoryPlural.trip(trips))")
            + Text(" · ")
            + Text("\(stations) \(HistoryPlural.station(stations))")
            + Text(" · ")
            + Text("средняя задержка \(signedAverageDelay) мин")
    }

    private var averageDelayMinutes: Int {
        let values = store.history.map(\.delayMinutes)
        guard !values.isEmpty else { return 0 }
        return Int((Double(values.reduce(0, +)) / Double(values.count)).rounded())
    }

    private var signedAverageDelay: String {
        let minutes = averageDelayMinutes
        if minutes > 0 { return "+\(minutes)" }
        if minutes < 0 { return "\u{2212}\(minutes.magnitude)" }
        return "0"
    }

    // MARK: Chart

    private var chartBlock: some View {
        let points = delayPoints
        return VStack(alignment: .leading, spacing: Theme.Space.xs) {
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
                    .foregroundStyle(Theme.Color.accent)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .frame(
                width: HistoryMetrics.chartWidth(bars: points.count),
                height: HistoryMetrics.chartHeight,
                alignment: .leading
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Space.screen)
        .padding(.top, Theme.Space.l)
    }

    private var delayPoints: [DelayPoint] {
        let recent = store.history
            .sorted { $0.endedAt < $1.endedAt }
            .suffix(HistoryMetrics.chartBars)
        return recent.enumerated().map { index, record in
            DelayPoint(id: index, minutes: max(0, record.delayMinutes))
        }
    }

    // MARK: Empty

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            Text("Пока пусто")
                .font(Theme.Typo.title)
                .foregroundStyle(Theme.Color.textPrimary)
                .accessibilityAddTraits(.isHeader)

            Text("Завершённые рейсы появятся здесь")
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.Space.screen)
        .padding(.top, Theme.Space.xxl)
    }

    // MARK: Groups

    private var groups: [HistoryGroup] {
        let calendar = Calendar.current
        let sorted = store.history.sorted { $0.endedAt > $1.endedAt }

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
        VStack(alignment: .leading, spacing: 0) {
            Text(group.title)
                .sectionHeader()
                .padding(.horizontal, Theme.Space.screen)

            hairline(Theme.Color.line)
                .padding(.horizontal, Theme.Space.screen)

            ForEach(group.records) { record in
                HistoryTripRow(record: record)
                    .padding(.horizontal, Theme.Space.screen)
                    .contentShape(Rectangle())
                    .contextMenu {
                        Button(role: .destructive) {
                            delete(record)
                        } label: {
                            Label("Удалить", systemImage: "trash")
                        }
                    }

                if record.id != group.records.last?.id {
                    hairline(Theme.Color.divider)
                        .padding(.horizontal, Theme.Space.screen)
                }
            }
        }
    }

    private func delete(_ record: TripRecord) {
        guard let index = store.history.firstIndex(where: { $0.id == record.id }) else { return }
        store.deleteHistory(at: IndexSet(integer: index))
    }

    private func hairline(_ color: Color) -> some View {
        Rectangle()
            .fill(color)
            .frame(height: Theme.Metric.hairline)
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

// MARK: - Plurals

/// Русские формы счётчиков для сводки и строк истории.
private enum HistoryPlural {
    static func trip(_ count: Int) -> String {
        let last = count % 10
        let lastTwo = count % 100
        if last == 1 && lastTwo != 11 { return "рейс" }
        if (2...4).contains(last) && !(12...14).contains(lastTwo) { return "рейса" }
        return "рейсов"
    }

    static func station(_ count: Int) -> String {
        let last = count % 10
        let lastTwo = count % 100
        if last == 1 && lastTwo != 11 { return "станция" }
        if (2...4).contains(last) && !(12...14).contains(lastTwo) { return "станции" }
        return "станций"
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

    static func title(_ date: Date) -> String {
        formatter.string(from: date)
    }
}

// MARK: - Trip row

/// Строка таблицы: номер поезда, маршрут с датой, чипы станций и задержки.
private struct HistoryTripRow: View {
    let record: TripRecord

    private var stationCount: Int {
        record.trip.stations.count
    }

    private var delayTone: ChipTone {
        record.delayMinutes > 0 ? .late : .ok
    }

    private var delayText: String {
        let minutes = record.delayMinutes
        if minutes > 0 { return "+\(minutes)" }
        if minutes < 0 { return "\u{2212}\(minutes.magnitude)" }
        return "0"
    }

    private var dateText: String {
        let zone = record.trip.stations.last?.timeZone ?? .current
        return TripFormat.shortDate(record.endedAt, in: zone)
    }

    private var stationLabel: String {
        "\(stationCount) \(HistoryPlural.station(stationCount))"
    }

    var body: some View {
        HStack(alignment: .center, spacing: Theme.Space.s) {
            Text(record.trip.trainNumber)
                .font(Theme.Typo.data)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .frame(width: Theme.Metric.timeColumn, alignment: .leading)

            VStack(alignment: .leading, spacing: HistoryMetrics.dateSpacing) {
                Text(record.trip.routeTitle)
                    .font(Theme.Typo.body)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Text(dateText)
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
            }

            Spacer(minLength: Theme.Space.s)

            HStack(spacing: Theme.Space.xs) {
                Chip(text: "\(stationCount)", tone: .neutral)
                    .accessibilityLabel(Text(verbatim: stationLabel))
                Chip(text: delayText, tone: delayTone)
                    .accessibilityLabel(
                        Text(verbatim: TripFormat.signedMinutes(record.delayMinutes))
                    )
            }
        }
        .padding(.vertical, Theme.Space.s)
        .frame(maxWidth: .infinity, minHeight: HistoryMetrics.rowMinHeight, alignment: .leading)
    }
}
