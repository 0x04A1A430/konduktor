import SwiftUI
import Core

/// Маршрут: тихая панель с таймлайном. Заголовок секции рисует экран.
private enum RouteCardMetrics {
    static let collapsedCount = 7
    static let contextBefore = 3
    static let disclosure: Double = 0.2
}

struct RouteCard: View {
    let runtime: TripRuntime
    let onSelect: (Station) -> Void
    let onNote: (Station) -> Void
    let onPlatform: (Station) -> Void

    @State private var appeared: Set<UUID> = []
    @State private var visible: Set<UUID> = []
    @State private var isExpanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Технические станции можно скрыть настройкой «Технические станции».
    @AppStorage(StorageKey.showTechnical) private var showTechnical = true

    /// Километры от начала рейса до каждой станции; считается один раз на init.
    /// Станция без координат обрывает цепочку — дальше расстояние неизвестно.
    private let distances: [UUID: Double]

    init(
        runtime: TripRuntime,
        onSelect: @escaping (Station) -> Void,
        onNote: @escaping (Station) -> Void,
        onPlatform: @escaping (Station) -> Void
    ) {
        self.runtime = runtime
        self.onSelect = onSelect
        self.onNote = onNote
        self.onPlatform = onPlatform
        self.distances = Self.cumulativeDistances(runtime.trip.stations)
    }

    private static func cumulativeDistances(_ stations: [Station]) -> [UUID: Double] {
        var result: [UUID: Double] = [:]
        var total = 0.0
        var lastPoint: GeoPoint?
        for station in stations {
            guard let point = RouteGeometry.point(forStation: station.name) else { break }
            if let lastPoint = lastPoint {
                total += RouteGeometry.distanceKilometres(lastPoint, point)
            }
            lastPoint = point
            result[station.id] = total
        }
        return result
    }

    private var rows: [StationRuntime] { runtime.stations }

    /// Индексы строк, которые видит пользователь: технические прячутся настройкой.
    private var displayIndices: [Int] {
        rows.indices.filter { showTechnical || !rows[$0].station.isTechnical }
    }

    /// Свёрнутый вид: три станции позади, текущая и три впереди (7 строк).
    private var collapsedIndices: [Int] {
        let all = displayIndices
        guard all.count > RouteCardMetrics.collapsedCount else { return all }

        let currentIndex = runtime.currentIndex ?? 0
        let position = all.firstIndex(of: currentIndex) ?? 0
        let before = RouteCardMetrics.contextBefore
        var start = max(0, position - before)
        let end = min(all.count, start + RouteCardMetrics.collapsedCount)
        start = max(0, end - RouteCardMetrics.collapsedCount)
        return Array(all[start..<end])
    }

    private var shownIndices: [Int] {
        isExpanded ? displayIndices : collapsedIndices
    }

    /// Станция, которую поезд только что прошёл: ближайшая видимая строка выше текущей.
    /// Скрытые технические станции пропускаются, поэтому акцент не теряется.
    private var justPassedIndex: Int? {
        guard let current = runtime.currentIndex,
              let position = displayIndices.firstIndex(of: current),
              position > 0 else { return nil }
        let candidate = displayIndices[position - 1]
        return candidate < current ? candidate : nil
    }

