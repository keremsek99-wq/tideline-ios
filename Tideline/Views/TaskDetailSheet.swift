import SwiftUI

/// One task up close: where it stands, why, when it floods and what would keep it dry.
struct TaskDetailSheet: View {
    let task: WorkTask
    /// The week the task belongs to (for summit / high-ground status).
    let tasks: [WorkTask]

    @EnvironmentObject private var store: ProfileStore
    @EnvironmentObject private var pro: ProEntitlement
    @Environment(\.dismiss) private var dismiss
    @State private var showPaywall = false

    var body: some View {
        let tide = store.tide
        let status = TideModel.status(of: task, in: tasks, tide: tide)
        let color = Theme.color(for: status)

        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header(status: status, color: color)
                gauge(tide: tide, color: color)
                if let f = task.factors {
                    breakdown(f)
                }
                floods(tide: tide)
                move(color: color)
                if let f = task.factors {
                    lifts(f, tide: tide)
                }
                if let statement = task.onetTask, !statement.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Kicker("Closest O*NET task")
                        Text(statement).font(Theme.sans(13)).foregroundStyle(Theme.mist)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .abyssBackground()
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $showPaywall) { PaywallView() }
    }

    // MARK: Sections

    private func header(status: TaskStatus, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Kicker(status.title, color: color)
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).frame(width: 40, height: 40)
                }
                .foregroundStyle(Theme.bone)
                .accessibilityLabel("Close")
            }
            Text(task.name).font(Theme.serif(36)).foregroundStyle(Theme.bone)
                .accessibilityAddTraits(.isHeader)
            Text("\(Format.hours(task.hoursPerWeek)) a week · elevation \(Int(task.elevation.rounded())) of 100")
                .font(Theme.mono(12)).foregroundStyle(Theme.muted)
        }
        .padding(.top, 12)
    }

    private func gauge(tide: TideConfig, color: Color) -> some View {
        let water = TideModel.waterLevel(tide)
        let gap = task.elevation - water
        let months = TideModel.monthsUntilFlood(elevation: task.elevation, scenario: tide.trend, tide: tide)
        let line: String
        if gap < 0 {
            line = "\(Int((-gap).rounded())) points under the water. On the Trend it went under around \(TideModel.monthLabel(months, from: TaskRow.measuredDate(tide)))."
        } else if months < 1 {
            line = "Right at the waterline. On the Trend it goes under within a month."
        } else {
            let m = Int(months.rounded())
            line = "\(Int(gap.rounded())) points above the water. On the Trend that's about \(m) \(m == 1 ? "month" : "months") of dry land."
        }
        return VStack(alignment: .leading, spacing: 10) {
            GeometryReader { geo in
                let w = geo.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.line).frame(height: 6)
                    Capsule().fill(Theme.tide.opacity(0.35)).frame(width: w * water / 100, height: 6)
                    Rectangle().fill(Theme.tide).frame(width: 2, height: 22).offset(x: w * water / 100 - 1)
                    Circle().fill(color).frame(width: 14, height: 14).offset(x: w * task.elevation / 100 - 7)
                }
                .frame(height: 22)
            }
            .frame(height: 22)
            HStack {
                Text("water \(Int(water.rounded()))").foregroundStyle(Theme.tide)
                Spacer()
                Text("this task \(Int(task.elevation.rounded()))").foregroundStyle(color)
            }
            .font(Theme.mono(11))
            Text(line).font(Theme.sans(14)).foregroundStyle(Theme.mist)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func breakdown(_ f: TaskFactors) -> some View {
        let parts = TaskInsights.breakdown(f)
        let maxPoints = max(1, parts.map { abs($0.points) }.max() ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            Kicker("Why it stands here")
            ForEach(parts) { part in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(part.label).font(Theme.sans(15, weight: .medium)).foregroundStyle(Theme.bone)
                        Spacer()
                        Text(Self.signed(part.points)).font(Theme.mono(13))
                            .foregroundStyle(part.points < 0 ? Theme.tide : Theme.bone)
                    }
                    Capsule().fill(part.points < 0 ? Theme.tide : Theme.signal.opacity(0.85))
                        .frame(width: max(4, 200 * abs(part.points) / maxPoints), height: 4)
                    Text(part.detail).font(Theme.sans(12)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            Text("Each doubling of the work a model must do on its own adds \(String(format: "%.1f", TideModel.pointsPerDoubling)) points.")
                .font(Theme.mono(10.5)).foregroundStyle(Theme.faint)
        }
        .card()
    }

    private func floods(tide: TideConfig) -> some View {
        let start = TaskRow.measuredDate(tide)
        return VStack(alignment: .leading, spacing: 10) {
            Kicker("When it floods")
            ForEach(tide.scenarios) { s in
                let months = TideModel.monthsUntilFlood(elevation: task.elevation, scenario: s, tide: tide)
                let locked = !pro.isPro && s.id != "trend"
                HStack {
                    Circle().fill(ForecastScreen.color(for: s.id)).frame(width: 8, height: 8)
                    Text(s.label).font(Theme.sans(15, weight: .medium)).foregroundStyle(Theme.bone)
                    Text("×2 every \(ForecastScreen.monthsText(s.doublingMonths)) mo").font(Theme.mono(10)).foregroundStyle(Theme.faint)
                    Spacer()
                    Text(months <= 0 ? "under since \(TideModel.monthLabel(months, from: start))" : "~\(TideModel.monthLabel(months, from: start))")
                        .font(Theme.mono(12)).foregroundStyle(Theme.shore)
                        .blur(radius: locked ? 5 : 0)
                        .accessibilityHidden(locked)
                }
                .frame(minHeight: 28)
            }
            if !pro.isPro {
                Button { showPaywall = true } label: {
                    Label("See every scenario with Pro", systemImage: "lock")
                        .font(Theme.sans(13, weight: .medium))
                }
                .foregroundStyle(Theme.signalSoft)
            }
        }
        .card()
    }

    private func move(color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Kicker("Your move · \(task.move.kind.label)", color: color)
            Text(task.move.text).font(Theme.sans(16)).foregroundStyle(Theme.bone)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card()
    }

    private func lifts(_ f: TaskFactors, tide: TideConfig) -> some View {
        let items = TaskInsights.lifts(for: f)
        let start = TaskRow.measuredDate(tide)
        return VStack(alignment: .leading, spacing: 12) {
            Kicker("What would keep it dry")
            if items.isEmpty {
                Text("This task already sits as high as this kind of work goes.")
                    .font(Theme.sans(14)).foregroundStyle(Theme.mist)
            }
            ForEach(items) { lift in
                let months = TideModel.monthsUntilFlood(elevation: lift.newElevation, scenario: tide.trend, tide: tide)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(lift.title).font(Theme.sans(15, weight: .semibold)).foregroundStyle(Theme.bone)
                        Spacer()
                        Text("+\(Int(lift.gain.rounded())) pts").font(Theme.mono(12)).foregroundStyle(Theme.signalSoft)
                    }
                    Text(lift.detail).font(Theme.sans(13)).foregroundStyle(Theme.mist)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(months <= 0 ? "Still under on the Trend" : "Dry until ~\(TideModel.monthLabel(months, from: start)) on the Trend")
                        .font(Theme.mono(10.5)).foregroundStyle(Theme.muted)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }

    static func signed(_ points: Double) -> String {
        let v = Int(points.rounded())
        return v >= 0 ? "+\(v)" : "\(v)"
    }
}

extension View {
    /// Rounded trench card used on detail screens.
    func card() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.trench))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.line, lineWidth: 1))
    }
}
