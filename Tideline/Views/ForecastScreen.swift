import Charts
import SwiftUI

struct ForecastScreen: View {
    @EnvironmentObject private var store: ProfileStore
    @EnvironmentObject private var pro: ProEntitlement

    @State private var scenarioID = "trend"
    @State private var months = 15.0
    @State private var playTask: Task<Void, Never>?
    @State private var showPaywall = false

    private let horizonMonths = 48.0

    var body: some View {
        let profile = store.profile ?? store.sample
        let tide = store.tide
        let scenario = tide.scenarios.first { $0.id == scenarioID } ?? tide.trend
        let shownMonths = pro.isPro ? months : 0
        let level = TideModel.level(atMonths: shownMonths, scenario: scenario, tide: tide)
        let share = TideModel.underwaterShare(profile.tasks, level: level)
        let start = TaskRow.measuredDate(tide)

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Kicker("Scenario model · now → \(TideModel.monthLabel(horizonMonths, from: start))")
                    Text("Flood forecast").font(Theme.serif(32)).foregroundStyle(Theme.bone)
                        .accessibilityAddTraits(.isHeader)
                }
                .padding(.horizontal, 24)

                scenarioPicker(tide.scenarios)
                    .padding(.horizontal, 24)

                ZStack(alignment: .top) {
                    TerrainView(island: store.island ?? store.sampleIsland, level: level)
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(TideModel.monthLabel(shownMonths, from: start)).font(Theme.serif(30))
                            Text("waterline \(Int(level.rounded())) / 100").font(Theme.mono(11)).foregroundStyle(Theme.muted)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(Int((share * 100).rounded()))%").font(Theme.serif(30))
                                .foregroundStyle(share > 0.5 ? Theme.signalSoft : Theme.tide)
                            Text("of week underwater").font(Theme.mono(11)).foregroundStyle(Theme.muted)
                        }
                    }
                    .foregroundStyle(Theme.bone)
                    .padding(.horizontal, 24)
                    .accessibilityElement(children: .combine)
                }

                // A VStack, not a Group: a Group would repeat the blur and the lock card on every child.
                VStack(alignment: .leading, spacing: 14) {
                    chart(profile: profile, tide: tide)
                        .frame(height: 110)
                        .padding(.horizontal, 24)

                    VStack(spacing: 4) {
                        Slider(value: $months, in: 0...horizonMonths, step: 1) { Text("Months from now") }
                            .tint(Theme.tide)
                        HStack {
                            ForEach(0..<5) { k in
                                Text(k == 0 ? "NOW" : TideModel.monthLabel(Double(k) * 12, from: start))
                                    .font(Theme.mono(10)).foregroundStyle(Theme.faint)
                                if k < 4 { Spacer() }
                            }
                        }
                    }
                    .padding(.horizontal, 24)

                    HStack(spacing: 12) {
                        Button { togglePlay() } label: {
                            Image(systemName: playTask == nil ? "play.fill" : "pause.fill")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundStyle(Theme.abyss)
                                .frame(width: 48, height: 48)
                                .background(Circle().fill(Theme.bone))
                        }
                        .accessibilityLabel(playTask == nil ? "Play the tide" : "Pause")
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Play the tide").font(Theme.sans(15, weight: .semibold)).foregroundStyle(Theme.bone)
                            Text(horizonLine(profile: profile, scenario: scenario, tide: tide, start: start))
                                .font(Theme.mono(11)).foregroundStyle(Theme.muted)
                        }
                    }
                    .padding(.horizontal, 24)

                    nextToFlood(profile: profile, level: level, scenario: scenario, tide: tide, start: start)
                        .padding(.horizontal, 24)
                }
                .blur(radius: pro.isPro ? 0 : 7)
                .allowsHitTesting(pro.isPro)
                .overlay {
                    if !pro.isPro { lockCard }
                }
            }
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .abyssBackground()
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .onDisappear { stopPlay() }
    }

    private func scenarioPicker(_ scenarios: [Scenario]) -> some View {
        HStack(spacing: 8) {
            ForEach(scenarios) { s in
                let on = s.id == scenarioID
                let color = Self.color(for: s.id)
                Button {
                    withAnimation(.easeInOut(duration: 0.5)) { scenarioID = s.id }
                } label: {
                    VStack(spacing: 2) {
                        Text(s.label).font(Theme.sans(14, weight: .semibold))
                        Text("×2 every \(Self.monthsText(s.doublingMonths)) mo").font(Theme.mono(10)).opacity(0.8)
                    }
                    .foregroundStyle(on ? color : Theme.bone.opacity(0.8))
                    .frame(maxWidth: .infinity, minHeight: 46)
                    .background(RoundedRectangle(cornerRadius: 12).fill(on ? color.opacity(0.08) : .clear))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? color : Theme.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private struct Point: Identifiable {
        let id = UUID()
        let scenario: String
        let month: Double
        let share: Double
    }

    private func chart(profile: WorkProfile, tide: TideConfig) -> some View {
        var points: [Point] = []
        for s in tide.scenarios {
            for m in stride(from: 0.0, through: horizonMonths, by: 1) {
                let lvl = TideModel.level(atMonths: m, scenario: s, tide: tide)
                points.append(Point(scenario: s.label, month: m, share: TideModel.underwaterShare(profile.tasks, level: lvl) * 100))
            }
        }
        let selectedLabel = tide.scenarios.first { $0.id == scenarioID }?.label ?? "Trend"
        return Chart {
            RuleMark(y: .value("Half your week", 50))
                .foregroundStyle(Theme.lineStrong)
                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
            ForEach(points) { p in
                LineMark(x: .value("Month", p.month), y: .value("Underwater %", p.share), series: .value("Scenario", p.scenario))
                    .interpolationMethod(.stepEnd)
                    .foregroundStyle(by: .value("Scenario", p.scenario))
                    .lineStyle(StrokeStyle(lineWidth: p.scenario == selectedLabel ? 2.2 : 1.2))
                    .opacity(p.scenario == selectedLabel ? 1 : 0.35)
            }
            RuleMark(x: .value("Now", months))
                .foregroundStyle(Theme.bone.opacity(0.5))
        }
        .chartForegroundStyleScale(["Drift": Theme.mist, "Trend": Theme.tide, "FOOM": Theme.signal])
        .chartYScale(domain: 0...100)
        .chartXAxis(.hidden)
        .chartYAxis {
            AxisMarks(values: [0, 50, 100]) { value in
                AxisValueLabel { Text("\(value.as(Int.self) ?? 0)%").font(Theme.mono(9)).foregroundStyle(Theme.faint) }
            }
        }
        .chartLegend(.hidden)
        .accessibilityLabel("Share of your week underwater over the next four years, for each scenario.")
    }

    private func nextToFlood(profile: WorkProfile, level: Double, scenario: Scenario, tide: TideConfig, start: Date) -> some View {
        let next = profile.tasks.filter { $0.elevation >= level }.sorted { $0.elevation < $1.elevation }.prefix(3)
        return VStack(alignment: .leading, spacing: 6) {
            Kicker("Next to flood")
            if next.isEmpty {
                Text("The whole island is underwater here. Time to build a boat: put your hours into directing the AI that does this work.")
                    .font(Theme.sans(14)).foregroundStyle(Theme.shore)
            }
            ForEach(Array(next)) { task in
                let m = TideModel.monthsUntilFlood(elevation: task.elevation, scenario: scenario, tide: tide)
                HStack {
                    Text(task.name).font(Theme.sans(14)).foregroundStyle(Theme.bone)
                    Spacer()
                    Text(m > horizonMonths ? "after \(TideModel.monthLabel(horizonMonths, from: start))" : "~\(TideModel.monthLabel(m, from: start))")
                        .font(Theme.mono(11)).foregroundStyle(Theme.shore)
                }
                .frame(minHeight: 30)
                Divider().overlay(Theme.line)
            }
        }
    }

    private var lockCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "lock").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.signalSoft)
            Text("Your forecast to 2030 is ready").font(Theme.sans(17, weight: .semibold)).foregroundStyle(Theme.bone)
            Text("Scrub through Drift, Trend and FOOM and see which task floods when.")
                .font(Theme.sans(14)).foregroundStyle(Theme.mist).multilineTextAlignment(.center)
            Button("Unlock the forecast") { showPaywall = true }
                .buttonStyle(PrimaryButtonStyle())
        }
        .padding(22)
        .background(RoundedRectangle(cornerRadius: 20).fill(Theme.trench.opacity(0.96)))
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.line, lineWidth: 1))
        .padding(.horizontal, 24)
    }

    private func horizonLine(profile: WorkProfile, scenario: Scenario, tide: TideConfig, start: Date) -> String {
        guard let h = TideModel.horizonMonths(profile.tasks, scenario: scenario, tide: tide) else {
            return "\(scenario.label): your week stays mostly dry"
        }
        if h < 1 { return "\(scenario.label): half your week is already underwater" }
        if h > horizonMonths { return "\(scenario.label): half your week stays dry past \(TideModel.monthLabel(horizonMonths, from: start))" }
        return "\(scenario.label): half your week underwater by \(TideModel.monthLabel(h, from: start))"
    }

    private func togglePlay() {
        if playTask != nil {
            stopPlay()
            return
        }
        if months >= horizonMonths { months = 0 }
        playTask = Task { @MainActor in
            while !Task.isCancelled && months < horizonMonths {
                try? await Task.sleep(nanoseconds: 120_000_000)
                withAnimation(.linear(duration: 0.12)) { months = min(horizonMonths, months + 1) }
            }
            playTask = nil
        }
    }

    private func stopPlay() {
        playTask?.cancel()
        playTask = nil
    }

    static func color(for scenarioID: String) -> Color {
        switch scenarioID {
        case "drift": return Theme.mist
        case "foom": return Theme.signal
        default: return Theme.tide
        }
    }

    static func monthsText(_ m: Double) -> String {
        m.rounded() == m ? "\(Int(m))" : String(format: "%.3g", m)
    }
}
