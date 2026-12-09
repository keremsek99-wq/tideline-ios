import SwiftUI

/// Every job is an island: browse O*NET occupations and see their typical week against the tide.
struct AtlasScreen: View {
    /// Picking mode (onboarding): called after the user makes a job's typical week their island.
    var onPicked: (() -> Void)? = nil

    @EnvironmentObject private var store: ProfileStore
    @State private var query = ""
    @State private var nearby: [Backend.Occupation] = []
    @State private var showDuel = false
    @State private var duelMode: DuelView.Mode = .daily
    @State private var results: [Backend.Occupation] = []
    @State private var searching = false
    @State private var searchError: String?
    @State private var jobs: [Backend.AtlasJob] = []

    static let popular: [Backend.Occupation] = [
        .init(socCode: "15-1252.00", title: "Software Developers"),
        .init(socCode: "29-1141.00", title: "Registered Nurses"),
        .init(socCode: "13-2011.00", title: "Accountants and Auditors"),
        .init(socCode: "11-2021.00", title: "Marketing Managers"),
        .init(socCode: "23-1011.00", title: "Lawyers"),
        .init(socCode: "27-1024.00", title: "Graphic Designers"),
        .init(socCode: "43-4051.00", title: "Customer Service Representatives"),
        .init(socCode: "25-2031.00", title: "Secondary School Teachers"),
        .init(socCode: "13-2051.00", title: "Financial and Investment Analysts"),
        .init(socCode: "15-2051.00", title: "Data Scientists"),
        .init(socCode: "47-2111.00", title: "Electricians"),
        .init(socCode: "29-1215.00", title: "Family Medicine Physicians"),
        .init(socCode: "11-1021.00", title: "General and Operations Managers"),
        .init(socCode: "27-3043.00", title: "Writers and Authors"),
        .init(socCode: "41-2031.00", title: "Retail Salespersons"),
        .init(socCode: "11-1011.00", title: "Chief Executives"),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Kicker(onPicked == nil ? "Atlas · 923 occupations" : "Start from a typical week")
                        Text(onPicked == nil ? "Every job is an island" : "Find your job")
                            .font(Theme.serif(32)).foregroundStyle(Theme.bone)
                            .accessibilityAddTraits(.isHeader)
                        Text(onPicked == nil
                             ? "The typical week of any job, measured against the same tide as yours."
                             : "Pick the closest match. Its typical week becomes your island; you can scan your own week later.")
                            .font(Theme.sans(14)).foregroundStyle(Theme.mist)
                    }
                    .padding(.horizontal, 24)

                    searchField
                        .padding(.horizontal, 24)

