import SwiftUI
import Core

/// Маршрут v4: таблица без панели — капс-заголовок с линией, строки 44pt
/// на волосяных разделителях и непрерывная линия рельса между узлами.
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
        VStack(alignment: .leading, spacing: 0) {
            header
            table
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: Theme.Space.s) {
            Text("МАРШРУТ")
                .font(Theme.Typo.caption)
                .tracking(Theme.Metric.sectionTracking)
                .foregroundStyle(Theme.Color.textTertiary)
                .lineLimit(1)
                .fixedSize()
            Rectangle()
                .fill(Theme.Color.separator)
                .frame(height: Metrics.hairline)
        }
        .padding(.horizontal, Theme.Space.screen)
        .padding(.top, Metrics.headerTop)
        .padding(.bottom, Metrics.headerBottom)
    }

    // MARK: - Table

    private var table: some View {
        ZStack(alignment: .topLeading) {
            railLine
            VStack(spacing: 0) {
                ForEach(Array(displayIndices.enumerated()), id: \.element) { position, index in
                    rowView(rows[index], index: index, position: position)
                }
            }
        }
    }

    /// Сплошная линия рельса 2pt: от центра первой строки до центра последней.
    private var railLine: some View {
        GeometryReader { geo in
            Rectangle()
                .fill(Theme.Color.separator)
                .frame(
                    width: Metrics.lineWidth,
                    height: max(geo.size.height - Metrics.rowHeight, 0)
                )
                .offset(x: Metrics.lineX, y: Metrics.rowHeight / 2)
        }
        .allowsHitTesting(false)
    }

    // MARK: - Rows

    @ViewBuilder
    private func rowView(_ row: StationRuntime, index: Int, position: Int) -> some View {
        RouteRow(
            station: row,
            isCurrent: index == runtime.currentIndex,
            isNext: index == runtime.nextIndex,
            distanceKilometres: distances[row.station.id],
            countdown: isHighlighted(index: index) ? runtime.countdown : nil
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

// MARK: - Metrics

private enum Metrics {
    static let lineWidth: CGFloat = 2
    static let rowHeight: CGFloat = RouteRow.Metrics.rowHeight
    /// 12 (поле) + 44 (время) + 8 (зазор) + 8 (середина рельса 16) − 1.
    static let lineX: CGFloat = RouteRow.Metrics.hPadding
        + RouteRow.Metrics.timeWidth
        + RouteRow.Metrics.columnSpacing
        + RouteRow.Metrics.railWidth / 2
        - lineWidth / 2

    static let headerTop: CGFloat = Theme.Space.xl
    static let headerBottom: CGFloat = Theme.Space.inline
    static let hairline: CGFloat = 1

    static let stagger: Double = 0.02
    static let revealOffset: CGFloat = 4
    static let revealDuration: Double = 0.2
}
