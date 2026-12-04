import SwiftUI

struct RevealView: View {
    @EnvironmentObject private var store: ProfileStore
    let onContinue: () -> Void

    @State private var level = 0.0
    @State private var percent = 0.0
    @State private var settled = false
    @State private var showPaywall = false

    private var profile: WorkProfile { store.profile ?? store.sample }

    var body: some View {
        let tasks = profile.tasks
        let tide = store.tide
        let total = profile.totalHours
        let under = tasks.filter { $0.elevation < store.waterLevel }.reduce(0) { $0 + $1.hoursPerWeek }
        let statuses = tasks.map { TideModel.status(of: $0, in: tasks, tide: tide) }
        let horizon = TideModel.horizonMonths(tasks, scenario: tide.trend, tide: tide)

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Kicker("Your waterline", color: Theme.tide)
                Spacer()
                Kicker(Date.now.formatted(.dateTime.day().month(.abbreviated).year()))
            }
            .padding(.horizontal, 24)
            .padding(.top, 10)

            TerrainView(island: store.island ?? store.sampleIsland, level: level)
                .accessibilityLabel("Your island. \(Int((TideModel.underwaterShare(tasks, level: store.waterLevel) * 100).rounded())) percent of your week is underwater.")

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .top, spacing: 2) {
                    CountingText(value: percent, font: Theme.serif(112))
                        .foregroundStyle(Theme.bone)
                    Text("%").font(Theme.serif(52)).foregroundStyle(Theme.tide).padding(.top, 10)
                }
                .accessibilityElement(children: .combine)
                Text("of your week is underwater.")
                    .font(Theme.sans(21, weight: .medium)).foregroundStyle(Theme.bone)
                    .accessibilityAddTraits(.isHeader)
                Text("\(Format.hours(under)) of \(Format.hours(total)) are tasks AI can already finish end to end.")
                    .font(Theme.sans(14)).foregroundStyle(Theme.mist)
            }
            .padding(.horizontal, 24)
            .padding(.top, -12)

            HStack(spacing: 8) {
                StatTile(title: "Horizon", value: Format.months(horizon), unit: horizon.map { $0 < 1 ? "" : "mo" } ?? "")
                let shoreCount = statuses.filter { $0 == .shoreline }.count
                let highCount = statuses.filter { $0 == .highGround || $0 == .summit }.count
                StatTile(title: "Shoreline", value: "\(shoreCount)", unit: shoreCount == 1 ? "task" : "tasks", color: Theme.shore)
                StatTile(title: "High ground", value: "\(highCount)", unit: highCount == 1 ? "task" : "tasks", color: Theme.signal)
            }
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .rise(settled, delay: 0)

            Text("Horizon: months until more than half your week is underwater, on today's trend. Underwater isn't fired: it's work that stops being what you're paid for.")
                .font(Theme.sans(12)).foregroundStyle(Theme.faint)
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .fixedSize(horizontal: false, vertical: true)
                .rise(settled, delay: 0.15)

            Spacer(minLength: 12)

            VStack(spacing: 10) {
                Button { showPaywall = true } label: {
                    Label("See your flood forecast to 2030", systemImage: "lock")
                }
                .buttonStyle(GhostButtonStyle())
                Button("Explore my island", action: onContinue)
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("explore")
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            .rise(settled, delay: 0.3)
        }
        .abyssBackground()
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .onAppear {
            let share = TideModel.underwaterShare(tasks, level: store.waterLevel) * 100
            withAnimation(.easeOut(duration: 2.8)) {
                level = store.waterLevel
                percent = share
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { settled = true }
        }
    }
}
