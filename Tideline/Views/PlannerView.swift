import SwiftUI

/// Pro: move hours between tasks and watch the island and the horizon respond.
struct PlannerView: View {
    @EnvironmentObject private var store: ProfileStore
    @EnvironmentObject private var pro: ProEntitlement
    @Environment(\.dismiss) private var dismiss

    @State private var hours: [String: Double] = [:]
    @State private var plannedIsland: IslandModel?
    @State private var detail: WorkTask?
    @State private var showPaywall = false
    @State private var started = false

    var body: some View {
        let profile = store.profile ?? store.sample
        let tide = store.tide
        let water = TideModel.waterLevel(tide)
        let planned = profile.withHours(hours)
        let tasks = planned.tasks.sorted { $0.elevation > $1.elevation }

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                TerrainView(island: plannedIsland ?? store.island ?? store.sampleIsland, level: water)
                    .accessibilityLabel("Your island with the planned hours.")
                comparison(now: profile, plan: planned, tide: tide)
                    .padding(.horizontal, 24)

                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 2) {
                        ForEach(tasks) { task in
                            HourRow(
                                task: task,
                                status: TideModel.status(of: task, in: planned.tasks, tide: tide),
                                original: profile.tasks.first { $0.id == task.id }?.hoursPerWeek ?? task.hoursPerWeek,
                                hours: binding(for: task),
                                onInfo: { detail = task }
                            )
                        }
                    }
                    HStack(spacing: 10) {
                        Button("Suggest a plan") {
                            withAnimation(.easeInOut(duration: 0.4)) { hours = Self.suggestion(profile.tasks, tide: tide) }
                        }
                        .buttonStyle(GhostButtonStyle())
                        Button("Reset") {
                            withAnimation(.easeInOut(duration: 0.4)) { hours = Self.current(profile.tasks) }
                        }
                        .buttonStyle(GhostButtonStyle())
                    }
                    Button("Save as my plan") {
                        store.savePlan(hours)
                        dismiss()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    Text("A plan is a target, not a prediction. Hand the underwater hours to AI and put them where you stand highest.")
                        .font(Theme.sans(12)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 12)
                .blur(radius: pro.isPro ? 0 : 6)
                .allowsHitTesting(pro.isPro)
                .overlay {
                    if !pro.isPro { lockCard }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .abyssBackground()
        .presentationDragIndicator(.visible)
        .onAppear {
            guard !started else { return }
            started = true
            // Free users see what a suggested plan would do; Pro users start from their saved plan.
            if pro.isPro {
                hours = store.plan ?? Self.current(profile.tasks)
            } else {
                hours = Self.suggestion(profile.tasks, tide: tide)
            }
        }
        .task(id: hours) {
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            plannedIsland = IslandModel(tasks: (store.profile ?? store.sample).withHours(hours).tasks)
        }
        .sheet(item: $detail) { task in
            TaskDetailSheet(task: task, tasks: planned.tasks)
        }
        .sheet(isPresented: $showPaywall) { PaywallView() }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Kicker("Plan your climb")
                Text("Rebalance your week").font(Theme.serif(32)).foregroundStyle(Theme.bone)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).frame(width: 40, height: 40)
            }
            .foregroundStyle(Theme.bone)
            .accessibilityLabel("Close")
        }
        .padding(.horizontal, 24)
        .padding(.top, 16)
    }

    private func comparison(now: WorkProfile, plan: WorkProfile, tide: TideConfig) -> some View {
        let water = TideModel.waterLevel(tide)
        let shareNow = TideModel.underwaterShare(now.tasks, level: water)
        let sharePlan = TideModel.underwaterShare(plan.tasks, level: water)
        let horizonNow = TideModel.horizonMonths(now.tasks, scenario: tide.trend, tide: tide)
        let horizonPlan = TideModel.horizonMonths(plan.tasks, scenario: tide.trend, tide: tide)
        return HStack(spacing: 10) {
            CompareTile(title: "Underwater", now: Self.percent(shareNow), plan: Self.percent(sharePlan),
                        better: sharePlan < shareNow - 0.005)
            CompareTile(title: "Horizon", now: Self.horizon(horizonNow), plan: Self.horizon(horizonPlan),
                        better: (horizonPlan ?? 0) > (horizonNow ?? 0) + 0.5)
            CompareTile(title: "Hours", now: Format.hours(now.totalHours), plan: Format.hours(plan.totalHours), better: false)
        }
    }

    private var lockCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.signalSoft)
            Text("Plan your climb with Pro").font(Theme.sans(17, weight: .semibold)).foregroundStyle(Theme.bone)
            Text("Above is a suggested plan for your week. Move the hours yourself and keep the plan on your island.")
                .font(Theme.sans(14)).foregroundStyle(Theme.mist).multilineTextAlignment(.center)
            Button("Unlock planning") { showPaywall = true }
                .buttonStyle(PrimaryButtonStyle())
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.trench.opacity(0.96)))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.line, lineWidth: 1))
        .padding(.horizontal, 24)
    }

    private func binding(for task: WorkTask) -> Binding<Double> {
        Binding(
            get: { hours[task.id] ?? task.hoursPerWeek },
            set: { hours[task.id] = $0 }
        )
    }

    // MARK: Plans

    static func current(_ tasks: [WorkTask]) -> [String: Double] {
        Dictionary(tasks.map { ($0.id, $0.hoursPerWeek) }, uniquingKeysWith: { first, _ in first })
    }

    /// Hand half of each underwater task's hours to AI and move them to the dry tasks,
    /// more to the higher ones. The week's total stays the same.
    static func suggestion(_ tasks: [WorkTask], tide: TideConfig) -> [String: Double] {
        let water = TideModel.waterLevel(tide)
        var out = current(tasks)
        let under = tasks.filter { $0.elevation < water }
        let dry = tasks.filter { $0.elevation >= water }.sorted { $0.elevation > $1.elevation }
        guard !under.isEmpty, !dry.isEmpty else { return out }
        var freed = 0.0
        for task in under {
            let cut = (task.hoursPerWeek * 0.5 * 2).rounded(.down) / 2
            out[task.id] = task.hoursPerWeek - cut
            freed += cut
        }
        let weights = dry.map { max(1, $0.elevation - water) }
        let total = weights.reduce(0, +)
        var given = 0.0
        for (i, task) in dry.enumerated() {
            let share = i == dry.count - 1 ? freed - given : ((freed * weights[i] / total) * 2).rounded() / 2
            out[task.id] = (out[task.id] ?? task.hoursPerWeek) + share
            given += share
        }
        return out
    }

    static func percent(_ share: Double) -> String { "\(Int((share * 100).rounded()))%" }

    static func horizon(_ months: Double?) -> String {
        guard let months else { return "—" }
        if months >= 48 { return "48+ mo" }
        if months <= 0 { return "now" }
        if months < 1 { return "< 1 mo" }
        return "\(Int(months.rounded())) mo"
    }
}

