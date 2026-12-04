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
    @AppStorage(StorageKey.showMap) private var showMap = true
    /// Подтверждение «Завершить и обратно» из меню.
    @State private var isConfirmingEndAndReverse = false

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
                    onStart: { store.isShowingNewTrip = true }
                )
            }
        }
        .screenBackground()
        .alert("Завершить рейс?", isPresented: $isConfirmingEnd) {
            Button("Завершить", role: .destructive) {
                finishTrip()
            }
            Button("Отмена", role: .cancel) { }
        } message: {
            Text("Рейс уйдёт в историю, напоминания отключатся.")
        }
        .alert("Начать обратный рейс?", isPresented: $isConfirmingEndAndReverse) {
            Button("Завершить и обратно", role: .destructive) {
                finishTripAndReturn()
            }
            Button("Отмена", role: .cancel) { }
        } message: {
            reversePromptMessage
        }
    }

    // MARK: - Reverse trip

    /// Завершение рейса: без вопросов, экран уходит в пустое состояние.
    private func finishTrip() {
        store.endTrip()
    }

    /// Завершение и сразу обратный рейс из того же поезда.
    private func finishTripAndReturn() {
        guard store.trip != nil else { return }
        Haptics.impact()
        store.endTrip()
        store.startReverseTrip(turnaround: Metrics.reverseTurnaround)
    }

    /// «Обратный рейс 047Й, отправление 19:05» для настоящего обратного поезда,
    /// иначе «Поезд возвращается: 016А Саратов-1 → Москва-Павелецкая,
    /// отправление в 03:42».
    @ViewBuilder
    private var reversePromptMessage: some View {
        if let preview = reversePreview {
            if preview.isRealTrain {
                Text("Обратный рейс \(preview.trainNumber), отправление \(preview.departure)")
            } else {
                Text("Поезд возвращается: \(preview.trainNumber) \(preview.from) → \(preview.to), отправление в \(preview.departure)")
            }
        }
    }

    /// Обратный рейс по текущему — только для показа в подтверждении.
    private var reversePreview: ReversePreview? {
        guard let trip = store.trip else { return nil }

        // Настоящий обратный поезд из графика: 047Ж → 047Й.
        if let real = ReverseTripResolver.reverseTrip(
            of: trip,
            after: store.now,
            templates: ScheduleCatalog.all,
            timeZone: .current
        ),
           let first = real.stations.first,
           let departure = first.departure {
            return ReversePreview(
                trainNumber: real.trainNumber,
                from: first.name,
                to: real.stations.last?.name ?? first.name,
                departure: TripFormat.clock(departure, in: first.timeZone),
                isRealTrain: true
            )
        }

        let reversed = TripReversal.reversed(trip, turnaround: Metrics.reverseTurnaround)
        guard let first = reversed.stations.first,
              let last = reversed.stations.last,
              let departure = reversed.firstDeparture
        else { return nil }

        return ReversePreview(
            trainNumber: reversed.trainNumber,
            from: first.name,
            to: last.name,
            departure: TripFormat.clock(departure, in: first.timeZone),
            isRealTrain: false
        )
    }

    // MARK: - Content

    private func timetable(_ runtime: TripRuntime) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.l) {
                    header(runtime)
                        .padding(.top, Theme.Space.s)

                    hero(runtime)
                    if showMap {
                        mapCard(runtime)
                    }
                    infoCard(runtime)
                    hintCard
                    routeSection(runtime)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Theme.Space.screen)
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

    /// Минимальная шапка: номер поезда h2, маршрут с датой, меню справа.
    private func header(_ runtime: TripRuntime) -> some View {
        HStack(alignment: .top, spacing: Theme.Space.s) {
            VStack(alignment: .leading, spacing: Metrics.headerTextGap) {
                Text(runtime.trip.trainNumber)
                    .font(Theme.Typo.title1)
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

            tripMenu
        }
    }

    /// Меню действий рейса: завершение, завершение с обратным и правка задержки.
    private var tripMenu: some View {
        Menu {
            Button(role: .destructive) {
                Haptics.selection()
                isConfirmingEnd = true
            } label: {
                Label("Завершить рейс", systemImage: "flag.checkered")
            }
            if store.trip != nil {
                Button(role: .destructive) {
                    Haptics.selection()
                    isConfirmingEndAndReverse = true
                } label: {
                    Label("Завершить и обратно", systemImage: "arrow.uturn.backward")
                }
            }
            Button {
                Haptics.selection()
                store.isShowingDelaySheet = true
            } label: {
                Label("Изменить задержку", systemImage: "clock.badge.exclamationmark")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(Theme.Typo.headline)
                .foregroundStyle(Theme.Color.textSecondary)
                .frame(width: Theme.Metric.buttonHeight, height: Theme.Metric.buttonHeight)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("Действия рейса")
    }

    /// «Саратов-1 — Москва-Павелецкая · 3 — 4 дек»: маршрут и дни рейса.
    private func routeSubhead(_ runtime: TripRuntime) -> String {
        let stations = runtime.trip.stations
        let first = stations.first?.name ?? runtime.trip.routeTitle
        let last = stations.last?.name ?? ""
        let route = first == last || last.isEmpty ? first : "\(first) — \(last)"
        return "\(route) · \(tripDateRange(runtime))"
    }

    /// Дни рейса: первое отправление и последнее прибытие в их поясах.
    private func tripDateRange(_ runtime: TripRuntime) -> String {
        let stations = runtime.trip.stations
        let departureStation = stations.first { $0.departure != nil || $0.arrival != nil }
        let arrivalStation = stations.last { $0.arrival != nil || $0.departure != nil }
        let departure = runtime.trip.firstDeparture ?? runtime.trip.startDate
        let arrival = runtime.trip.lastArrival ?? departure
        return DayBoundaries.dateRange(
            from: departure,
            in: departureStation?.timeZone ?? .current,
            to: arrival,
            in: arrivalStation?.timeZone ?? .current
        )
    }

    // MARK: - Hero

    private func hero(_ runtime: TripRuntime) -> some View {
        HeroCard(
            runtime: runtime,
            showSeconds: showSeconds,
            onStatusTap: { store.isShowingDelaySheet = true },
            onQuickDelay: {
                Haptics.impact()
                store.setDelay(store.delayMinutes + 5)
            }
        )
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

    // MARK: - Map

    /// Карта в тихой рамке: радиус героя, контур 1pt, содержимое обрезано.
    private func mapCard(_ runtime: TripRuntime) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.hero, style: .continuous)
        return RouteMapCard(
            runtime: runtime,
            height: Metrics.mapHeight,
            interactive: false,
            onSelectStation: { store.selectedStationID = $0 },
            onOpen: { isShowingMap = true }
        )
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Color.line, lineWidth: 1))
        .task(id: runtime.trip.id) {
            RouteGeometryLoader.shared.load(trip: runtime.trip)
        }
    }

    // MARK: - Departure / platform

    /// Один тихий блок в две колонки: отправление и платформа.
    private func infoCard(_ runtime: TripRuntime) -> some View {
        Panel {
            HStack(alignment: .top, spacing: Theme.Space.l) {
                infoColumn("Отправление") {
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

                infoColumn("Платформа") {
                    HStack(spacing: Theme.Space.xs) {
                        if let symbol = platformSymbol(runtime) {
                            Image(systemName: symbol)
                                .font(Theme.Typo.caption)
                                .foregroundStyle(Theme.Color.textSecondary)
                                .accessibilityHidden(true)
                        }
                        Text(platformTitle(runtime))
                            .font(Theme.Typo.time)
                            .foregroundStyle(Theme.Color.textPrimary)
                            .lineLimit(1)
                    }

                    if !dwellText(runtime).isEmpty {
                        Text(dwellText(runtime))
                            .font(Theme.Typo.footnote)
                            .foregroundStyle(Theme.Color.textSecondary)
                            .lineLimit(1)
                    }
                }
            }
        }
    }

    private func infoColumn<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.xs) {
            SectionLabel(title)
            content()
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
        }
    }

    // MARK: - Route

    private func routeSection(_ runtime: TripRuntime) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s) {
            Text("Маршрут")
                .font(Theme.Typo.footnote.weight(.semibold))
                .foregroundStyle(Theme.Color.textSecondary)
                .padding(.top, Theme.Space.s)

            routeCard(runtime)
        }
    }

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

// MARK: - Reverse preview

/// Короткая выжимка обратного рейса для вопроса после завершения.
private struct ReversePreview {
    let trainNumber: String
    let from: String
    let to: String
    let departure: String
    /// true — настоящий обратный поезд из графика, false — зеркало рейса.
    let isRealTrain: Bool
}

// MARK: - Metrics

private enum Metrics {
    static let scrollSpace = "tripScroll"
    static let heroID = "tripHero"
    static let routeID = "tripRouteCard"

    static let trainScale: CGFloat = 0.7
    static let headerTextGap: CGFloat = 2
    /// Знак приложения в шапке: тайл 22, на 1 pt ниже — по центру строки номера.
    static let captionScale: CGFloat = 0.85
    static let mapHeight: CGFloat = 240

    /// Стоянка перед обратным рейсом та же, что считает `TripStore`.
    static let reverseTurnaround: TimeInterval = TripReversal.defaultTurnaround

    static let autoScrollDelay: UInt64 = 70_000_000
    static let scrollAnimation: Double = 0.35
    static let pillAnimation: Double = 0.2
}
