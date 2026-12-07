import SwiftUI

/// Tide duel: two tasks from different weeks, pick the one that stays dry longer, see why. Streak-based.
struct DuelView: View {
    @EnvironmentObject private var store: ProfileStore
    @Environment(\.dismiss) private var dismiss

    @State private var pool: [DuelCard] = []
    @State private var round: DuelRound?
    @State private var picked: DuelCard?
    @State private var recent: [String] = []
    @State private var streak = 0
    @State private var best = UserDefaults.standard.integer(forKey: "duelBest")
    @State private var played = 0
    @State private var loading = true
    @State private var failed = false
    @State private var endedAt = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if loading {
                Spacer()
                HStack { Spacer(); ProgressView().tint(Theme.tide); Spacer() }
                Text("Gathering islands…").font(Theme.mono(11)).foregroundStyle(Theme.faint)
                    .frame(maxWidth: .infinity).padding(.top, 10)
                Spacer()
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
                    Button(picked?.id == round.drier.id ? "Next" : "Play again") { next() }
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
        .task { await load() }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Kicker("Tide duel")
                Text("Which stays dry longer?").font(Theme.serif(30)).foregroundStyle(Theme.bone)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 14) {
                    Text("Streak \(streak)").foregroundStyle(streak > 0 ? Theme.tide : Theme.mist)
                    Text("Best \(best)").foregroundStyle(Theme.mist)
                }
                .font(Theme.mono(12, weight: .medium))
                .padding(.top, 4)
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
        return VStack(alignment: .leading, spacing: 8) {
            Text(right ? "Right." : (endedAt > 0 ? "Streak over at \(endedAt)." : "Not this time."))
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

    private func when(_ task: WorkTask) -> String {
        let tide = store.tide
        if task.elevation < TideModel.waterLevel(tide) { return "Underwater now" }
        let months = TideModel.monthsUntilFlood(elevation: task.elevation, scenario: tide.trend, tide: tide)
        if months >= 48 { return "Dry past \(TideModel.monthLabel(48))" }
        return "Floods around \(TideModel.monthLabel(months))"
    }

    private func choose(_ c: DuelCard, round: DuelRound) {
        withAnimation(.easeOut(duration: 0.25)) { picked = c }
        played += 1
        if c.id == round.drier.id {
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

    private func next() {
        guard let current = round else { return }
        recent = Array((recent + [current.left.id, current.right.id]).suffix(12))
        var rng = SystemRandomNumberGenerator()
        let upcoming = Duel.round(from: pool, avoiding: Set(recent), using: &rng)
        withAnimation(.easeInOut(duration: 0.2)) {
            picked = nil
            round = upcoming
        }
    }

    private func load() async {
        loading = true
        failed = false
        defer { loading = false }
        guard let jobs = try? await Backend.shared.atlasRankings(), jobs.count >= 2 else {
            failed = true
            return
        }
        let picks = Array(jobs.shuffled().prefix(10))
        let weeks = await withTaskGroup(of: (String, [WorkTask])?.self) { group in
            for job in picks {
                group.addTask {
                    guard let response = try? await Backend.shared.atlas(soc: job.socCode) else { return nil }
                    return (job.title, response.tasks)
                }
            }
            var out: [(title: String, tasks: [WorkTask])] = []
            for await week in group { if let week { out.append((title: week.0, tasks: week.1)) } }
            return out
        }
        pool = Duel.pool(jobs: weeks, mine: store.profile)
        var rng = SystemRandomNumberGenerator()
        round = Duel.round(from: pool, using: &rng)
        failed = round == nil
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "duelReveal"), let round { choose(round.left, round: round) }
        #endif
    }
}
