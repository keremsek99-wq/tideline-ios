import SwiftUI

/// Onboarding → scan → reveal → the island. Returning users land on the island.
struct RootView: View {
    @EnvironmentObject private var store: ProfileStore

    enum Stage: Hashable {
        case onboarding, scan, reveal, main
        #if DEBUG
        /// Screenshot-only: the paywall on its own (App Store review screenshot).
        case paywall
        #endif
    }

    @State private var stage: Stage = .onboarding
    @State private var didDecide = false

    var body: some View {
        ZStack {
            Theme.abyss.ignoresSafeArea()
            switch stage {
            case .onboarding:
                OnboardingView { go(.scan) }
                    .transition(.opacity)
            case .scan:
                ScanView(onBack: { go(.onboarding) }, onDone: { go(.reveal) })
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            case .reveal:
                RevealView { go(.main) }
                    .transition(.opacity)
            case .main:
                MainView(onRescan: { go(.scan) })
                    .transition(.opacity)
            #if DEBUG
            case .paywall:
                PaywallView()
            #endif
            }
        }
        .onAppear {
            guard !didDecide else { return }
            didDecide = true
            #if DEBUG
            if let screen = UserDefaults.standard.string(forKey: "screen"), let forced = Self.stage(named: screen) {
                stage = forced
                return
            }
            #endif
            stage = store.profile == nil ? .onboarding : .main
        }
        .onChange(of: store.profile == nil) { _, cleared in
            // "Delete my data" empties the store: start over.
            if cleared && stage == .main { go(.onboarding) }
        }
    }

    private func go(_ next: Stage) {
        withAnimation(.easeInOut(duration: 0.45)) { stage = next }
    }

    #if DEBUG
    private static func stage(named name: String) -> Stage? {
        switch name {
        case "onboarding": return .onboarding
        case "scan": return .scan
        case "reveal": return .reveal
        case "main": return .main
        case "paywall": return .paywall
        default: return nil
        }
    }
    #endif
}
