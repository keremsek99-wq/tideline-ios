import SwiftUI

/// Tide duel: two tasks from different weeks, pick the one that stays dry longer, see why.
/// Daily: five rounds from the popular Atlas jobs, the same for everyone, played once a day and shareable.
/// Endless: random rounds, your own tasks included, streak-based.
struct DuelView: View {
    enum Mode { case daily, endless }

    @EnvironmentObject private var store: ProfileStore
    @Environment(\.dismiss) private var dismiss

    @State var mode: Mode
    @State private var pool: [DuelCard] = []
    @State private var round: DuelRound?
    @State private var picked: DuelCard?
    @State private var recent: [String] = []
    @State private var streak = 0
    @State private var endedAt = 0
    @State private var best = UserDefaults.standard.integer(forKey: "duelBest")
    @State private var loading = true
    @State private var failed = false
    // Daily
    @State private var dailyRounds: [DuelRound] = []
    @State private var dailyResults: [Bool] = []
    @State private var remind = DuelReminder.isOn
    @State private var reminderNote: String?
    private let day = Duel.dayNumber()
    private let record = DailyDuelRecord()

    init(mode: Mode = .endless) {
        _mode = State(initialValue: mode)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if loading {
                Spacer()
                HStack { Spacer(); ProgressView().tint(Theme.tide); Spacer() }
                Text("Gathering islands…").font(Theme.mono(11)).foregroundStyle(Theme.faint)
                    .frame(maxWidth: .infinity).padding(.top, 10)
                Spacer()
            } else if mode == .daily && dailyResults.count >= Duel.dailyRounds && picked == nil {
                dailySummary
            } else if failed || round == nil {
                Spacer()
                VStack(spacing: 14) {
                    Text("Couldn't load enough islands to play.").font(Theme.sans(15)).foregroundStyle(Theme.mist)
                    Button("Try again") { Task { await load() } }.buttonStyle(GhostButtonStyle()).frame(width: 180)
                }
                .frame(maxWidth: .infinity)
                Spacer()
            } else if let round {
                ScrollView {
                    VStack(spacing: 12) {
                        card(round.left, round: round)
                        Text("or").font(Theme.serif(20, italic: true)).foregroundStyle(Theme.faint)
                        card(round.right, round: round)
                        if picked != nil { verdict(round) }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                }
                .scrollBounceBehavior(.basedOnSize)
                if picked != nil {
                    Button(nextLabel(round)) { next() }
                        .buttonStyle(PrimaryButtonStyle())
                        .padding(.horizontal, 20)
                        .padding(.bottom, 12)
                        .accessibilityIdentifier("duel-next")
                } else {
                    Text("Tap the task you think the tide reaches later.")
                        .font(Theme.mono(11)).foregroundStyle(Theme.faint)
                        .frame(maxWidth: .infinity).padding(.bottom, 16)
                }
            }
        }
        .abyssBackground()
        .sensoryFeedback(trigger: picked) { _, new in
            guard let new, let round else { return nil }
            return new.id == round.drier.id ? .success : .error
        }
        .task(id: mode) { await load() }
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Kicker(mode == .daily ? "Tide duel #\(day)" : "Tide duel · endless")
                Text("Which stays dry longer?").font(Theme.serif(30)).foregroundStyle(Theme.bone)
                    .accessibilityAddTraits(.isHeader)
                if mode == .daily {
                    HStack(spacing: 6) {
                        ForEach(0..<Duel.dailyRounds, id: \.self) { i in
                            Capsule()
                                .fill(i < dailyResults.count ? (dailyResults[i] ? Theme.tide : Theme.signalSoft) : Theme.line)
                                .frame(width: 22, height: 6)
                        }
                    }
                    .padding(.top, 8)
                    .accessibilityElement()
                    .accessibilityLabel("\(dailyResults.filter { $0 }.count) right of \(dailyResults.count)")
                } else {
                    HStack(spacing: 14) {
                        Text("Streak \(streak)").foregroundStyle(streak > 0 ? Theme.tide : Theme.mist)
                        Text("Best \(best)").foregroundStyle(Theme.mist)
                    }
                    .font(Theme.mono(12, weight: .medium))
                    .padding(.top, 4)
                }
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
        .padding(.bottom, 8)
    }

