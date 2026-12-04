import Charts
import SwiftUI

struct MainView: View {
    let onRescan: () -> Void

    enum Tab: String { case island, atlas, forecast, you }

    @State private var tab: Tab = {
        #if DEBUG
        if let name = UserDefaults.standard.string(forKey: "tab"), let forced = Tab(rawValue: name) { return forced }
        #endif
        return .island
    }()

    var body: some View {
        TabView(selection: $tab) {
            IslandScreen()
                .tabItem { Label("Island", systemImage: "mountain.2") }
                .tag(Tab.island)
            AtlasScreen()
                .tabItem { Label("Atlas", systemImage: "map") }
                .tag(Tab.atlas)
            ForecastScreen()
                .tabItem { Label("Forecast", systemImage: "chart.line.uptrend.xyaxis") }
                .tag(Tab.forecast)
            SettingsScreen(onRescan: onRescan)
                .tabItem { Label("You", systemImage: "person.crop.circle") }
                .tag(Tab.you)
        }
        .toolbarBackground(Theme.abyss, for: .tabBar)
        .toolbarBackground(.visible, for: .tabBar)
    }
}

struct IslandScreen: View {
    @EnvironmentObject private var store: ProfileStore
    @EnvironmentObject private var pro: ProEntitlement
    @State private var detail: WorkTask?
    @State private var showPlanner = false
    @State private var showCheckIn = false
    @State private var showEdit = false
    @State private var shareImage: Image?

    var body: some View {
        let profile = store.profile ?? store.sample
        let tide = store.tide
        let tasks = profile.tasks.sorted { $0.elevation < $1.elevation }
        let level = store.waterLevel

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Kicker(profile.role)
                        Text("Your island").font(Theme.serif(32)).foregroundStyle(Theme.bone)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Spacer()
                    if let shareImage {
                        ShareLink(item: shareImage, preview: SharePreview("My waterline", image: shareImage)) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 16, weight: .semibold))
                                .frame(width: 44, height: 44)
                                .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
                        }
                        .foregroundStyle(Theme.bone)
                        .accessibilityLabel("Share your waterline")
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)

                TerrainView(island: store.island ?? store.sampleIsland, level: level) { id in
                    detail = profile.tasks.first { $0.id == id }
                }
                .accessibilityLabel("Your island with the water at \(Int(level)) of 100.")
                .accessibilityHint("Tap a peak to open its task.")

                legend(tasks: tasks, tide: tide)
                    .padding(.horizontal, 24)

                VStack(spacing: 2) {
                    ForEach(tasks) { task in
                        TaskRow(task: task, status: TideModel.status(of: task, in: tasks, tide: tide), tide: tide) {
                            detail = task
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 14)

                if store.profile != nil {
                    Button { showEdit = true } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "slider.horizontal.3")
                            Text("Hours not quite right? Edit my week")
                        }
                        .font(Theme.sans(14, weight: .medium))
                        .foregroundStyle(Theme.tide)
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .accessibilityIdentifier("edit-week")
                    .padding(.horizontal, 24)
                }

                planCard(profile: profile, tide: tide)
                    .padding(.horizontal, 24)
                    .padding(.top, 18)

                weekCard(profile: profile, tide: tide)
                    .padding(.horizontal, 24)
                    .padding(.top, 10)

                Text("Water level from \(tide.source). Elevations are model estimates; see How we measure.")
                    .font(Theme.mono(10.5)).foregroundStyle(Theme.faint)
                    .padding(.horizontal, 24).padding(.vertical, 18)
            }
        }
        .abyssBackground()
        .task(id: profile) { shareImage = ShareCard.render(profile: profile, island: store.island ?? store.sampleIsland, tide: tide) }
        .sheet(item: $detail) { task in
            TaskDetailSheet(task: task, tasks: profile.tasks)
        }
        .sheet(isPresented: $showPlanner) { PlannerView() }
        .sheet(isPresented: $showCheckIn) { CheckInView() }
        .sheet(isPresented: $showEdit) { EditWeekView() }
    }

    /// Weekly check-in: a call to log the week, and once there are logs, the trend against scan and plan.
    private func weekCard(profile: WorkProfile, tide: TideConfig) -> some View {
        let water = TideModel.waterLevel(tide)
        let points: [WeekPoint] = store.checkIns.suffix(8).map {
            WeekPoint(date: $0.weekStart, share: TideModel.underwaterShare(profile.withHours($0.hours).tasks, level: water))
        }
        let scanShare = TideModel.underwaterShare(profile.tasks, level: water)
        let planShare: Double? = store.plan.map { TideModel.underwaterShare(profile.withHours($0).tasks, level: water) }
        let logged = store.thisWeek != nil
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(logged ? "This week is logged" : "Log this week").font(Theme.sans(16, weight: .semibold)).foregroundStyle(Theme.bone)
                    Text(points.isEmpty
                         ? "One minute: where did your hours actually go? Watch your island move week by week."
                         : "Share of your week underwater, week by week.")
                        .font(Theme.sans(13)).foregroundStyle(Theme.mist)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if let last = points.last {
                    Text(PlannerView.percent(last.share)).font(Theme.serif(28))
                        .foregroundStyle(last.share < scanShare - 0.005 ? Theme.signalSoft : Theme.tide)
                }
            }
            if points.count >= 2 {
                Chart {
                    RuleMark(y: .value("Scan", scanShare * 100))
                        .foregroundStyle(Theme.faint)
                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    if let planShare {
                        RuleMark(y: .value("Plan", planShare * 100))
                            .foregroundStyle(Theme.signalSoft.opacity(0.7))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [6, 4]))
                    }
                    ForEach(points) { point in
                        LineMark(x: .value("Week", point.date), y: .value("Underwater", point.share * 100))
                            .foregroundStyle(Theme.tide)
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Week", point.date), y: .value("Underwater", point.share * 100))
                            .foregroundStyle(Theme.tide)
                            .symbolSize(28)
                    }
                }
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks(values: [0, 50, 100]) { value in
                        AxisGridLine().foregroundStyle(Theme.line)
                        AxisValueLabel { Text("\(value.as(Int.self) ?? 0)%").font(Theme.mono(9)).foregroundStyle(Theme.faint) }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .weekOfYear)) { _ in
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day()).font(Theme.mono(9)).foregroundStyle(Theme.faint)
                    }
                }
                .frame(height: 110)
                .accessibilityLabel("Share of your week underwater over the logged weeks.")
                HStack(spacing: 14) {
                    legendItem(Theme.tide, "logged")
                    legendItem(Theme.faint, "scan")
                    if planShare != nil { legendItem(Theme.signalSoft, "plan") }
                }
                .font(Theme.mono(10.5))
            }
            Button(logged ? "Update this week" : "Log this week") { showCheckIn = true }
                .buttonStyle(GhostButtonStyle())
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Theme.trench))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.line, lineWidth: 1))
    }

    private func planCard(profile: WorkProfile, tide: TideConfig) -> some View {
        let now = TideModel.horizonMonths(profile.tasks, scenario: tide.trend, tide: tide)
        let planned: Double? = store.plan.flatMap { hours in
            TideModel.horizonMonths(profile.withHours(hours).tasks, scenario: tide.trend, tide: tide)
        }
        return Button { showPlanner = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "arrow.up.right").font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Theme.signalSoft)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.signal.opacity(0.12)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(planned == nil ? "Plan your climb" : "Your plan")
                        .font(Theme.sans(16, weight: .semibold)).foregroundStyle(Theme.bone)
                    Text(planned == nil
                         ? "Move hours to higher ground and see your horizon change."
                         : "Horizon \(PlannerView.horizon(now)) now, \(PlannerView.horizon(planned)) on your plan.")
                        .font(Theme.sans(13)).foregroundStyle(Theme.mist)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                if !pro.isPro {
                    Text("PRO").font(Theme.mono(10, weight: .medium)).foregroundStyle(Theme.abyss)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Theme.signalSoft))
                }
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.faint)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.trench))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func legend(tasks: [WorkTask], tide: TideConfig) -> some View {
        var under = 0.0, shore = 0.0, high = 0.0
        for task in tasks {
            switch TideModel.status(of: task, in: tasks, tide: tide) {
            case .underwater: under += task.hoursPerWeek
            case .shoreline: shore += task.hoursPerWeek
            case .highGround, .summit: high += task.hoursPerWeek
            }
        }
        return HStack(spacing: 16) {
            legendItem(Theme.tide, "\(Format.hours(under)) under")
            legendItem(Theme.shore, "\(Format.hours(shore)) shore")
            legendItem(Theme.signal, "\(Format.hours(high)) high")
            Spacer(minLength: 0)
        }
        .font(Theme.mono(11))
        .accessibilityElement(children: .combine)
    }

    private func legendItem(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).foregroundStyle(Theme.mist)
        }
    }
}

