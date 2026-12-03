import Charts
import SwiftUI
import Core

// MARK: - Metrics

private enum HistoryMetrics {
    static let chartHeight: CGFloat = 96
    static let chartBars = 8
    static let emptyIconSize: CGFloat = 44
    static let listInset: CGFloat = Theme.Space.screen
    static let captionTracking: CGFloat = 0.8
    static let cardSpacing: CGFloat = Theme.Space.xs
}

// MARK: - Screen

struct HistoryScreen: View {
    @EnvironmentObject private var store: TripStore

    var body: some View {
        NavigationStack {
            Group {
                if store.history.isEmpty {
                    emptyState
                } else {
                    historyList
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .screenBackground()
            .navigationTitle("История")
            .navigationBarTitleDisplayMode(.large)
            .appNavBarBackground()
        }
    }

    // MARK: List

    private var historyList: some View {
        List {
            chartCard
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(
                    EdgeInsets(
                        top: Theme.Space.s,
                        leading: HistoryMetrics.listInset,
                        bottom: HistoryMetrics.cardSpacing,
                        trailing: HistoryMetrics.listInset
                    )
                )

            ForEach(groups) { group in
                Section {
                    ForEach(group.records) { record in
                        HistoryTripCard(record: record)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .listRowInsets(
                                EdgeInsets(
                                    top: HistoryMetrics.cardSpacing,
                                    leading: HistoryMetrics.listInset,
                                    bottom: HistoryMetrics.cardSpacing,
                                    trailing: HistoryMetrics.listInset
                                )
                            )
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    delete(record)
                                } label: {
                                    Label("Удалить", systemImage: "trash")
                                }
                                .tint(Theme.Color.late)
                            }
                    }
                } header: {
                    Text(group.title)
                        .sectionHeader()
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(
                            EdgeInsets(
                                top: 0,
                                leading: HistoryMetrics.listInset,
                                bottom: 0,
                                trailing: HistoryMetrics.listInset
                            )
                        )
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    // MARK: Chart

    private var chartCard: some View {
        VStack(alignment: .leading, spacing: Theme.Space.m) {
            Text("ОТСТАВАНИЯ ПО РЕЙСАМ")
                .font(Theme.Typo.caption)
                .tracking(HistoryMetrics.captionTracking)
                .foregroundStyle(Theme.Color.textTertiary)

            Chart {
                ForEach(delayPoints) { point in
                    BarMark(
                        x: .value("Рейс", point.id),
                        y: .value("Отставание", point.minutes)
                    )
                    .foregroundStyle(Theme.Color.accent)
                }
            }
            .chartYAxis(.hidden)
            .chartXAxis(.hidden)
            .frame(height: HistoryMetrics.chartHeight)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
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
        VStack(spacing: Theme.Space.m) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: HistoryMetrics.emptyIconSize, weight: .regular))
                .foregroundStyle(Theme.Color.textTertiary)

            Text("Пока нет рейсов")
                .font(Theme.Typo.title)
                .foregroundStyle(Theme.Color.textPrimary)

            Text("Завершённые рейсы появятся здесь")
                .font(Theme.Typo.subhead)
                .foregroundStyle(Theme.Color.textSecondary)
        }
        .multilineTextAlignment(.center)
        .padding(Theme.Space.screen)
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

// MARK: - Trip card

private struct HistoryTripCard: View {
    let record: TripRecord

    private var stationCount: Int {
        record.trip.stations.count
    }

    private var delayTone: ChipTone {
        if record.delayMinutes > 0 { return .late }
        if record.delayMinutes < 0 { return .accent }
        return .ok
    }

    private var delaySymbol: String {
        if record.delayMinutes > 0 { return "exclamationmark.triangle.fill" }
        if record.delayMinutes < 0 { return "bolt.fill" }
        return "checkmark.circle.fill"
    }

    private var dateText: String {
        let zone = record.trip.stations.last?.timeZone ?? .current
        return TripFormat.shortDate(record.endedAt, in: zone)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(record.trip.trainNumber)
                .font(Theme.Typo.headline)
                .foregroundStyle(Theme.Color.textPrimary)

            Text(record.trip.routeTitle)
                .font(Theme.Typo.subhead)
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Text(dateText)
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textTertiary)

            HStack(spacing: Theme.Space.s) {
                Chip(text: stationTitle)
                Chip(
                    text: TripFormat.signedMinutes(record.delayMinutes),
                    symbol: delaySymbol,
                    tone: delayTone
                )
            }
            .padding(.top, Theme.Space.xs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private var stationTitle: String {
        "\(stationCount) \(Self.stationWord(stationCount))"
    }

    private static func stationWord(_ count: Int) -> String {
        let last = count % 10
        let lastTwo = count % 100
        if last == 1 && lastTwo != 11 { return "станция" }
        if (2...4).contains(last) && !(12...14).contains(lastTwo) { return "станции" }
        return "станций"
    }
}
