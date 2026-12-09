import SwiftUI

/// The user's expedition: milestones across the app, and every island they've opened in the Atlas.
struct LogbookView: View {
    @EnvironmentObject private var store: ProfileStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let log = Logbook()
        let milestones = Self.milestones(log: log, store: store)
        let done = milestones.filter(\.done).count
        let islands = log.islands

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Kicker("Logbook")
                            Text("Your expedition").font(Theme.serif(32)).foregroundStyle(Theme.bone)
                                .accessibilityAddTraits(.isHeader)
                            Text("\(done) of \(milestones.count) milestones")
                                .font(Theme.mono(12, weight: .medium)).foregroundStyle(Theme.tide)
                                .padding(.top, 2)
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

                    HStack(spacing: 10) {
                        StatTile(title: "Islands", value: "\(islands.count)")
                        StatTile(title: "Duel calls",
                                 value: log.duelPlayed == 0 ? "—" : PlannerView.percent(Double(log.duelRight) / Double(log.duelPlayed)))
                        StatTile(title: "Best run", value: "\(DailyDuelRecord().bestRun) d")
                    }
                    .padding(.horizontal, 24)

                    VStack(spacing: 2) {
                        ForEach(milestones.sorted { ($0.done ? 1 : 0, -$0.progress) < ($1.done ? 1 : 0, -$1.progress) }) { m in
                            MilestoneRow(milestone: m)
                        }
                    }
                    .padding(.horizontal, 12)

                    if !islands.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Kicker("Islands you've opened").padding(.horizontal, 24)
                            ForEach(islands) { island in
                                NavigationLink(value: Backend.Occupation(socCode: island.soc, title: island.title)) {
                                    OccupationRow(title: island.title, code: island.soc,
                                                  job: Backend.AtlasJob(socCode: island.soc, title: island.title,
                                                                        underwaterShare: island.underwater, horizonMonths: nil))
                                }
                                .buttonStyle(.plain)
                                .padding(.horizontal, 12)
                            }
                        }
                    } else {
                        Text("Islands you open in the Atlas are logged here, with how much of each week is underwater.")
                            .font(Theme.sans(14)).foregroundStyle(Theme.mist)
                            .padding(.horizontal, 24)
                    }
                    Text("Kept on this phone only.").font(Theme.mono(10.5)).foregroundStyle(Theme.faint)
                        .padding(.horizontal, 24)
                }
                .padding(.bottom, 32)
            }
            .abyssBackground()
            .navigationDestination(for: Backend.Occupation.self) { occupation in
                AtlasDetailView(occupation: occupation)
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    static func milestones(log: Logbook, store: ProfileStore) -> [Milestone] {
        log.milestones(hasIsland: store.profile != nil, checkIns: store.checkIns.count,
                       bestStreak: UserDefaults.standard.integer(forKey: "duelBest"),
                       bestDayRun: DailyDuelRecord().bestRun)
    }
}

private struct MilestoneRow: View {
    let milestone: Milestone

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().stroke(Theme.line, lineWidth: 3)
                Circle().trim(from: 0, to: milestone.progress)
                    .stroke(Theme.tide, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                if milestone.done {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Theme.tide)
                }
            }
            .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(milestone.title).font(Theme.sans(15, weight: .semibold))
                    .foregroundStyle(milestone.done ? Theme.tide : Theme.bone)
                Text(milestone.detail).font(Theme.sans(13)).foregroundStyle(Theme.mist)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Text(milestone.done ? "Done" : "\(min(milestone.current, milestone.target))/\(milestone.target)")
                .font(Theme.mono(12, weight: .medium))
                .foregroundStyle(milestone.done ? Theme.tide : Theme.faint)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .accessibilityElement(children: .combine)
    }
}
