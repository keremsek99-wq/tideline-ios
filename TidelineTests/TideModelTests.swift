import XCTest
@testable import Tideline

/// Pins the Swift model to model/test_vectors.json, the same file the Python and TypeScript tests read.
final class TideModelTests: XCTestCase {
    private struct Vectors: Decodable {
        struct ElevationCase: Decodable { var factors: TaskFactors; var elevation: Double }
        struct LevelCase: Decodable { var months: Double; var scenario: String; var level: Double }
        struct SampleSummary: Decodable {
            var underwaterShareNow: Double
            var horizonMonths: [String: Double]
            var statuses: [String]
        }
        var pointsPerDoubling: Double
        var tide: TideConfig
        var waterLevel: Double
        var elevations: [ElevationCase]
        var levelAt: [LevelCase]
        var sampleProfile: SampleSummary
    }

    private func vectors() throws -> Vectors {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "test_vectors", withExtension: "json"))
        return try JSONDecoder().decode(Vectors.self, from: Data(contentsOf: url))
    }

    func testScale() throws {
        let v = try vectors()
        XCTAssertEqual(TideModel.pointsPerDoubling, v.pointsPerDoubling, accuracy: 1e-6)
    }

    func testElevations() throws {
        for c in try vectors().elevations {
            XCTAssertEqual(TideModel.elevation(c.factors), c.elevation, accuracy: 0.011, "\(c.factors)")
        }
    }

    func testWaterLevelAndForecast() throws {
        let v = try vectors()
        XCTAssertEqual(TideModel.waterLevel(v.tide), v.waterLevel, accuracy: 0.011)
        for c in v.levelAt {
            let scenario = try XCTUnwrap(v.tide.scenarios.first { $0.id == c.scenario })
            XCTAssertEqual(TideModel.level(atMonths: c.months, scenario: scenario, tide: v.tide), c.level, accuracy: 0.011)
        }
    }

    func testSampleProfileSummary() throws {
        let v = try vectors()
        let profile = ProfileStore.bundledSample()
        XCTAssertFalse(profile.tasks.isEmpty, "sample_profile.json must be bundled in the app")
        let level = TideModel.waterLevel(v.tide)
        XCTAssertEqual(TideModel.underwaterShare(profile.tasks, level: level), v.sampleProfile.underwaterShareNow, accuracy: 1e-4)
        for (id, months) in v.sampleProfile.horizonMonths {
            let scenario = try XCTUnwrap(v.tide.scenarios.first { $0.id == id })
            let h = try XCTUnwrap(TideModel.horizonMonths(profile.tasks, scenario: scenario, tide: v.tide))
            XCTAssertEqual(h, months, accuracy: 0.011)
        }
        let statuses = profile.tasks.map { TideModel.status(of: $0, in: profile.tasks, tide: v.tide) }
        let expected: [TaskStatus] = v.sampleProfile.statuses.map {
            switch $0 {
            case "underwater": return .underwater
            case "shoreline": return .shoreline
            case "summit": return .summit
            default: return .highGround
            }
        }
        XCTAssertEqual(statuses, expected)
    }

    func testIslandHasLayersAndPeaks() {
        let profile = ProfileStore.bundledSample()
        let island = IslandModel(tasks: profile.tasks, gridSize: 48)
        XCTAssertEqual(island.layers.count, IslandModel.levels.count)
        XCTAssertEqual(island.peaks.count, profile.tasks.count)
        XCTAssertFalse(island.layers[0].fill.isEmpty, "the lowest layer is the whole island")
        for peak in island.peaks {
            XCTAssertEqual(peak.top, peak.elevation, accuracy: 6, "\(peak.name) should stand at about its elevation")
        }
    }

    func testSavingsPercentIsFloored() {
        XCTAssertEqual(ProEntitlement.yearlySavingsPercent(monthly: 12.99, yearly: 79.99), 48)
        XCTAssertNil(ProEntitlement.yearlySavingsPercent(monthly: 5, yearly: 80))
    }

    func testNeighboursPreferTheSameBroadGroup() {
        let group: [Backend.Occupation] = [
            .init(socCode: "11-2011.00", title: "Advertising and Promotions Managers"),
            .init(socCode: "11-2021.00", title: "Marketing Managers"),
            .init(socCode: "11-2022.00", title: "Sales Managers"),
            .init(socCode: "11-2032.00", title: "Public Relations Managers"),
        ]
        let codes = AtlasScreen.closest(to: "11-2021.00", in: group).map(\.socCode)
        XCTAssertEqual(codes, ["11-2022.00", "11-2011.00", "11-2032.00"])
    }
}
