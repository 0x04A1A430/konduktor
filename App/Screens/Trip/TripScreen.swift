import SwiftUI
import Core

/// Экран текущего рейса.
struct TripScreen: View {
    @EnvironmentObject var store: TripStore
    @Environment(\.accessibilityReduceMotion) private var envReduceMotion

    var showSeconds: Bool = true

    @State private var isPillVisible = false
    @State private var didAutoScroll = false
    @State private var isConfirmingEnd = false
    @State private var isShowingMap = false

    @AppStorage(StorageKey.hintWidget) private var hintWidgetDismissed = false

    /// Автопрокрутка к текущей станции при открытии рейса.
    @AppStorage(StorageKey.autoScroll) private var autoScroll = true
    @AppStorage(StorageKey.reduceAnimations) private var reduceAnimations = false

    /// Системный Reduce Motion или тумблер в настройках приложения.
    private var reduceMotion: Bool { envReduceMotion || reduceAnimations }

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
                        .padding(.horizontal, Theme.Space.screen)
                        .padding(.top, Theme.Space.s)
                        .padding(.bottom, Theme.Space.m)

                    Rule(color: Theme.Color.separator)

                    hero(runtime)
                    dataBlock(runtime)
                    mapSection(runtime)
                    hintCard
                    routeCard(runtime)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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
            .fullScreenCover(isPresented: $isShowingMap) {
                RouteMapFullScreen(
                    runtime: runtime,
                    onSelectStation: { store.selectedStationID = $0 }
                )
            }
        }
    }

    // MARK: - Header

    /// Шапка v4: номер поезда h1, маршрут caption, справа статус-чип и меню.
    private func header(_ runtime: TripRuntime) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.s) {
            VStack(alignment: .leading, spacing: Metrics.headerTextGap) {
                Text(runtime.trip.trainNumber)
                    .font(Theme.Typo.largeTitle)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(Metrics.trainScale)
                    .accessibilityLabel(Text("Поезд \(runtime.trip.trainNumber)"))
                Text(routeSubhead(runtime))
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: Theme.Space.s)

            HStack(spacing: Theme.Space.s) {
                StatusChip(delayMinutes: runtime.delay?.minutes ?? 0) {
                    store.isShowingDelaySheet = true
                }
                .padding(.top, Metrics.chipTop)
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
            Image(systemName: "ellipsis")
                .font(Metrics.menuFont)
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: Metrics.menuHit, height: Metrics.menuHit)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Действия рейса")
    }

    private func routeSubhead(_ runtime: TripRuntime) -> String {
        let stations = runtime.trip.stations
        let first = stations.first?.name ?? runtime.trip.routeTitle
        let last = stations.last?.name ?? ""
        let date = TripFormat.shortDate(
            runtime.trip.startDate,
            in: stations.first?.timeZone ?? .current
        )
        let route = first == last || last.isEmpty ? first : "\(first) — \(last)"
        return "\(route) · \(date)"
    }

    // MARK: - Hero

    private func hero(_ runtime: TripRuntime) -> some View {
        HeroCard(runtime: runtime, showSeconds: showSeconds)
            .id(Metrics.heroID)
            .background(heroFrameReader)
    }

    private var heroFrameReader: some View {
        GeometryReader { geo in
            Color.clear.preference(
                key: HeroTopKey.self,
                value: geo.frame(in: .named(Metrics.scrollSpace)).minY
            )
        }
    }

    // MARK: - Departure / platform data

    /// Одна таблица в две колонки вместо двух карточек: линии сверху и снизу, вертикальный разделитель.
    private func dataBlock(_ runtime: TripRuntime) -> some View {
        HStack(alignment: .top, spacing: 0) {
            departureColumn(runtime)
            Rectangle()
                .fill(Theme.Color.separator)
                .frame(width: Metrics.hairline)
            platformColumn(runtime)
                .padding(.leading, Theme.Space.screen)
        }
        .padding(.horizontal, Theme.Space.screen)
        .padding(.vertical, Theme.Space.screen)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) { Rule(color: Theme.Color.separator) }
        .overlay(alignment: .bottom) { Rule(color: Theme.Color.separator) }
    }

    private func departureColumn(_ runtime: TripRuntime) -> some View {
        VStack(alignment: .leading, spacing: Metrics.dataSpacing) {
            Text("ОТПРАВЛЕНИЕ")
                .font(Theme.Typo.caption)
                .tracking(Metrics.capsTracking)
                .foregroundStyle(Theme.Color.textTertiary)
                .lineLimit(1)
            Text(departureTime(runtime))
                .font(Theme.Typo.time)
                .foregroundStyle(Theme.Color.textPrimary)
                .lineLimit(1)
            if !scheduleCaption(runtime).isEmpty {
                Text(scheduleCaption(runtime))
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(Metrics.captionScale)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func platformColumn(_ runtime: TripRuntime) -> some View {
        VStack(alignment: .leading, spacing: Metrics.dataSpacing) {
            Text("ПЛАТФОРМА")
                .font(Theme.Typo.caption)
                .tracking(Metrics.capsTracking)
                .foregroundStyle(Theme.Color.textTertiary)
                .lineLimit(1)
            HStack(spacing: Theme.Space.xs) {
                if let symbol = platformSymbol(runtime) {
                    Image(systemName: symbol)
                        .font(Metrics.platformGlyphFont)
                        .foregroundStyle(Theme.Color.textSecondary)
                }
                Text(platformTitle(runtime))
                    .font(Theme.Typo.time)
                    .foregroundStyle(Theme.Color.textPrimary)
            }
            .lineLimit(1)
            if !dwellText(runtime).isEmpty {
                Text(dwellText(runtime))
                    .font(Theme.Typo.footnote)
                    .foregroundStyle(Theme.Color.textSecondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func departureTime(_ runtime: TripRuntime) -> String {
        guard let station = departureRuntime(runtime), let departure = station.departure else {
            return "—"
        }
        return TripFormat.clock(departure, in: station.station.timeZone)
    }

    /// «по графику 11:40 / +12 мин» — время до задержки и сама задержка.
    private func scheduleCaption(_ runtime: TripRuntime) -> String {
        guard let station = departureRuntime(runtime),
              let scheduled = station.station.departure else { return "" }
        var text = "по графику \(TripFormat.clock(scheduled, in: station.station.timeZone))"
        if let delay = runtime.delay, delay.minutes != 0 {
            text += " / " + TripFormat.signedMinutes(delay.minutes)
        }
        return text
    }

    private func dwellText(_ runtime: TripRuntime) -> String {
        guard let station = departureRuntime(runtime),
              let dwell = station.station.dwellMinutes, dwell > 0 else { return "" }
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
        guard let side = departureRuntime(runtime)?.station.platform else { return "—" }
        switch side {
        case .left: return "Левая"
        case .right: return "Правая"
        case .unknown: return "—"
        }
    }

    private func platformSymbol(_ runtime: TripRuntime) -> String? {
        guard let side = departureRuntime(runtime)?.station.platform else { return nil }
        switch side {
        case .left: return "arrow.left.to.line"
        case .right: return "arrow.right.to.line"
        case .unknown: return nil
        }
    }

    // MARK: - Map

    /// Секция «КАРТА»: капс-подпись с линией, карта 240, тап открывает полный экран.
    private func mapSection(_ runtime: TripRuntime) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader("КАРТА")
                .padding(.horizontal, Theme.Space.screen)
            RouteMapCard(
                runtime: runtime,
                height: Metrics.mapHeight,
                interactive: false,
                onSelectStation: { store.selectedStationID = $0 },
                onOpen: { isShowingMap = true }
            )
            .task(id: runtime.trip.id) {
                RouteGeometryLoader.shared.load(trip: runtime.trip)
            }
        }
    }

    /// Заголовок секции v4: капс-label 10, трекинг 1.2, линия до края.
    private func sectionHeader(_ title: LocalizedStringKey) -> some View {
        HStack(spacing: Theme.Space.s) {
            Text(title)
                .font(Theme.Typo.caption)
                .tracking(Metrics.capsTracking)
                .foregroundStyle(Theme.Color.textTertiary)
                .lineLimit(1)
                .fixedSize()
            Rectangle()
                .fill(Theme.Color.separator)
                .frame(height: Metrics.hairline)
        }
        .padding(.top, Metrics.sectionHeaderTop)
        .padding(.bottom, Metrics.sectionHeaderBottom)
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
            .padding(.horizontal, Theme.Space.screen)
            .padding(.top, Metrics.sectionHeaderTop)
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
        guard autoScroll, !didAutoScroll else { return }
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
        guard autoScroll, didAutoScroll, !store.demoFlags.scrolled,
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

    static let trainScale: CGFloat = 0.7
    static let headerTextGap: CGFloat = 2
    static let capsTracking: CGFloat = 1.2
    static let captionScale: CGFloat = 0.85
    static let dataSpacing: CGFloat = 3
    static let platformGlyphFont = Font.system(size: 9, weight: .semibold)

    static let mapHeight: CGFloat = 240
    static let sectionHeaderTop: CGFloat = 16
    static let sectionHeaderBottom: CGFloat = 6

    static let menuFont = Font.system(size: 18, weight: .regular)
    static let menuHit: CGFloat = 28
    static let chipTop: CGFloat = 2
    static let hairline: CGFloat = 1

    static let autoScrollDelay: UInt64 = 70_000_000
    static let scrollAnimation: Double = 0.35
    static let pillAnimation: Double = 0.2
}
