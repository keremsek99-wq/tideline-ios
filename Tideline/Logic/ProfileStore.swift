import Foundation

/// The user's island and the current tide. Persisted as JSON in Application Support.
@MainActor
final class ProfileStore: ObservableObject {
    @Published private(set) var profile: WorkProfile? = nil
    @Published private(set) var tide: TideConfig
    @Published private(set) var island: IslandModel? = nil
    /// The user's planned week: hours per task id. Cleared when the island is rescanned.
    @Published private(set) var plan: [String: Double]? = nil

    /// A sample island for onboarding and previews (bundled model/sample_profile.json).
    let sample: WorkProfile
    let sampleIsland: IslandModel

    private let fileURL: URL

    init(fileURL: URL? = nil) {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.fileURL = fileURL ?? dir.appendingPathComponent("profile.json")
        self.sample = Self.bundledSample()
        self.sampleIsland = IslandModel(tasks: sample.tasks)
        self.tide = Self.bundledTide()
        load()
        #if DEBUG
        if UserDefaults.standard.string(forKey: "seedState") == "sample" {
            set(sample)
        } else if UserDefaults.standard.string(forKey: "seedState") == "empty" {
            profile = nil
            island = nil
        }
        #endif
    }

    var waterLevel: Double { TideModel.waterLevel(tide) }

    func set(_ newProfile: WorkProfile) {
        if newProfile.tasks.map(\.id) != profile?.tasks.map(\.id) { clearPlan() }
        profile = newProfile
        island = IslandModel(tasks: newProfile.tasks)
        save()
    }

    func savePlan(_ hours: [String: Double]) {
        plan = hours
        if let data = try? JSONEncoder().encode(hours) { UserDefaults.standard.set(data, forKey: "plan") }
    }

    func clearPlan() {
        plan = nil
        UserDefaults.standard.removeObject(forKey: "plan")
    }

    func update(tide newTide: TideConfig) {
        tide = newTide
        if let data = try? JSONEncoder().encode(newTide) {
            UserDefaults.standard.set(data, forKey: "tide")
        }
    }

    func refreshTide() async {
        if let latest = await Backend.shared.latestTide(), latest != tide {
            update(tide: latest)
        }
    }

    func reset() async {
        await Backend.shared.deleteRemoteData()
        profile = nil
        island = nil
        clearPlan()
        try? FileManager.default.removeItem(at: fileURL)
    }

    // MARK: Persistence

    private func load() {
        if let data = UserDefaults.standard.data(forKey: "tide"),
           let saved = try? JSONDecoder().decode(TideConfig.self, from: data) {
            tide = saved
        }
        if let data = UserDefaults.standard.data(forKey: "plan"),
           let saved = try? JSONDecoder().decode([String: Double].self, from: data) {
            plan = saved
        }
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let saved = try? decoder.decode(WorkProfile.self, from: data) {
            profile = saved
            island = IslandModel(tasks: saved.tasks)
        }
    }

    private func save() {
        guard let profile else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(profile).write(to: fileURL, options: [.atomic, .completeFileProtection])
        } catch {
            // The island is rebuilt on the next scan; nothing else depends on this write.
        }
    }

    nonisolated static func bundledSample() -> WorkProfile {
        guard let url = Bundle.main.url(forResource: "sample_profile", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let profile = try? JSONDecoder().decode(WorkProfile.self, from: data)
        else {
            return WorkProfile(role: "Sample", socCode: nil, tasks: [], scannedAt: nil)
        }
        return profile
    }

    nonisolated static func bundledTide() -> TideConfig {
        guard let url = Bundle.main.url(forResource: "default_tide", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let tide = try? JSONDecoder().decode(TideConfig.self, from: data)
        else { return .fallback }
        return tide
    }
}