private struct CompareTile: View {
    let title: String
    let now: String
    let plan: String
    let better: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Kicker(title)
            Text(plan).font(Theme.sans(20, weight: .semibold))
                .foregroundStyle(better ? Theme.signalSoft : Theme.bone)
                .contentTransition(.numericText())
            Text("now \(now)").font(Theme.mono(10.5)).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

struct HourRow: View {
    let task: WorkTask
    let status: TaskStatus
    let original: Double
    @Binding var hours: Double
    let onInfo: () -> Void

    var body: some View {
        let color = Theme.color(for: status)
        HStack(spacing: 10) {
            Button(action: onInfo) {
                HStack(spacing: 10) {
                    Circle().fill(color).frame(width: 9, height: 9)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.name).font(Theme.sans(15, weight: .medium)).foregroundStyle(Theme.bone)
                        Text(delta).font(Theme.mono(10.5)).foregroundStyle(Theme.muted)
                    }
                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows why this task stands where it does")

            stepButton("minus", enabled: hours > 0) { hours = max(0, hours - 1) }
                .accessibilityLabel("One hour less on \(task.name)")
            Text(Format.hours(hours)).font(Theme.mono(13)).foregroundStyle(Theme.bone)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 58)
                .contentTransition(.numericText())
            stepButton("plus", enabled: hours < 60) { hours = min(60, hours + 1) }
                .accessibilityLabel("One hour more on \(task.name)")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .animation(.easeOut(duration: 0.2), value: hours)
    }

    private var delta: String {
        let d = hours - original
        if abs(d) < 0.01 { return status.title }
        return "\(status.title) · \(d > 0 ? "+" : "−")\(Format.hours(abs(d)))"
    }

    private func stepButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .bold))
                .frame(width: 34, height: 34)
                .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
        }
        .foregroundStyle(enabled ? Theme.bone : Theme.faint)
        .disabled(!enabled)
    }
}
