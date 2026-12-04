import SwiftUI

/// The 9:16 card people post. Rendered to an image; the user's tasks are not on it.
struct ShareCard: View {
    let profile: WorkProfile
    let island: IslandModel
    let tide: TideConfig

    var body: some View {
        let level = TideModel.waterLevel(tide)
        let percent = Int((TideModel.underwaterShare(profile.tasks, level: level) * 100).rounded())
        let horizon = TideModel.horizonMonths(profile.tasks, scenario: tide.trend, tide: tide)
        let summit = profile.tasks.max { $0.elevation < $1.elevation }?.name ?? "—"

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("ABOVE WATER").font(Theme.mono(11, weight: .medium)).tracking(2.6)
                Spacer()
                Text(Date.now.formatted(.dateTime.day().month(.abbreviated).year())).font(Theme.mono(11))
                    .foregroundStyle(Theme.mist)
            }
            Text("MY WATERLINE").font(Theme.mono(11)).tracking(1.5).foregroundStyle(Theme.mist).padding(.top, 26)
            HStack(alignment: .top, spacing: 2) {
                Text("\(percent)").font(Theme.serif(120))
                Text("%").font(Theme.serif(54)).foregroundStyle(Theme.tide).padding(.top, 12)
            }
            Text("of my week is already underwater.").font(Theme.sans(18, weight: .medium))
            TerrainCanvas(island: island, level: level, phase: 0, showLabels: false)
                .aspectRatio(TerrainView.aspect, contentMode: .fit)
                .padding(.top, 18)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Horizon").font(Theme.mono(11)).foregroundStyle(Theme.mist)
                    Text(horizon.map { $0 < 1 ? "now" : "\(Int($0.rounded())) mo" } ?? "—").font(Theme.sans(18, weight: .semibold))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Summit").font(Theme.mono(11)).foregroundStyle(Theme.mist)
                    Text(summit).font(Theme.sans(18, weight: .semibold))
                }
            }
            .padding(.top, 14)
            Spacer(minLength: 0)
            Text("What's yours?").font(Theme.serif(26, italic: true)).foregroundStyle(Theme.tide)
            Text("Above Water · on the App Store").font(Theme.mono(11)).foregroundStyle(Theme.mist).padding(.top, 4)
        }
        .foregroundStyle(Theme.bone)
        .padding(28)
        .frame(width: 360, height: 640)
        .background(Theme.trench)
    }

    @MainActor
    static func render(profile: WorkProfile, island: IslandModel, tide: TideConfig) -> Image? {
        let renderer = ImageRenderer(content: ShareCard(profile: profile, island: island, tide: tide))
        renderer.scale = 3
        guard let image = renderer.uiImage else { return nil }
        return Image(uiImage: image)
    }
}

/// The card for a job from the Atlas, with the sharer's own number beside it when they have an island.
struct AtlasShareCard: View {
    let title: String
    let island: IslandModel
    let tasks: [WorkTask]
    let tide: TideConfig
    let mine: WorkProfile?

    var body: some View {
        let level = TideModel.waterLevel(tide)
        let share = TideModel.underwaterShare(tasks, level: level)
        let horizon = TideModel.horizonMonths(tasks, scenario: tide.trend, tide: tide)

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("ABOVE WATER · ATLAS").font(Theme.mono(11, weight: .medium)).tracking(2.2)
                Spacer()
                Text(Date.now.formatted(.dateTime.day().month(.abbreviated).year())).font(Theme.mono(11))
                    .foregroundStyle(Theme.mist)
            }
            Text(title).font(Theme.serif(30)).lineLimit(2).minimumScaleFactor(0.7).padding(.top, 20)
            HStack(alignment: .top, spacing: 2) {
                Text("\(Int((share * 100).rounded()))").font(Theme.serif(88))
                Text("%").font(Theme.serif(40)).foregroundStyle(Theme.tide).padding(.top, 8)
            }
            Text("of a typical week is already underwater.").font(Theme.sans(16, weight: .medium))
                .lineLimit(1).minimumScaleFactor(0.8)
            TerrainCanvas(island: island, level: level, phase: 0, showLabels: false)
                .aspectRatio(TerrainView.aspect, contentMode: .fit)
                .padding(.top, 8)
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Horizon").font(Theme.mono(11)).foregroundStyle(Theme.mist)
                    Text(PlannerView.horizon(horizon)).font(Theme.sans(18, weight: .semibold))
                }
                Spacer()
                if let mine {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("My week").font(Theme.mono(11)).foregroundStyle(Theme.mist)
                        Text(PlannerView.percent(TideModel.underwaterShare(mine.tasks, level: level)))
                            .font(Theme.sans(18, weight: .semibold)).foregroundStyle(Theme.signalSoft)
                    }
                }
            }
            .padding(.top, 12)
            Spacer(minLength: 14)
            Text("Where does your job stand?").font(Theme.serif(24, italic: true)).foregroundStyle(Theme.tide)
            Text("Above Water · on the App Store").font(Theme.mono(11)).foregroundStyle(Theme.mist).padding(.top, 4)
        }
        .foregroundStyle(Theme.bone)
        .padding(28)
        .frame(width: 360, height: 640)
        .background(Theme.trench)
    }

    @MainActor
    static func render(title: String, island: IslandModel, tasks: [WorkTask], tide: TideConfig, mine: WorkProfile?) -> Image? {
        let renderer = ImageRenderer(content: AtlasShareCard(title: title, island: island, tasks: tasks, tide: tide, mine: mine))
        renderer.scale = 3
        guard let image = renderer.uiImage else { return nil }
        return Image(uiImage: image)
    }
}
