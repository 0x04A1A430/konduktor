import SwiftUI
import Core

enum AppTab: String, CaseIterable, Hashable {
    case trip
    case checks
    case settings

    var title: LocalizedStringKey {
        switch self {
        case .trip: return "Рейс"
        case .checks: return "Учёт"
        case .settings: return "Настройки"
        }
    }

    var symbol: String {
        switch self {
        case .trip: return "tram.fill"
        case .checks: return "checklist"
        case .settings: return "gearshape.fill"
        }
    }
}

extension Notification.Name {
    /// «История» из настроек: корень показывает шторку истории.
    static let konduktorOpenHistory = Notification.Name("konduktor.openHistory")
}

struct RootView: View {
    @EnvironmentObject private var store: TripStore
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: AppTab = .trip
    @State private var isShowingHistory = false

    var body: some View {
        Group {
            if let demo = store.demoFlags.screen {
                demoContent(demo)
            } else {
                tabs
            }
        }
        .tint(Theme.Color.accent)
        .task {
            ScheduleCatalog.preload()
            // Иконка могла остаться от прошлой установки: приводим её к выбранному акценту.
            AppIconChanger.apply(Theme.AccentChoice.current)
        }
        .onReceive(NotificationCenter.default.publisher(for: .konduktorOpenTrip)) { _ in
            // Тап по баннеру рейса: только когда рейс есть.
            guard store.trip != nil else { return }
            tab = .trip
        }
        .onReceive(NotificationCenter.default.publisher(for: .konduktorOpenHistory)) { _ in
            isShowingHistory = true
        }
        .onReceive(NotificationCenter.default.publisher(for: .konduktorDelayDelta)) { _ in
            guard store.trip != nil else { return }
            let delta = UserDefaults.standard.integer(forKey: StorageKey.pendingDelayDelta)
            guard delta != 0 else { return }
            store.setDelay(store.delayMinutes + delta)
            UserDefaults.standard.removeObject(forKey: StorageKey.pendingDelayDelta)
        }
        .onAppear {
            // Ярлык с иконки мог прийти до появления корня.
            QuickActions.consumePending(store: store)
        }
        .onReceive(NotificationCenter.default.publisher(for: .konduktorQuickActionReceived)) { _ in
            QuickActions.consumePending(store: store)
        }
        .onChangeCompat(of: scenePhase) { phase in
            guard phase == .active else { return }
            // В фоне таймер не тикал: пересчитываем сразу, не ждём секунды.
            store.refresh()
            QuickActions.consumePending(store: store)
        }
        .fullScreenCover(isPresented: $store.isShowingNewTrip, onDismiss: {
            store.isShowingNewTrip = false
        }) {
            NewTripScreen(now: store.now) { trip in
                store.startTrip(trip)
                store.isShowingNewTrip = false
            }
        }
        .sheet(isPresented: $store.isShowingDelaySheet) {
            DelaySheet(initialMinutes: store.delayMinutes) { minutes in
                store.setDelay(minutes)
            }
            .sheetBackground()
        }
        .sheet(isPresented: $isShowingHistory) {
            HistorySheet()
                .presentationDetents([.large])
                .sheetBackground()
        }
        .sheet(isPresented: stationSheetBinding) {
            if let id = store.selectedStationID {
                StationSheet(store: store, stationID: id)
                    .sheetBackground()
                    .presentationDetents([.medium, .large])
            }
        }
    }

    private var stationSheetBinding: Binding<Bool> {
        Binding(
            get: { store.selectedStationID != nil },
            set: { if !$0 { store.selectedStationID = nil } }
        )
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            TripScreen()
                .tag(AppTab.trip)
                .tabItem { Label(AppTab.trip.title, systemImage: AppTab.trip.symbol) }

            ChecksScreen()
                .tag(AppTab.checks)
                .tabItem { Label(AppTab.checks.title, systemImage: AppTab.checks.symbol) }

            SettingsScreen()
                .tag(AppTab.settings)
                .tabItem { Label(AppTab.settings.title, systemImage: AppTab.settings.symbol) }
        }
        .appTabBarBackground()
    }

    @ViewBuilder
    private func demoContent(_ name: String) -> some View {
        // `-screen history` больше не таб: история живёт в шторке из настроек.
        if name == "history" {
            HistoryScreen()
        } else {
            switch AppTab(rawValue: name) ?? .trip {
            case .trip:
                TripScreen()
            case .checks:
                ChecksScreen()
            case .settings:
                SettingsScreen()
            }
        }
    }
}

// MARK: - History sheet

/// Шторка истории без внешнего `NavigationStack`: свой заголовок и «Готово».
private struct HistorySheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Theme.Space.s) {
                Text("История")
                    .font(Theme.Typo.title1)
                    .foregroundStyle(Theme.Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                Spacer(minLength: Theme.Space.s)

                Button("Готово") {
                    dismiss()
                }
                .buttonStyle(SecondaryButton())
            }
            .padding(.horizontal, Theme.Space.screen)
            .padding(.top, Theme.Space.xl)
            .padding(.bottom, Theme.Space.m)

            Rule(
                color: Theme.Color.borderSubtle,
                height: Theme.Metric.hairline
            )

            HistoryScreen()
                .toolbar(.hidden, for: .navigationBar)
        }
        .background(Theme.Color.sheet.ignoresSafeArea())
    }
}

@available(iOS 17.0, *)
#Preview {
    let trips = TripStore(
        clock: FixedClock(now: DemoData.fixedNow),
        persistence: .none
    )
    return RootView()
        .environmentObject(trips)
        .environmentObject(ChecklistStore(trips: trips, persistence: false))
        .preferredColorScheme(.dark)
}
