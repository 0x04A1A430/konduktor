import SwiftUI
import Core

/// Карточка маршрута: шапка МАРШРУТ, непрерывная линия рельса и строки станций.
struct RouteCard: View {
    let runtime: TripRuntime
    let onSelect: (Station) -> Void
    let onNote: (Station) -> Void
    let onPlatform: (Station) -> Void

    @State private var appeared: Set<UUID> = []
    @State private var visible: Set<UUID> = []
    @State private var rowTops: [Int: CGFloat] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
    }

    private var rows: [StationRuntime] { runtime.stations }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Маршрут")
                .sectionHeader()

            innerRail
                .padding(Metrics.pageInset)
                .background(pageShape.fill(Theme.Color.surface))
                .clipShape(pageShape)
                .overlay(pageShape.strokeBorder(Theme.Color.stroke, lineWidth: Metrics.hairline))
        }
    }

    /// Внутренний контейнер со сплошной заливкой: строки и рельс живут в нём.
    private var innerRail: some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { index in
                rowView(rows[index], index: index)
            }
        }
        .padding(.vertical, Metrics.innerVPad)
        .background(railLine)
        .coordinateSpace(name: Metrics.space)
        .onPreferenceChange(RowTopKey.self) { tops in
            rowTops = tops
        }
        .background(innerShape.fill(Theme.Color.surface2))
        .clipShape(innerShape)
    }

    private var pageShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
    }

    private var innerShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Metrics.innerRadius, style: .continuous)
    }

    // MARK: - Rail

    /// Индекс первой не пройденной станции — на её верхушке заканчивается accent-сегмент.
    private var splitIndex: Int {
        rows.firstIndex { $0.status != .passed } ?? rows.count
    }

    private var railLine: some View {
        GeometryReader { geo in
            let height = geo.size.height
            let split: CGFloat = {
                if splitIndex >= rows.count { return height }
                let top = rowTops[splitIndex] ?? 0
                return min(max(top, 0), height)
            }()

            Rectangle()
                .fill(Theme.Color.stroke)
                .frame(width: Metrics.lineWidth, height: height)
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Theme.Color.accent.opacity(Metrics.passedLineOpacity))
                        .frame(width: Metrics.lineWidth, height: split)
                }
                .offset(x: Metrics.lineX)
        }
        .allowsHitTesting(false)
    }

    // MARK: - Rows

    @ViewBuilder
    private func rowView(_ row: StationRuntime, index: Int) -> some View {
        RouteRow(
            station: row,
            isFirst: index == 0,
            isLast: index == rows.count - 1,
            isCurrent: index == runtime.currentIndex,
            isNext: index == runtime.nextIndex
        )
        .background(
            GeometryReader { geo in
                Color.clear.preference(
                    key: RowTopKey.self,
                    value: [index: geo.frame(in: .named(Metrics.space)).minY]
                )
            }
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
            reveal(row.id, index: index)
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
            withAnimation(.easeOut(duration: Metrics.revealDuration)) {
                _ = visible.insert(id)
            }
        }
    }
}

// MARK: - Preference

private struct RowTopKey: PreferenceKey {
    static let defaultValue: [Int: CGFloat] = [:]

    static func reduce(value: inout [Int: CGFloat], nextValue: () -> [Int: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { $1 })
    }
}

// MARK: - Metrics

private enum Metrics {
    static let space = "routeRail"
    static let lineWidth: CGFloat = 2
    /// 8 (padding строки) + 56 (время) + 12 + 12 (середина колонки рельса 24).
    static let lineX: CGFloat = 8 + 56 + 12 + 12 - 1
    static let passedLineOpacity: Double = 0.35

    static let pageInset: CGFloat = 8
    static let innerRadius: CGFloat = 20
    static let innerVPad: CGFloat = 4
    static let hairline: CGFloat = 1

    static let stagger: Double = 0.04
    static let revealOffset: CGFloat = 12
    static let revealDuration: Double = 0.3
}
