import SwiftUI

struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.sans(17, weight: .semibold))
            .foregroundStyle(Theme.abyss)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(Capsule().fill(configuration.isPressed ? Color.white : Theme.bone))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.sans(15, weight: .medium))
            .foregroundStyle(Theme.bone)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Capsule().strokeBorder(configuration.isPressed ? Theme.tide : Theme.line, lineWidth: 1))
            .contentShape(Capsule())
    }
}

/// Small uppercase monospaced label.
struct Kicker: View {
    let text: String
    var color: Color = Theme.faint

    init(_ text: String, color: Color = Theme.faint) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text.uppercased())
            .font(Theme.mono(11, weight: .medium))
            .tracking(1.4)
            .foregroundStyle(color)
    }
}

struct StatTile: View {
    let title: String
    let value: String
    var unit: String = ""
    var color: Color = Theme.bone

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Kicker(title)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(Theme.sans(22, weight: .semibold)).foregroundStyle(color)
                if !unit.isEmpty {
                    Text(unit).font(Theme.sans(13)).foregroundStyle(Theme.mist)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

/// An integer that counts when its value is animated.
struct CountingText: View, Animatable {
    var value: Double
    var font: Font

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        Text("\(Int(value.rounded()))").font(font).monospacedDigit()
    }
}

/// "Wave" brand mark: three stacked swells.
struct WaveMark: View {
    var size: CGFloat = 22

    var body: some View {
        Canvas { context, canvasSize in
            let w = canvasSize.width, h = canvasSize.height
            for k in 0..<3 {
                let y = h * (0.22 + 0.3 * Double(k))
                var path = Path()
                path.move(to: CGPoint(x: w * 0.04, y: y))
                path.addCurve(to: CGPoint(x: w * 0.5, y: y), control1: CGPoint(x: w * 0.18, y: y - h * 0.2),
                              control2: CGPoint(x: w * 0.32, y: y - h * 0.2))
                path.addCurve(to: CGPoint(x: w * 0.96, y: y), control1: CGPoint(x: w * 0.68, y: y + h * 0.2),
                              control2: CGPoint(x: w * 0.82, y: y + h * 0.2))
                let color = k == 0 ? Theme.bone : Theme.tide.opacity(k == 1 ? 1 : 0.45)
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
            }
        }
        .frame(width: size, height: size * 0.72)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Full-bleed abyss background.
    func abyssBackground() -> some View {
        background(Theme.abyss.ignoresSafeArea())
    }

    /// Fade-and-rise entrance, staggered by `delay`. No movement with Reduce Motion.
    func rise(_ shown: Bool, delay: Double = 0) -> some View {
        modifier(RiseModifier(shown: shown, delay: delay))
    }
}

private struct RiseModifier: ViewModifier {
    let shown: Bool
    let delay: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 14)
            .animation(.spring(response: 0.7, dampingFraction: 0.85).delay(delay), value: shown)
    }
}

extension TaskStatus {
    var title: String {
        switch self {
        case .underwater: return "Underwater"
        case .shoreline: return "Shoreline"
        case .highGround: return "High ground"
        case .summit: return "Summit"
        }
    }
}

enum Format {
    static func hours(_ h: Double) -> String {
        h.rounded() == h ? "\(Int(h)) h" : String(format: "%.1f h", h)
    }

    static func months(_ m: Double?) -> String {
        guard let m else { return "—" }
        if m < 1 { return "now" }
        return "\(Int(m.rounded()))"
    }
}
