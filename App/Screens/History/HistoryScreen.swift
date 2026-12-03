import Charts
import SwiftUI
import Core

// MARK: - Metrics

private enum HistoryMetrics {
    static let chartHeight: CGFloat = 48
    static let chartBars = 8
    static let chartBarWidth: CGFloat = 2
    static let chartAccentOpacity: Double = 0.6
}

// MARK: - Screen

/// История — компактный список завершённых рейсов: по тихой карточке на рейс,
/// сгруппированных по месяцам. Сверху — тихий блок задержек.
struct HistoryScreen: View {
    @EnvironmentObject private var store: TripStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.xxl) {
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
                .padding(.horizontal, Theme.Space.screen)
                .padding(.top, Theme.Space.s)
                .padding(.bottom, Theme.Space.xxxl)
            }
            .screenBackground()
            .navigationTitle("История")
            .navigationBarTitleDisplayMode(.large)
            .appNavBarBackground()
        }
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
        let recent = store.history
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

/// Русские формы счётчика станций в строке истории.
private enum HistoryPlural {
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
        return TripFormat.clock(date, in: station.timeZone)
    }

    private var arrivalTime: String? {
        guard let station = record.trip.stations.last(where: { $0.arrival != nil }),
              let date = station.arrival else { return nil }
        return TripFormat.clock(date, in: station.timeZone)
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
