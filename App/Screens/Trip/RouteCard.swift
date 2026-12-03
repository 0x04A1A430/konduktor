import SwiftUI
import Core

/// Маршрут: тихая панель с таймлайном. Заголовок секции рисует экран.
struct RouteCard: View {
    let runtime: TripRuntime
    let onSelect: (Station) -> Void
    let onNote: (Station) -> Void
    let onPlatform: (Station) -> Void

    @State private var appeared: Set<UUID> = []
    @State private var visible: Set<UUID> = []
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

    var body: some View {
        Panel {
            VStack(spacing: 0) {
                ForEach(Array(displayIndices.enumerated()), id: \.element) { position, index in
                    VStack(spacing: 0) {
                        if let day = dayMarkers[index] {
                            DayDividerRow(day: day)
                        }

                        rowView(
                            rows[index],
                            index: index,
                            position: position,
                            isFirst: position == 0,
                            isLast: position == displayIndices.count - 1,
                            showsSeparator: separatorVisible(at: position)
                        )
                    }
                }
            }
        }
    }

    /// Под разделителем дня линия строки не нужна: лишняя горизонталь.
    private func separatorVisible(at position: Int) -> Bool {
        let next = position + 1
        guard displayIndices.indices.contains(next) else { return true }
        return dayMarkers[displayIndices[next]] == nil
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
            isFirst: isFirst,
            isLast: isLast,
            distanceKilometres: distances[row.station.id],
            countdown: isHighlighted(index: index) ? runtime.countdown : nil,
            showsSeparator: showsSeparator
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

    /// Текущая или следующая станция — единственные, где нужен обратный отсчёт.
    private func isHighlighted(index: Int) -> Bool {
        index == runtime.currentIndex || index == runtime.nextIndex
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
