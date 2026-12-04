import SwiftUI

/// The island, drawn as stacked contour layers in a 2.5D view, with the water at `level` (0...100).
/// Animate `level` with `withAnimation` to flood or drain the island; waves and peak rings move on their own.
struct TerrainView: View {
    let island: IslandModel
    var level: Double
    /// Onboarding: the tide breathes in and out on its own and `level` is ignored.
    var loop = false
    var showLabels = true
    /// Called with a task id when the user taps near a peak.
    var onTapPeak: ((String) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let aspect = 390.0 / 289.0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion)) { timeline in
            let phase = reduceMotion ? 0 : timeline.date.timeIntervalSinceReferenceDate
            TerrainCanvas(
                island: island,
                level: loop ? Self.loopLevel(phase) : level,
                phase: phase,
                showLabels: showLabels
            )
        }
        .aspectRatio(Self.aspect, contentMode: .fit)
        .overlay {
            if let onTapPeak {
                GeometryReader { geo in
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { location in
                            if let id = Self.peak(near: location, island: island, size: geo.size) { onTapPeak(id) }
                        }
                }
            }
        }
    }

    /// The peak whose summit is closest to `location`, within a finger's width.
    static func peak(near location: CGPoint, island: IslandModel, size: CGSize) -> String? {
        var best: (id: String, distance: Double)?
        for peak in island.peaks {
            let p = TerrainCanvas.project(x: peak.x, y: peak.y, height: peak.top, gridSize: island.gridSize, size: size)
            let d = Double(hypot(p.x - location.x, p.y - location.y))
            if d < 34, d < (best?.distance ?? .infinity) { best = (peak.id, d) }
        }
        return best?.id
    }

    static func loopLevel(_ t: Double) -> Double {
        32 + 24 * sin(t * 0.5 - .pi / 2)
    }
}

/// Stateless renderer. `Animatable` so SwiftUI interpolates `level` frame by frame.
struct TerrainCanvas: View, Animatable {
    let island: IslandModel
    var level: Double
    var phase: Double
    var showLabels: Bool

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    private static let deep = RGB(0x092C34)
    private static let shallow = RGB(0x146268)
    private static let low = RGB(0x0B1321)
    private static let high = RGB(0x263246)

    var body: some View {
        Canvas { context, size in
            draw(in: &context, size: size)
        }
    }

    /// Screen position of a grid point at `height`, matching `draw`.
    static func project(x: Double, y: Double, height: Double, gridSize: Int, size: CGSize) -> CGPoint {
        let n = Double(gridSize - 1)
        let sx = size.width * 0.92 / n
        let sy = sx * 0.52
        let lift = size.height * 0.0032
        let ox = size.width * 0.04
        let cy = size.height * 0.64
        return CGPoint(x: ox + x * sx, y: cy + (y - n / 2) * sy - height * lift)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let n = Double(island.gridSize - 1)
        let sx = size.width * 0.92 / n
        let sy = sx * 0.52
        let lift = size.height * 0.0032
        let ox = size.width * 0.04
        let cy = size.height * 0.64

        func transform(_ height: Double) -> CGAffineTransform {
            CGAffineTransform(a: sx, b: 0, c: 0, d: sy, tx: ox, ty: cy - n / 2 * sy - height * lift)
        }
        func point(_ x: Double, _ y: Double, _ height: Double) -> CGPoint {
            CGPoint(x: ox + x * sx, y: cy + (y - n / 2) * sy - height * lift)
        }

        // Sea surface: a faint sheet and drifting wave rings at the current water height.
        let center = point(n / 2, n / 2, level)
        let seaR = n / 2 * sx
        let sheet = CGRect(x: center.x - seaR * 1.25, y: center.y - seaR * 0.65, width: seaR * 2.5, height: seaR * 1.3)
        context.fill(Path(ellipseIn: sheet), with: .color(Theme.tide.opacity(0.025 + level / 2600)))
        for k in 0..<5 {
            let rx = seaR * (0.8 + Double(k) * 0.14)
            let ry = rx * 0.52
            let ring = CGRect(x: center.x - rx, y: center.y - ry, width: rx * 2, height: ry * 2)
            let direction: Double = k.isMultiple(of: 2) ? 1 : -1
            context.stroke(
                Path(ellipseIn: ring),
                with: .color(Theme.tide.opacity(0.3 - Double(k) * 0.05)),
                style: StrokeStyle(lineWidth: 0.6, dash: [6 + Double(k) * 2, 5 + Double(k)], dashPhase: direction * phase * 6)
            )
        }

        // Contour layers, bottom to top. The first dry layer is the tideline.
        var tidelineDrawn = false
        for layer in island.layers {
            let t = transform(layer.level)
            let fill = layer.fill.applying(t)
            let line = layer.line.applying(t)
            if layer.level < level {
                let depth = level > 0 ? layer.level / level : 0
                context.fill(fill, with: .color(Self.deep.mix(Self.shallow, depth).color))
                context.stroke(line, with: .color(Theme.tide.opacity(0.2 + 0.4 * depth)), lineWidth: 0.6)
            } else {
                let up = (layer.level - level) / max(1, 100 - level)
                context.fill(fill, with: .color(Self.low.mix(Self.high, up).color))
                if !tidelineDrawn {
                    tidelineDrawn = true
                    context.stroke(line, with: .color(Theme.tide.opacity(0.28)), lineWidth: 4)
                    context.stroke(line, with: .color(Theme.tide), lineWidth: 1.3)
                } else {
                    context.stroke(line, with: .color(Theme.bone.opacity(0.24 + 0.3 * up)), lineWidth: 0.6)
                }
            }
        }

        // Peaks: orange while dry, tide-coloured once underwater.
        for (index, peak) in island.peaks.enumerated() {
            let p = point(peak.x, peak.y, peak.top)
            let under = peak.elevation < level
            if !under {
                let r = 6.5 + 1.5 * sin(phase * 3 + Double(index))
                context.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)),
                               with: .color(Theme.signal.opacity(0.45)), lineWidth: 0.8)
            }
            context.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)),
                         with: .color(under ? Theme.tide : Theme.signal))

            guard showLabels else { continue }
            let text = Text(peak.name)
                .font(Theme.mono(10, weight: .medium))
                .foregroundColor(under ? Theme.tideSoft : Theme.bone)
            let resolved = context.resolve(text)
            let width = resolved.measure(in: size).width
            let at: CGPoint
            let anchor: UnitPoint
            if index == 0 {
                at = CGPoint(x: p.x, y: p.y - 10)
                anchor = .bottom
            } else {
                let fitsRight = p.x + 7 + width <= size.width - 2
                let fitsLeft = p.x - 7 - width >= 2
                let goRight = p.x >= size.width / 2 ? fitsRight || !fitsLeft : !fitsLeft
                at = CGPoint(x: goRight ? p.x + 7 : p.x - 7, y: p.y - 3)
                anchor = goRight ? .leading : .trailing
            }
            context.drawLayer { layer in
                layer.addFilter(.shadow(color: Theme.abyss, radius: 2))
                layer.draw(resolved, at: at, anchor: anchor)
            }
        }
    }
}