                    let trimmed = query.trimmingCharacters(in: .whitespaces)
                    if trimmed.count >= 2 {
                        section("Closest matches", results)
                        if let searchError {
                            Text(searchError).font(Theme.sans(14)).foregroundStyle(Theme.shore).padding(.horizontal, 24)
                        }
                    } else {
                        if onPicked == nil && jobs.count >= 4 {
                            duelCard.padding(.horizontal, 24)
                        }
                        if !nearby.isEmpty {
                            section("Your job and its neighbours", nearby)
                        }
                        if jobs.count >= 6 {
                            section("Highest ground", Self.highest(jobs).map(\.occupation))
                            section("Most underwater", Self.lowest(jobs).map(\.occupation))
                        }
                        section("Popular", Self.popular)
                        if !jobs.isEmpty {
                            Text("\(jobs.count) jobs charted so far. Every job someone opens joins the rankings.")
                                .font(Theme.mono(10.5)).foregroundStyle(Theme.faint)
                                .padding(.horizontal, 24)
                        }
                    }
                }
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .abyssBackground()
            .navigationDestination(for: Backend.Occupation.self) { occupation in
                AtlasDetailView(occupation: occupation, onPicked: onPicked)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .task(id: query) { await search() }
        .task { await loadRankings() }
        .fullScreenCover(isPresented: $showDuel) { DuelView(mode: duelMode).environmentObject(store) }
        .task(id: store.profile?.role) { await loadNearby() }
    }

    private func section(_ title: String, _ occupations: [Backend.Occupation]) -> some View {
        let byCode = Dictionary(jobs.map { ($0.socCode, $0) }, uniquingKeysWith: { first, _ in first })
        return VStack(alignment: .leading, spacing: 2) {
            Kicker(title)
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            ForEach(occupations) { occupation in
                NavigationLink(value: occupation) {
                    OccupationRow(title: occupation.title, code: occupation.socCode, job: byCode[occupation.socCode])
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
    }

    /// Your job's typical week, then the jobs next door in the same SOC group: where you could move.
    private func loadNearby() async {
        guard onPicked == nil, let profile = store.profile else {
            nearby = []
            return
        }
        var anchor: Backend.Occupation?
        if let soc = profile.socCode, !soc.isEmpty {
            anchor = Self.popular.first { $0.socCode == soc }
        }
        if anchor == nil {
            let role = profile.role.trimmingCharacters(in: .whitespaces)
            if role.count >= 2, let found = try? await Backend.shared.searchOccupations(role) {
                anchor = profile.socCode.flatMap { soc in found.first { $0.socCode == soc } } ?? found.first
            }
        }
        guard let anchor else { return }
        let group = (try? await Backend.shared.neighbours(of: anchor.socCode)) ?? []
        nearby = [anchor] + Self.closest(to: anchor.socCode, in: group).prefix(5)
    }

    /// Same broad group first (11-202x), then the rest of the minor group, own code excluded.
    static func closest(to soc: String, in group: [Backend.Occupation]) -> [Backend.Occupation] {
        func shared(_ code: String) -> Int { zip(code, soc).prefix { $0 == $1 }.count }
        return group.filter { $0.socCode != soc }
            .sorted { (shared($0.socCode), $1.socCode) > (shared($1.socCode), $0.socCode) }
    }

    private func loadRankings() async {
        if let loaded = try? await Backend.shared.atlasRankings() {
            jobs = loaded
        }
    }

    /// Jobs that stay dry longest on the Trend (no horizon = more than half the week never floods in range).
    static func highest(_ jobs: [Backend.AtlasJob]) -> [Backend.AtlasJob] {
        Array(jobs.sorted { ($0.horizonMonths ?? 999, -$0.underwaterShare) > ($1.horizonMonths ?? 999, -$1.underwaterShare) }.prefix(5))
    }

    static func lowest(_ jobs: [Backend.AtlasJob]) -> [Backend.AtlasJob] {
        Array(jobs.sorted { ($0.underwaterShare, -($0.horizonMonths ?? 999)) > ($1.underwaterShare, -($1.horizonMonths ?? 999)) }.prefix(5))
    }

    private var duelCard: some View {
        let day = Duel.dayNumber()
        let record = DailyDuelRecord()
        let today = record.results(day: day)
        let done = today.count >= Duel.dailyRounds
        let run = record.run(today: day)
        return Button {
            duelMode = done ? .endless : .daily
            showDuel = true
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "rectangle.on.rectangle.angled")
                    .font(.system(size: 18, weight: .medium)).foregroundStyle(Theme.tide)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.tide.opacity(0.12)))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tide duel #\(day)").font(Theme.sans(16, weight: .semibold)).foregroundStyle(Theme.bone)
                    Text(done ? "Done today: \(today.filter { $0 }.count)/\(Duel.dailyRounds). Tap for endless rounds."
                              : "Two tasks, one tide. Which stays dry longer? Five rounds, same for everyone.")
                        .font(Theme.sans(13)).foregroundStyle(Theme.mist)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Text(run > 0 ? "\(run) day\(run == 1 ? "" : "s")" : "Play")
                    .font(Theme.mono(12, weight: .medium)).foregroundStyle(Theme.tide)
            }
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 16).fill(Theme.trench))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.line, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("duel")
    }

    private var searchField: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.faint)
            TextField("", text: $query, prompt: Text("Search a job title").foregroundColor(Theme.faint))
                .font(Theme.sans(16)).foregroundStyle(Theme.bone)
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if searching {
                ProgressView().tint(Theme.tide)
            } else if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.faint) }
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.trench))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line, lineWidth: 1))
    }

    private func search() async {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2 else {
            results = []
            searchError = nil
            return
        }
        try? await Task.sleep(nanoseconds: 300_000_000)
        guard !Task.isCancelled else { return }
        searching = true
        defer { searching = false }
        do {
            let found = try await Backend.shared.searchOccupations(trimmed)
            guard !Task.isCancelled else { return }
            results = found
            searchError = found.isEmpty ? "No job titles match that yet." : nil
        } catch {
            guard !Task.isCancelled else { return }
            searchError = "Search didn't go through. Check your connection."
        }
    }
}

struct OccupationRow: View {
    let title: String
    let code: String
    var job: Backend.AtlasJob? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "mountain.2").font(.system(size: 14)).foregroundStyle(Theme.tide)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Theme.tide.opacity(0.1)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.sans(15, weight: .medium)).foregroundStyle(Theme.bone)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                Text("O*NET \(code)").font(Theme.mono(10.5)).foregroundStyle(Theme.faint)
            }
            Spacer(minLength: 4)
            if let job {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(PlannerView.percent(job.underwaterShare))
                        .font(Theme.mono(13, weight: .medium))
                        .foregroundStyle(job.underwaterShare > 0.5 ? Theme.tide : Theme.signalSoft)
                    Text("under").font(Theme.mono(9.5)).foregroundStyle(Theme.faint)
                }
                .accessibilityElement(children: .combine)
            }
            Image(systemName: "chevron.right").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.faint)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
    }
}

