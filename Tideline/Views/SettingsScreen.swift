import StoreKit
import SwiftUI

struct SettingsScreen: View {
    @EnvironmentObject private var store: ProfileStore
    @EnvironmentObject private var pro: ProEntitlement
    let onRescan: () -> Void

    @State private var confirmDelete = false
    @State private var showPaywall = false
    @State private var manageSubscription = false

    var body: some View {
        let tide = store.tide
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Kicker("Your role")
                    Text(store.profile?.role ?? "Not scanned yet").font(Theme.sans(17, weight: .semibold))
                }
                .padding(.vertical, 4)
                Button("Rescan my week", action: onRescan)
            }

            Section("Above Water Pro") {
                if pro.isPro {
                    Label("Pro is active", systemImage: "checkmark.seal")
                    Button("Manage subscription") { manageSubscription = true }
                } else {
                    Button("See Pro") { showPaywall = true }
                }
                Button("Restore purchases") { Task { await pro.restore() } }
            }

            Section("How we measure") {
                Text("Each task's elevation is how long a stretch of autonomous work an AI would need to do one unit of it dependably, plus premiums for physical work, in-person trust, accountability and ambiguity. Tasks are matched to O*NET task statements and their exposure ratings (Eloundou et al., 2023).")
                    .font(Theme.sans(14)).foregroundStyle(Theme.mist)
                Text("The water is the frontier's measured task horizon (\(tide.source): \(Int(tide.h50Hours)) h at 50% success), counted at \(Int((tide.reliability * 100).rounded()))% for dependable hand-off. One doubling of that horizon raises the water by \(String(format: "%.1f", TideModel.pointsPerDoubling)) points.")
                    .font(Theme.sans(14)).foregroundStyle(Theme.mist)
                Text("These are model estimates, not predictions about your job. Underwater means AI can do the task end to end, not that the job disappears.")
                    .font(Theme.sans(14)).foregroundStyle(Theme.mist)
            }

            Section {
                Link("Privacy policy", destination: AppConfig.privacyURL)
                Link("Terms of use", destination: AppConfig.termsURL)
                Button("Delete my data", role: .destructive) { confirmDelete = true }
            }
        }
        .scrollContentBackground(.hidden)
        .abyssBackground()
        .foregroundStyle(Theme.bone)
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .manageSubscriptionsSheet(isPresented: $manageSubscription)
        .confirmationDialog("Delete your island and scan data?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { Task { await store.reset() } }
        } message: {
            Text("This removes your tasks from this phone and from our server. Subscriptions are managed by Apple and are not affected.")
        }
    }
}
