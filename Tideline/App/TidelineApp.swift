import SwiftUI

@main
struct TidelineApp: App {
    @StateObject private var store: ProfileStore
    @StateObject private var pro: ProEntitlement

    @MainActor
    init() {
        FontRegistry.registerBundledFonts()
        _store = StateObject(wrappedValue: ProfileStore())
        _pro = StateObject(wrappedValue: ProEntitlement.shared)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(store)
                .environmentObject(pro)
                .preferredColorScheme(.dark)
                .tint(Theme.tide)
                .task {
                    await pro.start()
                    await store.refreshTide()
                }
        }
    }
}