    // MARK: Round

    private func card(_ c: DuelCard, round: DuelRound) -> some View {
        let revealed = picked != nil
        let isDrier = c.id == round.drier.id
        let isPicked = picked?.id == c.id
        let border: Color = !revealed ? Theme.line : (isDrier ? Theme.tide : (isPicked ? Theme.signalSoft : Theme.line))
        return Button {
            guard picked == nil else { return }
            choose(c, round: round)
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Kicker(c.mine ? "Your week" : c.source, color: c.mine ? Theme.tide : Theme.faint)
                        .lineLimit(1)
                    Spacer()
                    if revealed && isDrier {
                        Label("Drier", systemImage: "mountain.2.fill").font(Theme.mono(11, weight: .medium))
                            .foregroundStyle(Theme.tide)
                    }
                }
                Text(c.task.name).font(Theme.serif(26)).foregroundStyle(Theme.bone)
                    .multilineTextAlignment(.leading)
                Text("\(Format.hours(c.task.hoursPerWeek)) a week").font(Theme.mono(11)).foregroundStyle(Theme.faint)
                if revealed {
                    Text(when(c.task))
                        .font(Theme.sans(15, weight: .semibold))
                        .foregroundStyle(c.task.elevation < TideModel.waterLevel(store.tide) ? Theme.signalSoft : Theme.bone)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 18).fill(Theme.trench))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(border, lineWidth: revealed && (isDrier || isPicked) ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(c.task.name), \(c.mine ? "your week" : c.source)")
        .accessibilityHint(revealed ? when(c.task) : "Choose this task")
    }

