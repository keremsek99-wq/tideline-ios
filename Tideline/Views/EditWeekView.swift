import SwiftUI

/// Correct the hours on your own island: a scan's estimate or a typical week rarely matches yours exactly.
/// Elevation never depends on hours, so only the shares change. A task at 0 h is removed.
struct EditWeekView: View {
    @EnvironmentObject private var store: ProfileStore
    @Environment(\.dismiss) private var dismiss

    @State private var hours: [String: Double] = [:]
    @State private var detail: WorkTask?
    @State private var started = false

    var body: some View {
        let profile = store.profile ?? store.sample
        let tide = store.tide
        let water = TideModel.waterLevel(tide)
        let edited = profile.withHours(hours)
        let kept = edited.tasks.filter { $0.hoursPerWeek > 0 }
        let removed = edited.tasks.count - kept.count
        let before = TideModel.underwaterShare(profile.tasks, level: water)
        let after = TideModel.underwaterShare(kept, level: water)
        let resets = removed > 0 && (store.plan != nil || !store.checkIns.isEmpty)

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Kicker(profile.role)
                        Text("Edit my week").font(Theme.serif(32)).foregroundStyle(Theme.bone)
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

                Text("Set each task to a normal week for you. A task's height stays the same; only how much of your week it takes changes. Set a task to 0 h to remove it.")
                    .font(Theme.sans(14)).foregroundStyle(Theme.mist)
                    .padding(.horizontal, 24)

                HStack(spacing: 10) {
                    StatTile(title: "Now", value: PlannerView.percent(before))
                    StatTile(title: "Edited", value: kept.isEmpty ? "—" : PlannerView.percent(after),
                             color: after < before - 0.005 ? Theme.signalSoft : Theme.bone)
                    StatTile(title: "Hours", value: Format.hours(kept.reduce(0) { $0 + $1.hoursPerWeek }))
                }
                .padding(.horizontal, 24)
                Text("Share of the week underwater")
                    .font(Theme.mono(10.5)).foregroundStyle(Theme.faint)
                    .padding(.horizontal, 24)

                VStack(spacing: 2) {
                    ForEach(edited.tasks.sorted { $0.elevation > $1.elevation }) { task in
                        HourRow(
                            task: task,
                            status: TideModel.status(of: task, in: edited.tasks, tide: tide),
                            original: profile.tasks.first { $0.id == task.id }?.hoursPerWeek ?? task.hoursPerWeek,
                            hours: Binding(get: { hours[task.id] ?? task.hoursPerWeek }, set: { hours[task.id] = $0 }),
                            onInfo: { detail = profile.tasks.first { $0.id == task.id } }
                        )
                        .opacity(task.hoursPerWeek > 0 ? 1 : 0.45)
                    }
                }
                .padding(.horizontal, 12)

                if resets {
                    Text("Removing a task clears your plan and logged weeks, since they were made for the old list.")
                        .font(Theme.sans(13)).foregroundStyle(Theme.shore)
                        .padding(.horizontal, 24)
                }

                Button("Save my week") {
                    var next = profile
                    next.tasks = kept
                    store.set(next)
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle())
                .disabled(kept.isEmpty)
                .opacity(kept.isEmpty ? 0.45 : 1)
                .padding(.horizontal, 24)
                .accessibilityIdentifier("save-week")
            }
            .padding(.bottom, 32)
        }
        .abyssBackground()
        .presentationDragIndicator(.visible)
        .sheet(item: $detail) { task in
            TaskDetailSheet(task: task, tasks: profile.tasks)
        }
        .onAppear {
            guard !started else { return }
            started = true
            hours = PlannerView.current(profile.tasks)
        }
    }
}
