import SwiftUI

struct MainView: View {
    let onRescan: () -> Void

    enum Tab: String { case island, forecast, you }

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
    @State private var openTask: String?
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

                TerrainView(island: store.island ?? store.sampleIsland, level: level)
                    .accessibilityLabel("Your island with the water at \(Int(level)) of 100.")

                legend(tasks: tasks, tide: tide)
                    .padding(.horizontal, 24)

                VStack(spacing: 2) {
                    ForEach(tasks) { task in
                        TaskRow(task: task, status: TideModel.status(of: task, in: tasks, tide: tide), tide: tide,
                                isOpen: openTask == task.id) {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.9)) {
                                openTask = openTask == task.id ? nil : task.id
                            }
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.top, 14)

                Text("Water level from \(tide.source). Elevations are model estimates; see How we measure.")
                    .font(Theme.mono(10.5)).foregroundStyle(Theme.faint)
                    .padding(.horizontal, 24).padding(.vertical, 18)
            }
        }
        .abyssBackground()
        .task(id: profile) { shareImage = ShareCard.render(profile: profile, island: store.island ?? store.sampleIsland, tide: tide) }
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

struct TaskRow: View {
    let task: WorkTask
    let status: TaskStatus
    let tide: TideConfig
    let isOpen: Bool
    let toggle: () -> Void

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
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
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
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Hides the move for this task" : "Shows the move for this task")

            if isOpen {
                VStack(alignment: .leading, spacing: 6) {
                    Kicker("\(task.move.kind.label) · elevation \(Int(task.elevation.rounded()))", color: color)
                    Text(task.move.text).font(Theme.sans(14)).foregroundStyle(Theme.bone.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.trench))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line, lineWidth: 1))
                .padding(.leading, 34).padding(.trailing, 12).padding(.bottom, 8)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    static func measuredDate(_ tide: TideConfig) -> Date {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: tide.measuredAt) ?? .now
    }
}
