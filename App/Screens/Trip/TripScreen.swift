import SwiftUI
import Core

/// Экран текущего рейса.
struct TripScreen: View {
    @EnvironmentObject var store: TripStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var showSeconds: Bool = true

    @State private var isPillVisible = false
    @State private var didAutoScroll = false
    @State private var isConfirmingEnd = false

    @AppStorage(StorageKey.hintWidget) private var hintWidgetDismissed = false

    init(showSeconds: Bool = true) {
        self.showSeconds = showSeconds
    }

    var body: some View {
        ZStack {
            if let runtime = store.runtime {
                timetable(runtime)
            } else {
                EmptyTripView(
                    onStart: { store.isShowingNewTrip = true },
                    onDemo: { store.loadDemoTrip() }
                )
            }
        }
        .screenBackground()
        .alert("Завершить рейс?", isPresented: $isConfirmingEnd) {
            Button("Завершить", role: .destructive) {
                store.endTrip()
            }
            Button("Отмена", role: .cancel) { }
        } message: {
            Text("Рейс уйдёт в историю, напоминания отключатся.")
        }
    }

    // MARK: - Content

    private func timetable(_ runtime: TripRuntime) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header(runtime)
                    hero(runtime)
                    infoCards(runtime)
                    hintCard
                    routeCard(runtime)
                }
                .padding(.horizontal, Theme.Space.screen)
                .padding(.top, Theme.Space.s)
                .padding(.bottom, Theme.Space.xxxl)
            }
            .coordinateSpace(name: Metrics.scrollSpace)
            .scrollIndicators(.hidden)
            .onPreferenceChange(HeroTopKey.self) { minY in
                let shouldShow = minY < 0
                if shouldShow != isPillVisible {
                    withAnimation(pillAnimation) {
                        isPillVisible = shouldShow
                    }
                }
            }
            .overlay(alignment: .top) {
                pill(runtime, proxy: proxy)
            }
            .onAppear {
                scheduleAutoScroll(runtime, proxy: proxy)
            }
            .onChangeCompat(of: runtime.currentIndex) { _ in
                resScroll(runtime, proxy: proxy)
            }
        }
    }

    // MARK: - Header

    private func header(_ runtime: TripRuntime) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            VStack(alignment: .leading, spacing: Theme.Space.xs) {
                Text("Поезд \(runtime.trip.trainNumber)")
                    .font(Metrics.headerFont)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(Metrics.headerScale)
                Text(routeSubhead(runtime))
                    .font(Theme.Typo.subhead)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: Theme.Space.s)
            HStack(spacing: Theme.Space.xs) {
                StatusChip(delayMinutes: runtime.delay?.minutes ?? 0) {
                    store.isShowingDelaySheet = true
                }
                tripMenu
            }
        }
    }

    /// Меню действий рейса: завершение и правка задержки.
    private var tripMenu: some View {
        Menu {
            Button(role: .destructive) {
                Haptics.selection()
                isConfirmingEnd = true
            } label: {
                Label("Завершить рейс", systemImage: "flag.checkered")
            }
            Button {
                Haptics.selection()
                store.isShowingDelaySheet = true
            } label: {
                Label("Изменить задержку", systemImage: "clock.badge.exclamationmark")
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(Metrics.menuFont)
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: Metrics.menuHit, height: Metrics.menuHit)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Действия рейса")
    }

    private func routeSubhead(_ runtime: TripRuntime) -> String {
        let date = TripFormat.shortDate(
            runtime.trip.startDate,
            in: runtime.trip.stations.first?.timeZone ?? .current
        )
        return "\(runtime.trip.routeTitle) · \(date)"
    }

    // MARK: - Hero

    private func hero(_ runtime: TripRuntime) -> some View {
        HeroCard(runtime: runtime, showSeconds: showSeconds)
            .id(Metrics.heroID)
            .background(heroFrameReader)
            .padding(.top, Theme.Space.xl)
    }

    private var heroFrameReader: some View {
        GeometryReader { geo in
            Color.clear.preference(
                key: HeroTopKey.self,
                value: geo.frame(in: .named(Metrics.scrollSpace)).minY
            )
        }
    }

    // MARK: - Info cards

    private func infoCards(_ runtime: TripRuntime) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.m) {
            InfoCard(
                caption: "Отправление",
                value: departureTime(runtime),
                symbol: nil,
                detail: dwellText(runtime)
            )
            InfoCard(
                caption: "Платформа",
                value: platformTitle(runtime),
                symbol: platformSymbol(runtime),
                detail: ""
            )
        }
        .padding(.top, Theme.Space.m)
    }

    private func departureTime(_ runtime: TripRuntime) -> String {
        guard let station = departureRuntime(runtime), let departure = station.departure else {
            return "—"
        }
        return TripFormat.clock(departure, in: station.station.timeZone)
    }

    private func dwellText(_ runtime: TripRuntime) -> String {
        guard let station = departureRuntime(runtime),
              let dwell = station.station.dwellMinutes else { return "" }
        return "стоянка \(dwell) мин"
    }

    private func departureRuntime(_ runtime: TripRuntime) -> StationRuntime? {
        switch runtime.phase {
        case .beforeDeparture:
            return runtime.stations.first
        case .inTransit(_):
            return stationRuntime(runtime, at: runtime.nextIndex)
        case .dwelling(_):
            return stationRuntime(runtime, at: runtime.currentIndex)
        case .finished:
            return runtime.stations.last
        }
    }

    private func platformTitle(_ runtime: TripRuntime) -> String {
        guard let side = platformRuntime(runtime)?.station.platform else { return "—" }
        switch side {
        case .left: return "Левая"
        case .right: return "Правая"
        case .unknown: return "—"
        }
    }

    private func platformSymbol(_ runtime: TripRuntime) -> String? {
        guard let side = platformRuntime(runtime)?.station.platform else { return nil }
        switch side {
        case .left: return "arrow.left.to.line"
        case .right: return "arrow.right.to.line"
        case .unknown: return nil
        }
    }

    private func platformRuntime(_ runtime: TripRuntime) -> StationRuntime? {
        switch runtime.phase {
        case .beforeDeparture:
            return runtime.stations.first
        case .inTransit(_):
            return stationRuntime(runtime, at: runtime.nextIndex)
        case .dwelling(_):
            return stationRuntime(runtime, at: runtime.currentIndex)
        case .finished:
            return runtime.stations.last
        }
    }

    // MARK: - Hint

    /// Подсказка про виджет: HintCard сам хранит флаг по ключу StorageKey.hintWidget.
    /// Внешний guard нужен, чтобы после закрытия не оставалось вертикального отступа.
    @ViewBuilder
    private var hintCard: some View {
        if !hintWidgetDismissed {
            HintCard(
                title: "Виджет на экране блокировки",
                message: "Долгое нажатие на экране блокировки → Настроить → Konduktor",
                symbol: "lock.rectangle",
                storageKey: StorageKey.hintWidget
            )
            .padding(.top, Theme.Space.m)
        }
    }

    // MARK: - Route

    private func routeCard(_ runtime: TripRuntime) -> some View {
        RouteCard(
            runtime: runtime,
            onSelect: { station in
                store.selectedStationID = station.id
            },
            onNote: { station in
                store.selectedStationID = station.id
            },
            onPlatform: { station in
                store.selectedStationID = station.id
            }
        )
        .id(Metrics.routeID)
    }

    // MARK: - Mini pill

    @ViewBuilder
    private func pill(_ runtime: TripRuntime, proxy: ScrollViewProxy) -> some View {
        if isPillVisible {
            MiniTimerPill(
                stationName: pillStationName(runtime),
                countdown: runtime.countdown,
                showSeconds: showSeconds
            ) {
                withAnimation(scrollAnimation) {
                    proxy.scrollTo(Metrics.heroID, anchor: .top)
                }
            }
            .padding(.top, Theme.Space.s)
            .transition(.opacity.combined(with: .move(edge: .top)))
        }
    }

    private func pillStationName(_ runtime: TripRuntime) -> String {
        if case .dwelling(_) = runtime.phase, let current = runtime.currentStation {
            return current.name
        }
        if let next = runtime.nextStation {
            return next.name
        }
        return runtime.currentStation?.name
            ?? runtime.trip.stations.last?.name
            ?? runtime.trip.routeTitle
    }

    // MARK: - Auto scroll

    private func scheduleAutoScroll(_ runtime: TripRuntime, proxy: ScrollViewProxy) {
        guard !didAutoScroll else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: Metrics.autoScrollDelay)
            guard !didAutoScroll else { return }
            didAutoScroll = true
            if store.demoFlags.scrolled {
                proxy.scrollTo(Metrics.routeID, anchor: .top)
                return
            }
            guard let id = scrollTargetID(runtime) else { return }
            withAnimation(scrollAnimation) {
                proxy.scrollTo(id, anchor: .center)
            }
        }
    }

    private func resScroll(_ runtime: TripRuntime, proxy: ScrollViewProxy) {
        guard didAutoScroll, !store.demoFlags.scrolled,
              let id = scrollTargetID(runtime) else { return }
        withAnimation(scrollAnimation) {
            proxy.scrollTo(id, anchor: .center)
        }
    }

    /// Reduce Motion: без анимации, но те же позиции.
    private var scrollAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: Metrics.scrollAnimation)
    }

    private var pillAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: Metrics.pillAnimation)
    }

    private func scrollTargetID(_ runtime: TripRuntime) -> UUID? {
        if let current = stationRuntime(runtime, at: runtime.currentIndex) {
            return current.id
        }
        return stationRuntime(runtime, at: runtime.nextIndex)?.id
    }

    private func stationRuntime(_ runtime: TripRuntime, at index: Int?) -> StationRuntime? {
        guard let index = index, runtime.stations.indices.contains(index) else { return nil }
        return runtime.stations[index]
    }
}

