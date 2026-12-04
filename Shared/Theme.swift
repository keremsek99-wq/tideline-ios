import CoreText
import SwiftUI

/// Abyss palette. The app is dark only (UIUserInterfaceStyle = Dark).
/// Contrast on `abyss`: bone 16.8:1, mist 9.0:1, muted 6.6:1, faint 5.2:1, tide 12.4:1, signal 7.6:1.
enum Theme {
    static let abyss = Color(hex: 0x04070C)
    static let trench = Color(hex: 0x0A1220)
    static let line = Color(hex: 0x1C2A40)
    static let lineStrong = Color(hex: 0x2A3A55)
    static let bone = Color(hex: 0xECE8DF)
    static let mist = Color(hex: 0xA9B1BF)
    static let muted = Color(hex: 0x8C96A8)
    static let faint = Color(hex: 0x7A859A)
    /// Water, AI.
    static let tide = Color(hex: 0x4FE3D2)
    static let tideSoft = Color(hex: 0x7FEDE2)
    /// People, high ground.
    static let signal = Color(hex: 0xFF7A45)
    static let signalSoft = Color(hex: 0xFF9A70)
    static let shore = Color(hex: 0xFFB08A)

    static func color(for status: TaskStatus) -> Color {
        switch status {
        case .underwater: return tide
        case .shoreline: return shore
        case .highGround, .summit: return signal
        }
    }

    /// Display serif (Instrument Serif, OFL). Falls back to the system serif if the font failed to register.
    static func serif(_ size: CGFloat, italic: Bool = false, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        if FontRegistry.serifAvailable {
            return .custom(italic ? "InstrumentSerif-Italic" : "InstrumentSerif-Regular", size: size, relativeTo: style)
        }
        let base = Font.system(size: size, design: .serif)
        return italic ? base.italic() : base
    }

    static func mono(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    static func sans(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }
}

enum FontRegistry {
    private(set) static var serifAvailable = false

    /// Registers the bundled fonts for this process. Call once at launch.
    static func registerBundledFonts() {
        let names = ["InstrumentSerif-Regular", "InstrumentSerif-Italic"]
        var ok = true
        for name in names {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf") else {
                ok = false
                continue
            }
            var error: Unmanaged<CFError>?
            if !CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) {
                // Already registered (e.g. SwiftUI previews) is fine; anything else means fallback.
                if let err = error?.takeRetainedValue(),
                   CFErrorGetCode(err) != CTFontManagerError.alreadyRegistered.rawValue {
                    ok = false
                }
            }
        }
        serifAvailable = ok
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}

/// RGB triple for interpolated terrain colors.
struct RGB {
    var r: Double, g: Double, b: Double

    init(_ hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }

    init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    func mix(_ other: RGB, _ t: Double) -> RGB {
        let k = min(1, max(0, t))
        return RGB(r: r + (other.r - r) * k, g: g + (other.g - g) * k, b: b + (other.b - b) * k)
    }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b, opacity: 1) }
}