/// One logged week on the progress chart.
struct WeekPoint: Identifiable {
    let date: Date
    let share: Double
    var id: Date { date }
}

struct TaskRow: View {
    let task: WorkTask
    let status: TaskStatus
    let tide: TideConfig
    let onTap: () -> Void

    private var statusLine: String {
        let start = Self.measuredDate(tide)
        let months = TideModel.monthsUntilFlood(elevation: task.elevation, scenario: tide.trend, tide: tide)
        let when = TideModel.monthLabel(months, from: start)
        switch status {
        case .underwater: return "Underwater · since \(when)"
        case .shoreline: return "Shoreline · floods ~\(when)"
        case .highGround: return "High ground · dry until ~\(when)"
        case .summit: return "Summit · dry until ~\(when)"
        }
    }

    var body: some View {
        let color = Theme.color(for: status)
        Button(action: onTap) {
            HStack(spacing: 12) {
                Circle()
                    .strokeBorder(color, lineWidth: 1.5)
                    .background(Circle().fill(status == .underwater ? Color.clear : color))
                    .frame(width: 10, height: 10)
                VStack(alignment: .leading, spacing: 3) {
                    Text(task.name).font(Theme.sans(15, weight: .medium)).foregroundStyle(Theme.bone)
                    Text(statusLine).font(Theme.mono(10.5)).foregroundStyle(Theme.muted)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 5) {
                    Text(Format.hours(task.hoursPerWeek)).font(Theme.mono(12)).foregroundStyle(Theme.bone.opacity(0.85))
                    Capsule().fill(Theme.line).frame(width: 54, height: 3)
                        .overlay(alignment: .leading) {
                            Capsule().fill(color).frame(width: 54 * task.elevation / 100, height: 3)
                        }
                }
                Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens why this task stands where it does and what would keep it dry")
    }

    static func measuredDate(_ tide: TideConfig) -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: tide.measuredAt) ?? .now
    }
}
