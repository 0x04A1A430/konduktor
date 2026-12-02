import SwiftUI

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
        .preferredColorScheme(.dark)
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            TripScreen()
                .tag(AppTab.trip)
                .tabItem { Label(AppTab.trip.title, systemImage: AppTab.trip.symbol) }

            HistoryScreen()
                .tag(AppTab.history)
                .tabItem { Label(AppTab.history.title, systemImage: AppTab.history.symbol) }

            SettingsScreen()
                .tag(AppTab.settings)
                .tabItem { Label(AppTab.settings.title, systemImage: AppTab.settings.symbol) }
        }
        .appTabBarBackground()
    }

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
