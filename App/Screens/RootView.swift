import SwiftUI
import Core

enum AppTab: String, CaseIterable, Hashable {
    case trip
    case history
    case settings

    var title: String {
        switch self {
        case .trip: return "Рейс"
        case .history: return "История"
        case .settings: return "Настройки"
        }
    }

    var symbol: String {
        switch self {
        case .trip: return "tram.fill"
        case .history: return "clock.arrow.circlepath"
        case .settings: return "gearshape.fill"
        }
    }
}

// MARK: - Metrics

private enum RootMetrics {
    static let barHeight: CGFloat = 62
    static let barMargin: CGFloat = 16
    static let barBottomGap: CGFloat = 8
    static let barPadding: CGFloat = 4
    static let itemHeight: CGFloat = 54
    static let iconSize: CGFloat = 24
    static let selectionOpacity: Double = 0.16
    static let hairlineWidth: CGFloat = 0.5
    static let shadowRadius: CGFloat = 16
    static let shadowOffsetY: CGFloat = 8
    static let animationDuration: Double = 0.22
    static let contentBottomInset: CGFloat = barHeight + 16
}

struct RootView: View {
    @EnvironmentObject private var store: TripStore
    @State private var tab: AppTab = .trip

    var body: some View {
        Group {
            if let demo = store.demoFlags.screen {
                demoContent(demo)
            } else {
                tabs
            }
        }
        .tint(Theme.Color.accent)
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

    // MARK: - Tabs

    private var tabs: some View {
        ZStack(alignment: .bottom) {
            tabContent
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    Color.clear
                        .frame(height: RootMetrics.contentBottomInset)
                        .allowsHitTesting(false)
                }

            tabBar
                .padding(.horizontal, RootMetrics.barMargin)
                .padding(.bottom, RootMetrics.barBottomGap)
        }
    }

    /// Все три экрана живут одновременно: состояние сохраняется при переключении.
    private var tabContent: some View {
        ZStack {
            screen(.trip, TripScreen())
            screen(.history, HistoryScreen())
            screen(.settings, SettingsScreen())
        }
        .animation(.easeInOut(duration: RootMetrics.animationDuration), value: tab)
    }

    @ViewBuilder
    private func screen<Content: View>(_ item: AppTab, _ content: Content) -> some View {
        content
            .opacity(tab == item ? 1 : 0)
            .allowsHitTesting(tab == item)
            .accessibilityHidden(tab != item)
    }

    // MARK: - Floating glass bar

    private var tabBar: some View {
        HStack(spacing: 0) {
            ForEach(AppTab.allCases, id: \.self) { item in
                tabBarButton(item)
            }
        }
        .background(alignment: .leading) {
            GeometryReader { geometry in
                let itemWidth = geometry.size.width / CGFloat(AppTab.allCases.count)
                Capsule()
                    .fill(Theme.Color.accent.opacity(RootMetrics.selectionOpacity))
                    .frame(width: itemWidth, height: RootMetrics.itemHeight)
                    .offset(x: itemWidth * CGFloat(selectedIndex))
            }
        }
        .padding(RootMetrics.barPadding)
        .frame(height: RootMetrics.barHeight)
        .glassSurface(in: Capsule(), interactive: false)
        .overlay(
            Capsule().strokeBorder(
                Theme.Color.stroke,
                lineWidth: RootMetrics.hairlineWidth
            )
        )
        .shadow(
            color: Theme.Color.heroShadow,
            radius: RootMetrics.shadowRadius,
            x: 0,
            y: RootMetrics.shadowOffsetY
        )
    }

    private func tabBarButton(_ item: AppTab) -> some View {
        Button {
            Haptics.selection()
            withAnimation(.easeInOut(duration: RootMetrics.animationDuration)) {
                tab = item
            }
        } label: {
            Image(systemName: item.symbol)
                .font(.system(size: RootMetrics.iconSize, weight: .medium))
                .foregroundStyle(tab == item ? Theme.Color.accent : Theme.Color.textSecondary)
                .frame(maxWidth: .infinity)
                .frame(height: RootMetrics.itemHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(tab == item ? [.isSelected] : [])
    }

    private var selectedIndex: Int {
        AppTab.allCases.firstIndex(of: tab) ?? 0
    }

    // MARK: - Demo

    @ViewBuilder
    private func demoContent(_ name: String) -> some View {
        switch AppTab(rawValue: name) ?? .trip {
        case .trip:
            TripScreen()
        case .history:
            HistoryScreen()
        case .settings:
            SettingsScreen()
        }
    }
}

@available(iOS 17.0, *)
#Preview {
    RootView()
        .environmentObject(
            TripStore(
                clock: FixedClock(now: DemoData.fixedNow),
                persistence: .none
            )
        )
        .preferredColorScheme(.dark)
}
