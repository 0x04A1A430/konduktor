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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var loader = RouteGeometryLoader.shared

    /// Камера держит поезд в кадре, пока пользователь сам не сдвинул карту.
    @State private var followsTrain = true
    @State private var focusTick = 0
    @State private var fitTick = 0

    init(runtime: TripRuntime, onSelectStation: ((UUID) -> Void)? = nil) {
        self.runtime = runtime
        self.onSelectStation = onSelectStation
    }

    /// Отступы камеры: под шапкой и над капсулой снизу.
    private var mapInsets: UIEdgeInsets {
        UIEdgeInsets(top: 120, left: 24, bottom: 120, right: 24)
    }

    /// Путь есть — можно рисовать карту; иначе ждём загрузку или показываем заглушку.
    private var hasPath: Bool {
        guard let path = loader.path else { return false }
        return path.points.count >= 2
    }

    var body: some View {
        ZStack {
            Theme.Color.bgTop.ignoresSafeArea()

            if hasPath {
                TimelineView(.periodic(from: runtime.now, by: 1)) { context in
                    content(at: context.date)
                }
            } else if loader.isLoading {
                // Пока геометрия грузится, фон спокойно ждёт.
                Color.clear
            } else {
                RouteMapPlaceholder()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, Theme.Space.screen)
            }
        }
        .onAppear { loader.load(trip: runtime.trip) }
        .onChange(of: runtime.trip.id) { _ in loader.load(trip: runtime.trip) }
    }

    // MARK: Layers

    private func content(at date: Date) -> some View {
        let snapshot = RouteMapComposer.snapshot(runtime: runtime, path: loader.path)

        return ZStack {
            map(snapshot)
            controls
            bottomBar(snapshot, at: date)
        }
    }

    private func map(_ snapshot: RouteMapSnapshot?) -> some View {
        RouteMapSurface(
            snapshot: snapshot,
            interactive: true,
            follow: followsTrain,
            focusTick: focusTick,
            fitTick: fitTick,
            insets: mapInsets,
            onSelectStation: { stationID in
                Haptics.selection()
                onSelectStation?(stationID)
                dismiss()
            },
            onUserInteraction: {
                // Любой ручной сдвиг карты выключает слежение.
                if followsTrain { followsTrain = false }
            }
        )
        .ignoresSafeArea(edges: .top)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Header

    private var controls: some View {
        VStack(spacing: Theme.Space.s) {
            ZStack {
                titleChip

                HStack(spacing: Theme.Space.s) {
                    circleButton("xmark", label: "Закрыть карту") {
                        dismiss()
                    }

                    Spacer(minLength: Theme.Space.xxl)

                    circleButton("arrow.up.left.and.arrow.down.right", label: "Показать весь маршрут") {
                        refit()
                    }
                }
            }
            .frame(height: 44)

            HStack(spacing: 0) {
                Spacer(minLength: 0)

                circleButton(
                    "location.fill",
                    label: "К поезду",
                    tint: followsTrain ? Theme.Color.accent : Theme.Color.textPrimary
                ) {
                    followTrain()
                }
            }
        }
        .padding(.horizontal, Theme.Space.screen)
        .padding(.top, Theme.Space.s)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var titleChip: some View {
        Text("Карта маршрута")
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(Theme.Color.textPrimary)
            .lineLimit(1)
            .padding(.horizontal, Theme.Space.l)
            .padding(.vertical, Theme.Space.inline)
            .background(Capsule().fill(Theme.Color.surface.opacity(0.7)))
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityAddTraits(.isHeader)
    }

    private func circleButton(
        _ symbol: String,
        label: LocalizedStringKey,
        tint: Color = Theme.Color.textPrimary,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            Haptics.selection()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 44, height: 44)
                .glassSurface(in: Circle(), interactive: true)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: Camera

    private func followTrain() {
        withoutMotion {
            followsTrain = true
            focusTick += 1
        }
    }

    private func refit() {
        withoutMotion {
            followsTrain = false
            fitTick += 1
        }
    }

    /// Камера MapKit живёт в `RouteMapSurface` и всегда анимируется сама:
    /// при Reduce Motion гасим UIView-анимации на время применения кадра.
    private func withoutMotion(_ change: () -> Void) {
        guard reduceMotion else {
            change()
            return
        }
        UIView.setAnimationsEnabled(false)
        change()
        DispatchQueue.main.async {
            DispatchQueue.main.async {
                UIView.setAnimationsEnabled(true)
            }
        }
    }

    // MARK: Bottom

    private func bottomBar(_ snapshot: RouteMapSnapshot?, at date: Date) -> some View {
        VStack {
            Spacer(minLength: 0)

            if let snapshot, let station = runtime.nextStation {
                capsule(station.name, snapshot: snapshot, at: date)
                    .padding(.horizontal, Theme.Space.screen)
                    .padding(.bottom, Theme.Space.l)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }

    private func capsule(
        _ name: String,
        snapshot: RouteMapSnapshot,
        at date: Date
    ) -> some View {
        HStack(spacing: Theme.Space.s) {
            Text(name)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
                .truncationMode(.tail)

            if let countdown = countdownText(base: snapshot.countdown, at: date) {
                Text(countdown)
                    .font(Theme.Typo.data)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
            }

            Spacer(minLength: Theme.Space.s)

            if let remaining = kilometresText(snapshot) {
                Text("Осталось \(remaining)")
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textTertiary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, Theme.Space.xl)
        .padding(.vertical, Theme.Space.m)
        .glassSurface(in: Capsule(), interactive: false)
        .accessibilityElement(children: .combine)
    }

    /// Остаток до следующей станции: база из `runtime.now`, дальше тикает таймлайн.
    private func countdownText(base: TimeInterval?, at date: Date) -> String? {
        guard let base else { return nil }
        let elapsed = max(0, date.timeIntervalSince(runtime.now))
        return TripFormat.countdown(max(0, base - elapsed))
    }

    /// Километры по оставшейся части линии (от поезда до конечной).
    private func kilometresText(_ snapshot: RouteMapSnapshot) -> String? {
        guard snapshot.train != nil else { return nil }
        let points = snapshot.remaining
        guard points.count >= 2 else { return nil }

        var kilometres = 0.0
        for index in 1..<points.count {
            let from = points[index - 1]
            let to = points[index]
            kilometres += RouteGeometry.distanceKilometres(
                GeoPoint(latitude: from.latitude, longitude: from.longitude),
                GeoPoint(latitude: to.latitude, longitude: to.longitude)
            )
        }
        guard kilometres >= 1 else { return nil }
        return "\(Int(kilometres.rounded())) км"
    }
}
