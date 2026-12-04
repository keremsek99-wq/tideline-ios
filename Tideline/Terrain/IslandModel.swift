import SwiftUI

/// A user's week drawn as an island: one peak per task, the peak's height is the task's elevation.
/// Built once per profile (a few milliseconds) and drawn every frame by `TerrainCanvas`.
final class IslandModel {
    struct Layer {
        let level: Double
        /// Region at or above `level`, in grid units.
        let fill: Path
        /// Contour line at `level`, in grid units.
        let line: Path
    }

    struct Peak: Identifiable {
        let id: String
        let name: String
        let elevation: Double
        /// Grid position of the summit (0...gridSize-1).
        let x: Double
        let y: Double
        /// Drawn height of the summit (≈ elevation).
        let top: Double
    }

    static let levels: [Double] = Array(stride(from: 3.0, through: 98.0, by: 5.0))

    let gridSize: Int
    let layers: [Layer]
    let peaks: [Peak]

    init(tasks: [WorkTask], gridSize: Int = 96) {
        self.gridSize = gridSize
        let (field, peaks) = Self.heightfield(tasks: tasks, n: gridSize)
        self.peaks = peaks
        self.layers = Self.levels.map { Self.layer(field: field, n: gridSize, level: $0) }
    }

    // MARK: Height field

    /// The tallest task stands in the middle. The rest sit on a ring: taller ones at the back,
    /// lower ones in front, so no peak hides another and the flooded hills face the viewer.
    static func heightfield(tasks: [WorkTask], n: Int) -> ([Double], [Peak]) {
        let ordered = tasks.sorted { $0.elevation > $1.elevation }
        struct Site { let task: WorkTask; let cx: Double; let cy: Double; let sigma: Double }
        func sigma(_ task: WorkTask) -> Double {
            0.055 + 0.035 * min(1, (max(0, task.hoursPerWeek) / 8).squareRoot())
        }
        var sites: [Site] = []
        if let summit = ordered.first {
            sites.append(Site(task: summit, cx: 0.5, cy: 0.45, sigma: sigma(summit)))
        }
        let rest = Array(ordered.dropFirst())
        let slotStep: Double = rest.isEmpty ? 0 : 2 * Double.pi / Double(rest.count)
        let start: Double = -Double.pi / 2 + 0.35
        var slots: [Double] = []
        for k in 0..<rest.count {
            let angle: Double = start + Double(k) * slotStep
            slots.append(angle)
        }
        slots.sort { (a: Double, b: Double) -> Bool in sin(a) < sin(b) } // back of the island first
        for (idx, pair) in zip(rest, slots).enumerated() {
            let (task, angle) = pair
            let t: Double = rest.count > 1 ? Double(idx) / Double(rest.count - 1) : 0
            let radius: Double = 0.2 + 0.1 * t
            let cx: Double = 0.5 + radius * cos(angle)
            let cy: Double = 0.5 + radius * sin(angle) * 0.9
            sites.append(Site(task: task, cx: cx, cy: cy, sigma: sigma(task)))
        }

        func base(_ x: Double, _ y: Double) -> Double {
            let dx = x - 0.5, dy = y - 0.5
            let island = 18 * exp(-(dx * dx / 0.075 + dy * dy / 0.05))
            let shelf = 6 * exp(-(dx * dx / 0.16 + dy * dy / 0.11))
            let ripple = 1.6 * sin(13 * x + 1.3) * sin(11 * y + 0.4) + 0.9 * sin(29 * x + 2.1) * sin(23 * y + 1.7)
            let falloff = pow(max(0, 1 - (dx * dx / 0.2 + dy * dy / 0.16)), 0.45)
            return max(0, (island + shelf + ripple) * falloff)
        }

        func height(_ x: Double, _ y: Double) -> Double {
            let b = base(x, y)
            var v = b
            for s in sites {
                let dx = (x - s.cx) / s.sigma, dy = (y - s.cy) / (s.sigma * 0.9)
                let peak = s.task.elevation * exp(-(dx * dx + dy * dy)) + 0.25 * b
                if peak > v { v = peak }
            }
            return min(100, max(0, v))
        }

        var values = [Double](repeating: 0, count: n * n)
        let step = 1.0 / Double(n - 1)
        for j in 0..<n {
            for i in 0..<n {
                values[j * n + i] = height(Double(i) * step, Double(j) * step)
            }
        }
        let peaks = sites.map { s in
            Peak(id: s.task.id, name: s.task.name, elevation: s.task.elevation,
                 x: s.cx * Double(n - 1), y: s.cy * Double(n - 1), top: height(s.cx, s.cy))
        }
        return (values, peaks)
    }

    // MARK: Contours (marching squares)

    /// Fill = union of the in-region part of every cell (full cells merged into row runs);
    /// line = the iso-segments. Every polygon is wound the same way, so the non-zero fill is the union.
    static func layer(field v: [Double], n: Int, level t: Double) -> Layer {
        var fill = Path()
        var line = Path()
        for j in 0..<(n - 1) {
            var runStart: Int?
            for i in 0..<(n - 1) {
                let a = v[j * n + i], b = v[j * n + i + 1]
                let c = v[(j + 1) * n + i + 1], d = v[(j + 1) * n + i]
                let ia = a >= t, ib = b >= t, ic = c >= t, id = d >= t
                if ia && ib && ic && id {
                    if runStart == nil { runStart = i }
                    continue
                }
                if let s = runStart {
                    fill.addRect(CGRect(x: Double(s), y: Double(j), width: Double(i - s), height: 1))
                    runStart = nil
                }
                if !(ia || ib || ic || id) { continue }

                let x0 = Double(i), y0 = Double(j)
                let corners: [(Double, Double, Double, Bool)] = [
                    (x0, y0, a, ia), (x0 + 1, y0, b, ib), (x0 + 1, y0 + 1, c, ic), (x0, y0 + 1, d, id),
                ]
                var polygon: [CGPoint] = []
                var crossings: [CGPoint] = []
                for k in 0..<4 {
                    let p = corners[k], q = corners[(k + 1) % 4]
                    if p.3 { polygon.append(CGPoint(x: p.0, y: p.1)) }
                    if p.3 != q.3 {
                        let f = (t - p.2) / (q.2 - p.2)
                        let point = CGPoint(x: p.0 + (q.0 - p.0) * f, y: p.1 + (q.1 - p.1) * f)
                        polygon.append(point)
                        crossings.append(point)
                    }
                }
                if let first = polygon.first {
                    fill.move(to: first)
                    for point in polygon.dropFirst() { fill.addLine(to: point) }
                    fill.closeSubpath()
                }
                var k = 0
                while k + 1 < crossings.count {
                    line.move(to: crossings[k])
                    line.addLine(to: crossings[k + 1])
                    k += 2
                }
            }
            if let s = runStart {
                fill.addRect(CGRect(x: Double(s), y: Double(j), width: Double(n - 1 - s), height: 1))
            }
        }
        return Layer(level: t, fill: fill, line: line)
    }
}
