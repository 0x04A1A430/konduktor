import SwiftUI

@main
struct KonduktorApp: App {
    @StateObject private var store = TripStore.bootstrap()

    /// nil == следовать системной теме.
    @AppStorage(StorageKey.appearance) private var appearanceRaw = Theme.Appearance.system.rawValue

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(Theme.Appearance.apply(appearanceRaw))
        }
    }
}
