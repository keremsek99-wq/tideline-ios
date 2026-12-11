import SwiftUI

/// Onboarding → scan → reveal → the island. Returning users land on the island.
struct RootView: View {
    @EnvironmentObject private var store: ProfileStore

    enum Stage: Hashable {
        case onboarding, scan, reveal, main
        #if DEBUG
        /// Screenshot-only screens shown on their own.
        case paywall, planner, taskDetail, checkIn, atlasCard, editWeek, atlasDetail, duel, logbook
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
            case .planner:
                PlannerView()
            case .checkIn:
                CheckInView()
            case .editWeek:
                EditWeekView()
            case .atlasDetail:
                // CI: opens one occupation straight away (and builds it on the live backend if needed).
                let soc = UserDefaults.standard.string(forKey: "atlasSoc") ?? "29-1215.00"
                NavigationStack {
                    AtlasDetailView(occupation: Backend.Occupation(
                        socCode: soc,
                        title: UserDefaults.standard.string(forKey: "atlasTitle") ?? "Family Medicine Physicians"))
                }
            case .logbook:
                let _ = Self.seedLogbook()
                LogbookView()
            case .duel:
                DuelView(mode: UserDefaults.standard.bool(forKey: "duelEndless") ? .endless : .daily)
            case .atlasCard:
                let sample = store.sample
                AtlasShareCard(title: "Software Developers", island: IslandModel(tasks: sample.tasks),
                               tasks: sample.tasks, tide: store.tide, mine: sample.withHours([:]))
            case .taskDetail:
                let sample = store.profile ?? store.sample
                if let task = sample.tasks.max(by: { $0.hoursPerWeek < $1.hoursPerWeek }) {
                    TaskDetailSheet(task: task, tasks: sample.tasks)
                }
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
        case "planner": return .planner
        case "taskdetail": return .taskDetail
        case "checkin": return .checkIn
        case "atlascard": return .atlasCard
        case "atlasdetail": return .atlasDetail
        case "duel": return .duel
        case "logbook": return .logbook
        case "editweek": return .editWeek
        default: return nil
        }
    }

    /// CI: a few opened islands and duel rounds so the Logbook has something to show.
    private static func seedLogbook() {
        let log = Logbook()
        log.visit(soc: "15-1252.00", title: "Software Developers", underwater: 0.91)
        log.visit(soc: "47-2111.00", title: "Electricians", underwater: 0.13)
        log.visit(soc: "11-2021.00", title: "Marketing Managers", underwater: 0.0)
        for i in 0..<12 { log.duel(right: i % 4 != 0) }
    }
    #endif
}