/// One occupation's island, its numbers, its tasks and (Pro) how it compares with yours.
struct AtlasDetailView: View {
    let occupation: Backend.Occupation
    var onPicked: (() -> Void)? = nil

    @EnvironmentObject private var store: ProfileStore
    @EnvironmentObject private var pro: ProEntitlement
    @Environment(\.dismiss) private var dismiss

    @State private var tasks: [WorkTask] = []
    @State private var island: IslandModel?
    @State private var failure: String?
    @State private var detail: WorkTask?
    @State private var showPaywall = false
    @State private var shareImage: Image?
    @State private var confirmReplace = false

    var body: some View {
        let tide = store.tide
        let water = TideModel.waterLevel(tide)

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.left").font(.system(size: 15, weight: .semibold)).frame(width: 40, height: 40)
                    }
                    .foregroundStyle(Theme.bone)
                    .accessibilityLabel("Back")
                    Spacer()
                    if let shareImage {
                        ShareLink(item: shareImage, preview: SharePreview(occupation.title, image: shareImage)) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 16, weight: .semibold))
                                .frame(width: 44, height: 44)
                                .overlay(Circle().strokeBorder(Theme.line, lineWidth: 1))
                        }
                        .foregroundStyle(Theme.bone)
                        .accessibilityLabel("Share this island")
                    }
                }
                .padding(.horizontal, 12)

                VStack(alignment: .leading, spacing: 2) {
                    Kicker("O*NET \(occupation.socCode)")
                    Text(occupation.title).font(Theme.serif(32)).foregroundStyle(Theme.bone)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                .padding(.horizontal, 24)

                if let island {
                    TerrainView(island: island, level: water) { id in
                        detail = tasks.first { $0.id == id }
                    }
                        .accessibilityLabel("\(occupation.title) as an island with the water at \(Int(water)) of 100.")
                    stats(tide: tide)
                        .padding(.horizontal, 24)
                    if onPicked != nil {
                        Button("Start from this week") { useAsMine() }
                            .buttonStyle(PrimaryButtonStyle())
                            .padding(.horizontal, 24)
                            .accessibilityIdentifier("use-week")
                    } else {
                        compareCard(tide: tide)
                            .padding(.horizontal, 24)
                    }
                    VStack(spacing: 2) {
                        Kicker("A typical week")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.bottom, 6)
                        let sorted = tasks.sorted { $0.elevation < $1.elevation }
                        ForEach(sorted) { task in
                            TaskRow(task: task, status: TideModel.status(of: task, in: tasks, tide: tide), tide: tide) {
                                detail = task
                            }
                        }
                    }
                    .padding(.horizontal, 12)
                    if onPicked == nil {
                        Button(store.profile == nil ? "Start from this week" : "Make this my island") {
                            if store.profile != nil { confirmReplace = true } else { useAsMine() }
                        }
                        .buttonStyle(GhostButtonStyle())
                        .padding(.horizontal, 24)
                    }
                    Text("Built from O*NET task statements for this occupation and scored on the same scales as your scan. A typical week, not anyone's in particular.")
                        .font(Theme.mono(10.5)).foregroundStyle(Theme.faint)
                        .padding(.horizontal, 24)
                } else if let failure {
                    VStack(spacing: 12) {
                        Text(failure).font(Theme.sans(15)).foregroundStyle(Theme.mist).multilineTextAlignment(.center)
                        Button("Try again") { Task { await load() } }.buttonStyle(GhostButtonStyle())
                    }
                    .padding(24)
                } else {
                    VStack(spacing: 10) {
                        TerrainView(island: store.sampleIsland, level: 0, loop: true, showLabels: false)
                            .opacity(0.5)
                        Text("Charting the island…").font(Theme.mono(12)).foregroundStyle(Theme.muted)
                        Text("The first visit to a job builds its week from O*NET. It takes a few seconds.")
                            .font(Theme.sans(13)).foregroundStyle(Theme.faint).multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                }
            }
            .padding(.top, 4)
            .padding(.bottom, 24)
        }
        .abyssBackground()
        .toolbar(.hidden, for: .navigationBar)
        .task { if island == nil { await load() } }
        .sheet(item: $detail) { task in
            TaskDetailSheet(task: task, tasks: tasks)
        }
        .sheet(isPresented: $showPaywall) { PaywallView() }
        .confirmationDialog("Replace your island with a typical week for \(occupation.title)?",
                            isPresented: $confirmReplace, titleVisibility: .visible) {
            Button("Replace my island", role: .destructive) { useAsMine() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your current tasks, plan and logged weeks are cleared. You can rescan your own week any time.")
        }
    }

    private func useAsMine() {
        store.set(WorkProfile(role: occupation.title, socCode: occupation.socCode, tasks: tasks, scannedAt: .now))
        if let onPicked { onPicked() } else { dismiss() }
    }

    private func load() async {
        failure = nil
        do {
            let response = try await Backend.shared.atlas(soc: occupation.socCode)
            tasks = response.tasks
            let built = IslandModel(tasks: response.tasks)
            island = built
            shareImage = AtlasShareCard.render(title: occupation.title, island: built, tasks: response.tasks,
                                               tide: store.tide, mine: store.profile)
            Logbook().visit(soc: occupation.socCode, title: occupation.title,
                            underwater: TideModel.underwaterShare(response.tasks, level: TideModel.waterLevel(store.tide)))
        } catch let error as Backend.BackendError {
            switch error {
            case .rateLimited: failure = "You've opened a lot of new jobs today. Try this one tomorrow."
            default: failure = "This island didn't load. Check your connection and try again."
            }
        } catch {
            failure = "This island didn't load. Check your connection and try again."
        }
    }

    private func stats(tide: TideConfig) -> some View {
        let water = TideModel.waterLevel(tide)
        let share = TideModel.underwaterShare(tasks, level: water)
        let horizon = TideModel.horizonMonths(tasks, scenario: tide.trend, tide: tide)
        let high = tasks.filter {
            let s = TideModel.status(of: $0, in: tasks, tide: tide)
            return s == .highGround || s == .summit
        }.reduce(0) { $0 + $1.hoursPerWeek }
        return HStack(spacing: 10) {
            StatTile(title: "Underwater", value: PlannerView.percent(share), color: share > 0.5 ? Theme.signalSoft : Theme.tide)
            StatTile(title: "Horizon", value: PlannerView.horizon(horizon))
            StatTile(title: "High ground", value: Format.hours(high))
        }
    }

    @ViewBuilder
    private func compareCard(tide: TideConfig) -> some View {
        if let mine = store.profile {
            let water = TideModel.waterLevel(tide)
            let myShare = TideModel.underwaterShare(mine.tasks, level: water)
            let theirShare = TideModel.underwaterShare(tasks, level: water)
            let myHorizon = TideModel.horizonMonths(mine.tasks, scenario: tide.trend, tide: tide)
            let theirHorizon = TideModel.horizonMonths(tasks, scenario: tide.trend, tide: tide)
            VStack(alignment: .leading, spacing: 10) {
                Kicker("You vs \(occupation.title)")
                HStack(spacing: 0) {
                    compareColumn("You", share: myShare, horizon: myHorizon, color: Theme.bone)
                    Rectangle().fill(Theme.line).frame(width: 1, height: 44)
                    compareColumn("This job", share: theirShare, horizon: theirHorizon, color: Theme.tide)
                        .padding(.leading, 14)
                }
                Text(Self.verdict(myHorizon: myHorizon, theirHorizon: theirHorizon))
                    .font(Theme.sans(13)).foregroundStyle(Theme.mist)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .card()
            .blur(radius: pro.isPro ? 0 : 6)
            .overlay {
                if !pro.isPro {
                    Button { showPaywall = true } label: {
                        Label("Compare with your island · Pro", systemImage: "lock")
                            .font(Theme.sans(14, weight: .semibold))
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .background(Capsule().fill(Theme.trench))
                            .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
                    }
                    .foregroundStyle(Theme.bone)
                }
            }
        }
    }

    private func compareColumn(_ title: String, share: Double, horizon: Double?, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(Theme.mono(10.5)).foregroundStyle(Theme.muted)
            Text(PlannerView.percent(share)).font(Theme.serif(26)).foregroundStyle(color)
            Text("horizon \(PlannerView.horizon(horizon))").font(Theme.mono(10.5)).foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func verdict(myHorizon: Double?, theirHorizon: Double?) -> String {
        let mine = myHorizon ?? 48, theirs = theirHorizon ?? 48
        let diff = theirs - mine
        if abs(diff) < 2 { return "About the same height as your week. Moving here wouldn't buy you much time." }
        if diff > 0 { return "This job stays dry about \(Int(diff.rounded())) months longer than yours on the Trend." }
        return "This job floods about \(Int((-diff).rounded())) months sooner than yours on the Trend."
    }
}