// MARK: - Info card

/// Пара «подпись — значение — сноска»: одинаковая высота у соседних карточек.
private struct InfoCard: View {
    let caption: String
    let value: String
    let symbol: String?
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(caption)
                .font(Metrics.infoCaptionFont)
                .textCase(.uppercase)
                .tracking(Metrics.captionTracking)
                .foregroundStyle(Theme.Color.textTertiary)
                .lineLimit(1)

            Spacer(minLength: Theme.Space.s)

            HStack(spacing: Theme.Space.xs) {
                if let symbol = symbol {
                    Image(systemName: symbol)
                        .font(Metrics.valueSymbolFont)
                        .foregroundStyle(Theme.Color.accent)
                }
                Text(value)
                    .font(Metrics.infoValueFont)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(Metrics.valueScale)
            }

            Text(detail)
                .font(Theme.Typo.footnote)
                .foregroundStyle(Theme.Color.textSecondary)
                .lineLimit(1)
                .padding(.top, Theme.Space.xs)
                .opacity(detail.isEmpty ? 0 : 1)
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, minHeight: Metrics.infoCardHeight, alignment: .topLeading)
        .padding(Theme.Space.l)
        .background(
            RoundedRectangle(cornerRadius: Metrics.infoRadius, style: .continuous)
                .fill(Theme.Color.surface2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Metrics.infoRadius, style: .continuous)
                .strokeBorder(Theme.Color.stroke, lineWidth: Metrics.hairline)
        )
    }
}

// MARK: - Preference

private struct HeroTopKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

// MARK: - Metrics

private enum Metrics {
    static let scrollSpace = "tripScroll"
    static let heroID = "tripHero"
    static let routeID = "tripRouteCard"

    static let headerFont = Font.system(size: 28, weight: .semibold)
    static let headerScale: CGFloat = 0.7
    static let captionTracking: CGFloat = 0.8
    static let valueSymbolFont = Font.system(size: 17, weight: .semibold)
    static let valueScale: CGFloat = 0.7
    static let infoCardHeight: CGFloat = 50
    static let infoRadius: CGFloat = 20
    static let infoCaptionFont = Font.system(size: 11, weight: .semibold)
    static let infoValueFont = Font.system(size: 20, weight: .bold)
    static let menuFont = Font.system(size: 20, weight: .regular)
    static let menuHit: CGFloat = 28
    static let hairline: CGFloat = 1

    static let autoScrollDelay: UInt64 = 70_000_000
    static let scrollAnimation: Double = 0.35
    static let pillAnimation: Double = 0.2
}
