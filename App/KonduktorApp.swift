import SwiftUI

@main
struct KonduktorApp: App {
    @StateObject private var store = TripStore.bootstrap()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .preferredColorScheme(.dark)
        }
    }
}