    private func verdict(_ round: DuelRound) -> some View {
        let right = picked?.id == round.drier.id
        let wrongLine = mode == .endless && endedAt > 0 ? "Streak over at \(endedAt)." : "Not this time."
        return VStack(alignment: .leading, spacing: 8) {
            Text(right ? "Right." : wrongLine)
                .font(Theme.serif(24)).foregroundStyle(right ? Theme.tide : Theme.signalSoft)
            Text(Duel.reason(drier: round.drier.task, wetter: round.wetter.task))
                .font(Theme.sans(14)).foregroundStyle(Theme.mist)
                .fixedSize(horizontal: false, vertical: true)
            Text("Trend scenario. Scores use the same scales as your scan.")
                .font(Theme.mono(10.5)).foregroundStyle(Theme.faint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
    }

    private func nextLabel(_ round: DuelRound) -> String {
        if mode == .daily { return dailyResults.count >= Duel.dailyRounds ? "See today's result" : "Next" }
        return picked?.id == round.drier.id ? "Next" : "Play again"
    }

    private func when(_ task: WorkTask) -> String {
        let tide = store.tide
        if task.elevation < TideModel.waterLevel(tide) { return "Underwater now" }
        let months = TideModel.monthsUntilFlood(elevation: task.elevation, scenario: tide.trend, tide: tide)
        if months >= 48 { return "Dry past \(TideModel.monthLabel(48))" }
        return "Floods around \(TideModel.monthLabel(months))"
    }

    // MARK: Daily summary

    private var dailySummary: some View {
        let score = dailyResults.filter { $0 }.count
        let text = Duel.shareText(day: day, results: dailyResults)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(score)").font(Theme.serif(96)).foregroundStyle(Theme.bone)
                    Text("/ \(Duel.dailyRounds)").font(Theme.serif(40)).foregroundStyle(Theme.tide)
                }
                Text(score == Duel.dailyRounds ? "A clean read of the tide." :
                        score >= 3 ? "Most of the water read right." : "The tide fooled you today.")
                    .font(Theme.sans(16, weight: .medium)).foregroundStyle(Theme.mist)
                HStack(spacing: 10) {
                    StatTile(title: "Day run", value: "\(record.run(today: day))")
                    StatTile(title: "Next duel", value: nextDuelIn())
                }
                ShareLink(item: text) {
                    Label("Share result", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryButtonStyle())
                .accessibilityIdentifier("duel-share")
                Button("Keep playing: endless duel") { mode = .endless }
                    .buttonStyle(GhostButtonStyle())
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(isOn: $remind) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Remind me each morning").font(Theme.sans(15, weight: .medium)).foregroundStyle(Theme.bone)
                            Text("A local reminder at 9:00 when the new duel is up.")
                                .font(Theme.sans(12)).foregroundStyle(Theme.muted)
                        }
                    }
                    .tint(Theme.tide)
                    if let reminderNote {
                        Text(reminderNote).font(Theme.sans(12)).foregroundStyle(Theme.shore)
                    }
                }
                .card()
                .onChange(of: remind) { _, on in
                    Task {
                        if on {
                            if !(await DuelReminder.enable()) {
                                remind = false
                                reminderNote = "Notifications are off for Above Water. Turn them on in Settings."
                            }
                        } else {
                            DuelReminder.disable()
                        }
                    }
                }
                Text("Today's five rounds are the same for everyone. A new set comes at midnight.")
                    .font(Theme.mono(10.5)).foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
        }
    }

    private func nextDuelIn() -> String {
        let calendar = Calendar.current
        let midnight = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 1, to: .now)!)
        let minutes = max(0, Int(midnight.timeIntervalSinceNow / 60))
        return minutes >= 60 ? "\(minutes / 60) h \(minutes % 60) min" : "\(minutes) min"
    }

    // MARK: Play

    private func choose(_ c: DuelCard, round: DuelRound) {
        withAnimation(.easeOut(duration: 0.25)) { picked = c }
        let right = c.id == round.drier.id
        Logbook().duel(right: right)
        switch mode {
        case .daily:
            record.record(right, day: day)
            dailyResults = record.results(day: day)
        case .endless:
            if right {
                streak += 1
                if streak > best {
                    best = streak
                    UserDefaults.standard.set(best, forKey: "duelBest")
                }
            } else {
                endedAt = streak
                streak = 0
            }
        }
    }

    private func next() {
        guard let current = round else { return }
        switch mode {
        case .daily:
            let upcoming = dailyResults.count < dailyRounds.count ? dailyRounds[dailyResults.count] : nil
            withAnimation(.easeInOut(duration: 0.2)) {
                picked = nil
                round = upcoming
            }
        case .endless:
            recent = Array((recent + [current.left.id, current.right.id]).suffix(12))
            var rng = SystemRandomNumberGenerator()
            let upcoming = Duel.round(from: pool, avoiding: Set(recent), using: &rng)
            withAnimation(.easeInOut(duration: 0.2)) {
                picked = nil
                round = upcoming
            }
        }
    }

    private func load() async {
        loading = true
        failed = false
        picked = nil
        defer { loading = false }
        let jobs: [Backend.Occupation]
        switch mode {
        case .daily:
            // The fixed popular list, so everyone gets the same pool.
            jobs = AtlasScreen.popular
        case .endless:
            guard let ranked = try? await Backend.shared.atlasRankings(), ranked.count >= 2 else {
                failed = true
                return
            }
            jobs = ranked.shuffled().prefix(10).map { Backend.Occupation(socCode: $0.socCode, title: $0.title) }
        }
        let weeks = await withTaskGroup(of: (String, [WorkTask])?.self) { group in
            for job in jobs {
                group.addTask {
                    guard let response = try? await Backend.shared.atlas(soc: job.socCode) else { return nil }
                    return (job.title, response.tasks)
                }
            }
            var out: [(title: String, tasks: [WorkTask])] = []
            for await week in group { if let week { out.append((title: week.0, tasks: week.1)) } }
            return out
        }
        switch mode {
        case .daily:
            #if DEBUG
            if UserDefaults.standard.bool(forKey: "duelDone") {
                for i in 0..<Duel.dailyRounds { record.record(i != 2, day: day) }
            }
            #endif
            pool = Duel.pool(jobs: weeks, mine: nil)
            dailyRounds = Duel.daily(from: pool, day: day)
            dailyResults = record.results(day: day)
            round = dailyResults.count < dailyRounds.count ? dailyRounds[dailyResults.count] : nil
            failed = dailyRounds.count < Duel.dailyRounds
        case .endless:
            pool = Duel.pool(jobs: weeks, mine: store.profile)
            var rng = SystemRandomNumberGenerator()
            round = Duel.round(from: pool, using: &rng)
            failed = round == nil
        }
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "duelReveal"), let round { choose(round.drier, round: round) }
        #endif
    }
}
