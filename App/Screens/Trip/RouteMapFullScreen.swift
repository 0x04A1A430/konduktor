import SwiftUI
import UIKit
import Core

// MARK: - Full screen

/// Полноэкранная карта: те же оверлеи, что в карточке, но с жестами,
/// слежением за поездом и выбором станции.
struct RouteMapFullScreen: View {
    private let runtime: TripRuntime
    private let onSelectStation: ((UUID) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var loader = RouteGeometryLoader.shared

    /// Камера держит текущий перегон, пока пользователь сам не сдвинул карту.
    @State private var followsTrain = true
    @State private var showsWholeRoute = false
    @State private var selectedStationID: UUID?
    @State private var focusTick = 0
    @State private var fitTick = 0

    init(runtime: TripRuntime, onSelectStation: ((UUID) -> Void)? = nil) {
        self.runtime = runtime
        self.onSelectStation = onSelectStation
    }

    /// Отступы камеры: под плоской шапкой и над нижней панелью.
    private var mapInsets: UIEdgeInsets {
        UIEdgeInsets(top: 96, left: 24, bottom: 174, right: 24)
    }

    /// Рейс завершён — позиция поезда уже не «по расписанию».
    private var isFinished: Bool {
        if case .finished = runtime.phase { return true }
        return false
    }

    /// Путь есть — можно рисовать карту; иначе ждём загрузку или показываем заглушку.
    private var hasPath: Bool {
        guard let path = loader.path else { return false }
        return path.points.count >= 2
    }

    var body: some View {
        ZStack {
            Theme.Color.bg.ignoresSafeArea()

            if hasPath {
                TimelineView(.periodic(from: runtime.now, by: 1)) { context in
                    content(at: context.date)
                }
            } else if loader.isLoading {
                RouteMapLoading()
                    .ignoresSafeArea()
            } else {
                RouteMapPlaceholder()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear { loader.load(trip: runtime.trip) }
        .onChange(of: runtime.trip.id) { _ in loader.load(trip: runtime.trip) }
    }

    // MARK: Layers

    private func content(at date: Date) -> some View {
        let snapshot = RouteMapComposer.snapshot(runtime: runtime, path: loader.path, scope: .all)

        return ZStack {
            map(snapshot)
            VStack(spacing: 0) {
                topBar(
                    approximate: snapshot?.isApproximate ?? false,
                    gaps: snapshot?.gapCount ?? 0
                )
                Spacer(minLength: 0)

                RouteMapAttribution()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, Theme.Space.screen)
                    .padding(.bottom, 6)

                if let snapshot, let station = panelStation(snapshot) {
                    bottomPanel(station, at: date)
                }
            }
        }
    }

    private func map(_ snapshot: RouteMapSnapshot?) -> some View {
        RouteMapSurface(
            snapshot: snapshot,
            interactive: true,
            followsSegment: followsTrain,
            focusTick: focusTick,
            fitTick: fitTick,
            insets: mapInsets,
            colorScheme: colorScheme,
            reduceMotion: reduceMotion,
            selection: selection(for: snapshot),
            onSelectStation: { stationID in
                selectedStationID = stationID
            },
            onOpenStation: { stationID in
                Haptics.selection()
                onSelectStation?(stationID)
                dismiss()
            },
            onClearSelection: {
                selectedStationID = nil
            },
            onUserInteraction: {
                // Любой ручной сдвиг карты выключает слежение.
                if followsTrain { followsTrain = false }
                if showsWholeRoute { showsWholeRoute = false }
            }
        )
        .ignoresSafeArea(edges: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Header

    /// Плоская шапка, не стекло: фон 92 %, волос под ней.
    private func topBar(approximate: Bool, gaps: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.xs) {
                Button {
                    Haptics.selection()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.Color.textPrimary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Закрыть карту")

                Text("Маршрут")
                    .font(Theme.Typo.title)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                Spacer(minLength: 0)
            }
            .frame(height: 56)

            if approximate {
                schematicLine(gaps: gaps)
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .padding(.leading, Theme.Space.screen)
                    .padding(.bottom, Theme.Space.s)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            Theme.Color.bg
                .opacity(0.92)
                .ignoresSafeArea(edges: .top)
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Theme.Color.borderSubtle)
                .frame(height: 1)
        }
    }

    private func schematicLine(gaps: Int) -> Text {
        gaps > 0
            ? Text("Схема: часть пути не показана")
            : Text("Схема: линия упрощена")
    }

    // MARK: Bottom

    /// Тихая плоская панель: станция, прибытие, прогресс и две текстовые кнопки.
    private func bottomPanel(_ station: PanelStation, at date: Date) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text(station.name)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)

            if let detail = arrivalLine(station, at: date) {
                detail
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
            }

            progressBar(fraction: station.fraction)
                .padding(.top, 2)

            if !isFinished {
                Text("позиция по расписанию")
                    .font(.system(size: 10, weight: .regular))
                    .foregroundStyle(Theme.Color.textTertiary)
                    .lineLimit(1)
            }

            HStack(spacing: 0) {
                quietButton("К поезду", active: followsTrain) {
                    followTrain()
                }

                quietButton("Весь маршрут", active: showsWholeRoute) {
                    showWholeRoute()
                }
                .padding(.leading, Theme.Space.xxl)

                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, Theme.Space.screen)
        .padding(.top, Theme.Space.xl)
        .padding(.bottom, Theme.Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            TopRoundedRectangle(radius: Theme.Radius.hero)
                .fill(Theme.Color.bgSecondary)
                .ignoresSafeArea(edges: .bottom)
        )
        .overlay(
            TopEdge(radius: Theme.Radius.hero)
                .stroke(Theme.Color.borderSubtle, lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
    }

    private func quietButton(
        _ title: LocalizedStringKey,
        active: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            Text(title)
                .font(Theme.Typo.sectionTitle)
                .foregroundStyle(active ? Theme.Color.textPrimary : Theme.Color.accentText)
                .frame(height: 40)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func progressBar(fraction: Double) -> some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Theme.Color.borderSubtle)

                Capsule()
                    .fill(Theme.Color.accent)
                    .frame(width: max(3, geo.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 3)
        .accessibilityHidden(true)
    }

    /// «прибытие 21:19 · через 41 мин» — время и остаток, без выдумок.
    private func arrivalLine(_ station: PanelStation, at date: Date) -> Text? {
        let clock = station.arrival.map { TripFormat.clock($0, in: station.timeZone) }
        var minutes: Int?
        if let arrival = station.arrival {
            let remaining = arrival.timeIntervalSince(date)
            if remaining > 0 {
                let value = Int((remaining / 60).rounded(.up))
                minutes = max(1, value)
            }
        }

        switch (clock, minutes) {
        case let (clock?, minutes?):
            return Text("прибытие \(clock) · через \(minutes) мин")
        case let (clock?, nil):
            return Text("прибытие \(clock)")
        case let (nil, minutes?):
            return Text("через \(minutes) мин")
        default:
            return nil
        }
    }

    // MARK: Camera

    private func followTrain() {
        followsTrain = true
        showsWholeRoute = false
        selectedStationID = nil
        focusTick += 1
    }

    private func showWholeRoute() {
        followsTrain = false
        showsWholeRoute = true
        selectedStationID = nil
        fitTick += 1
    }

    // MARK: Station

    private struct PanelStation {
        let name: String
        let arrival: Date?
        let timeZone: TimeZone
        let fraction: Double
    }

    /// Панель описывает выбранную станцию, а без выбора — следующую.
    private func panelStation(_ snapshot: RouteMapSnapshot) -> PanelStation? {
        let index: Int?
        if let selectedStationID,
           let found = runtime.trip.stations.firstIndex(where: { $0.id == selectedStationID }) {
            index = found
        } else {
            index = runtime.nextIndex ?? runtime.currentIndex
        }

        guard let index, runtime.trip.stations.indices.contains(index) else { return nil }
        let station = runtime.trip.stations[index]

        let arrival: Date?
        if runtime.stations.indices.contains(index) {
            arrival = runtime.stations[index].arrival ?? runtime.stations[index].departure
        } else {
            arrival = station.arrival ?? station.departure
        }

        let fraction: Double
        if snapshot.stationFractions.indices.contains(index) {
            fraction = snapshot.stationFractions[index] ?? snapshot.travelledFraction
        } else {
            fraction = snapshot.travelledFraction
        }

        return PanelStation(
            name: station.name,
            arrival: arrival,
            timeZone: station.timeZone,
            fraction: fraction
        )
    }

    private func selection(for snapshot: RouteMapSnapshot?) -> RouteMapSelection? {
        guard let selectedStationID,
              let pin = snapshot?.pins.first(where: { $0.id == selectedStationID }) else {
            return nil
        }
        return RouteMapSelection(
            id: pin.id,
            name: pin.name,
            detail: timeDetail(for: pin.id),
            coordinate: pin.coordinate
        )
    }

    private func timeDetail(for id: UUID) -> String? {
        guard let station = runtime.trip.stations.first(where: { $0.id == id }) else { return nil }
        guard let date = station.arrival ?? station.departure else { return nil }
        return TripFormat.clock(date, in: station.timeZone)
    }
}

// MARK: - Shapes

/// Панель с закруглёнными только верхними углами (iOS 16).
private struct TopRoundedRectangle: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let radius = min(self.radius, min(rect.width, rect.height) / 2)

        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + radius, y: rect.minY),
            control: CGPoint(x: rect.minX, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + radius),
            control: CGPoint(x: rect.maxX, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Только верхняя кромка панели: волос, повторяющий верхние скругления.
private struct TopEdge: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let radius = min(self.radius, min(rect.width, rect.height) / 2)

        path.move(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + radius, y: rect.minY),
            control: CGPoint(x: rect.minX, y: rect.minY)
        )
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.minY + radius),
            control: CGPoint(x: rect.maxX, y: rect.minY)
        )
        return path
    }
}