    var body: some View {
        Panel {
            VStack(spacing: 0) {
                ForEach(Array(shownIndices.enumerated()), id: \.element) { position, index in
                    VStack(spacing: 0) {
                        if let day = dayMarkers[index] {
                            DayDividerRow(day: day)
                        }

                        rowView(
                            rows[index],
                            index: index,
                            position: position,
                            isFirst: position == 0,
                            isLast: position == shownIndices.count - 1,
                            showsSeparator: separatorVisible(at: position)
                        )
                    }
                }
                if displayIndices.count > RouteCardMetrics.collapsedCount {
                    Rectangle()
                        .fill(Theme.Color.borderSubtle)
                        .frame(height: Theme.Metric.hairline)
                        .padding(.leading, Theme.Space.m)

                    Button {
                        Haptics.selection()
                        withAnimation(.easeInOut(duration: RouteCardMetrics.disclosure)) {
                            isExpanded.toggle()
                        }
                    } label: {
                        HStack(spacing: Theme.Space.xs) {
                            Text(isExpanded
                                 ? "Свернуть маршрут"
                                 : "Показать все \(displayIndices.count) станций")
                                .font(Theme.Typo.subhead)
                            Image(systemName: isExpanded ? "chevron.up" : "chevron.down")
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .foregroundStyle(Theme.Color.accent)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    /// Под разделителем дня линия строки не нужна: лишняя горизонталь.
    private func separatorVisible(at position: Int) -> Bool {
        let next = position + 1
        guard shownIndices.indices.contains(next) else { return true }
        return dayMarkers[shownIndices[next]] == nil
    }

    /// Станция → начало нового календарного дня. Считаем по видимым строкам:
    /// если полночь пересекла скрытая техническая станция, разделитель встаёт
    /// над первой видимой станцией нового дня.
    private var dayMarkers: [Int: DayBoundaries.Day] {
        var result: [Int: DayBoundaries.Day] = [:]
        for day in DayBoundaries.days(in: runtime, indices: displayIndices) {
            result[day.index] = day
        }
        return result
    }

    // MARK: - Rail

    /// Стиль пролёта над строкой с позицией `position` — к предыдущей видимой станции.
    private func railStyle(above position: Int) -> RouteRow.RailStyle {
        guard position > 0 else { return .hidden }
        return legStyle(from: shownIndices[position - 1], to: shownIndices[position])
    }

    /// Стиль пролёта под строкой с позицией `position` — к следующей видимой станции.
    private func railStyle(below position: Int) -> RouteRow.RailStyle {
        guard shownIndices.indices.contains(position + 1) else { return .hidden }
        return legStyle(from: shownIndices[position], to: shownIndices[position + 1])
    }

    /// Пунктир — ровно один пролёт: от станции, которую поезд только что покинул,
    /// к следующей. Стоянка и время до отправления пунктира не дают.
    private func legStyle(from upper: Int, to lower: Int) -> RouteRow.RailStyle {
        switch runtime.phase {
        case .beforeDeparture:
            return .future
        case .finished:
            return .travelled
        case .inTransit(let from):
            if lower <= from { return .travelled }
            if upper >= from { return upper == from ? .currentLeg : .future }
            // Станция отправления скрыта настройкой — поезд внутри этого пролёта.
            return .currentLeg
        case .dwelling(let at):
            return lower <= at ? .travelled : .future
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private func rowView(
        _ row: StationRuntime,
        index: Int,
        position: Int,
        isFirst: Bool,
        isLast: Bool,
        showsSeparator: Bool
    ) -> some View {
        RouteRow(
            station: row,
            isCurrent: index == runtime.currentIndex,
            isNext: index == runtime.nextIndex,
            isJustPassed: index == justPassedIndex,
            isFirst: isFirst,
            isLast: isLast,
            distanceKilometres: distances[row.station.id],
            showsSeparator: showsSeparator,
            railAbove: railStyle(above: position),
            railBelow: railStyle(below: position)
        )
        .id(row.id)
        .opacity(visible.contains(row.id) ? 1 : 0)
        .offset(y: reduceMotion || visible.contains(row.id) ? 0 : Metrics.revealOffset)
        .contentShape(Rectangle())
        .onTapGesture {
            Haptics.selection()
            onSelect(row.station)
        }
        .contextMenu {
            Button {
                onNote(row.station)
            } label: {
                Label("Заметка", systemImage: "text.bubble")
            }
            Button {
                onPlatform(row.station)
            } label: {
                Label("Сторона платформы", systemImage: "arrow.left.arrow.right")
            }
        }
        .onAppear {
            reveal(row.id, index: position)
        }
    }

    private func reveal(_ id: UUID, index: Int) {
        guard !appeared.contains(id) else { return }
        appeared.insert(id)
        if reduceMotion {
            visible.insert(id)
            return
        }
        let delay = Double(index) * Metrics.stagger
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            withAnimation(.easeOut(duration: revealDuration)) {
                _ = visible.insert(id)
            }
        }
    }

    /// Reduce Motion: длительность вдвое короче и без сдвига.
    private var revealDuration: Double {
        reduceMotion ? Metrics.revealDuration / 2 : Metrics.revealDuration
    }
}

// MARK: - Day divider

/// Разделитель календарного дня: тонкая линия и капс-дата над первой станцией
/// нового дня. Рельс продолжается сквозь разделитель, поэтому таймлайн не рвётся.
private struct DayDividerRow: View {
    let day: DayBoundaries.Day

    var body: some View {
        HStack(spacing: RouteRow.Metrics.columnSpacing) {
            Rectangle()
                .fill(Theme.Color.line)
                .frame(width: RouteRow.Metrics.railLineWidth)
                .frame(width: RouteRow.Metrics.railColumnWidth)
                .frame(maxHeight: .infinity)

            HStack(spacing: Theme.Space.s) {
                Text(day.fullDate.uppercased())
                    .font(Theme.Typo.micro)
                    .tracking(Theme.Metric.captionTracking)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .fixedSize()
                    .accessibilityAddTraits(.isHeader)

                Rectangle()
                    .fill(Theme.Color.separator.opacity(Metrics.dividerOpacity))
                    .frame(height: Theme.Metric.hairline)
            }
        }
        .frame(height: Metrics.dividerHeight)
    }
}

// MARK: - Metrics

private enum Metrics {
    static let stagger: Double = 0.02
    static let revealOffset: CGFloat = 4
    static let revealDuration: Double = 0.2

    static let dividerHeight: CGFloat = 24
    static let dividerOpacity: Double = 0.6
}
