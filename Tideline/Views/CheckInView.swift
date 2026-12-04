import SwiftUI

/// Log where this week's hours actually went. Free: the habit is the point.
struct CheckInView: View {
    @EnvironmentObject private var store: ProfileStore
    @Environment(\.dismiss) private var dismiss

    @State private var hours: [String: Double] = [:]
    @State private var remind = WeeklyReminder.isOn
    @State private var reminderNote: String?
    @State private var started = false

    var body: some View {
        let profile = store.profile ?? store.sample
        let tide = store.tide
        let water = TideModel.waterLevel(tide)
        let logged = profile.withHours(hours)
        let share = TideModel.underwaterShare(logged.tasks, level: water)
        let scanShare = TideModel.underwaterShare(profile.tasks, level: water)
        let planShare: Double? = store.plan.map { TideModel.underwaterShare(profile.withHours($0).tasks, level: water) }
        let week = CheckIn.weekStart()

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Kicker("Week of \(week.formatted(.dateTime.month(.abbreviated).day()))")
                        Text("Where did your hours go?").font(Theme.serif(32)).foregroundStyle(Theme.bone)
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

                Text("Rough is fine. Adjust each task to what you actually spent this week.")
                    .font(Theme.sans(14)).foregroundStyle(Theme.mist)
                    .padding(.horizontal, 24)

                HStack(spacing: 10) {
                    StatTile(title: "This week", value: PlannerView.percent(share),
                             color: share < scanShare - 0.005 ? Theme.signalSoft : Theme.bone)
                    StatTile(title: "Scan", value: PlannerView.percent(scanShare))
                    StatTile(title: "Plan", value: planShare.map(PlannerView.percent) ?? "—")
                }
                .padding(.horizontal, 24)
                Text("Share of the week underwater")
                    .font(Theme.mono(10.5)).foregroundStyle(Theme.faint)
                    .padding(.horizontal, 24)

                VStack(spacing: 2) {
                    ForEach(logged.tasks.sorted { $0.elevation > $1.elevation }) { task in
                        HourRow(
                            task: task,
                            status: TideModel.status(of: task, in: logged.tasks, tide: tide),
                            original: profile.tasks.first { $0.id == task.id }?.hoursPerWeek ?? task.hoursPerWeek,
                            hours: Binding(get: { hours[task.id] ?? task.hoursPerWeek }, set: { hours[task.id] = $0 }),
                            onInfo: {}
                        )
                    }
                }
                .padding(.horizontal, 12)

                VStack(alignment: .leading, spacing: 6) {
                    Toggle(isOn: $remind) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Remind me on Mondays").font(Theme.sans(15, weight: .medium)).foregroundStyle(Theme.bone)
                            Text("A local reminder at 9:00. Nothing leaves your phone.")
                                .font(Theme.sans(12)).foregroundStyle(Theme.muted)
                        }
                    }
                    .tint(Theme.tide)
                    if let reminderNote {
                        Text(reminderNote).font(Theme.sans(12)).foregroundStyle(Theme.shore)
                    }
                }
                .card()
                .padding(.horizontal, 24)
                .onChange(of: remind) { _, on in
                    Task {
                        if on {
                            let ok = await WeeklyReminder.enable()
                            if !ok {
                                remind = false
                                reminderNote = "Notifications are off for Above Water. Turn them on in Settings."
                            }
                        } else {
                            WeeklyReminder.disable()
                        }
                    }
                }

                Button(store.thisWeek == nil ? "Log this week" : "Update this week") {
                    store.saveCheckIn(hours)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.horizontal, 24)
            }
            .padding(.bottom, 32)
        }
        .abyssBackground()
        .presentationDragIndicator(.visible)
        .onAppear {
            guard !started else { return }
            started = true
            hours = store.thisWeek?.hours ?? store.checkIns.last?.hours ?? store.plan ?? PlannerView.current(profile.tasks)
        }
    }
}
