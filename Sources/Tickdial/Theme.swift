// Colour tokens as numbers, so Tests/ can hold them to Apple's contrast floor,
// including every colour the moving background passes through.
import Foundation

struct RGBA: Equatable, CustomStringConvertible {
    var r, g, b, a: Double
    init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) { (self.r, self.g, self.b, self.a) = (r, g, b, a) }
    init(hex: UInt32, _ a: Double = 1) {
        self.init(Double(hex >> 16 & 0xFF) / 255, Double(hex >> 8 & 0xFF) / 255, Double(hex & 0xFF) / 255, a)
    }
    static let white = RGBA(1, 1, 1), black = RGBA(0, 0, 0)

    func over(_ base: RGBA) -> RGBA {
        RGBA(r * a + base.r * (1 - a), g * a + base.g * (1 - a), b * a + base.b * (1 - a))
    }
    func opacity(_ value: Double) -> RGBA { RGBA(r, g, b, a * value) }
    var luminance: Double {
        func linear(_ v: Double) -> Double { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }
    var description: String {
        String(format: "#%02X%02X%02X@%.2f", Int(r * 255), Int(g * 255), Int(b * 255), a)
    }
}

func mix(_ x: RGBA, _ y: RGBA, _ t: Double) -> RGBA {
    RGBA(x.r * (1 - t) + y.r * t, x.g * (1 - t) + y.g * t, x.b * (1 - t) + y.b * t, x.a * (1 - t) + y.a * t)
}

func contrast(_ a: RGBA, _ b: RGBA) -> Double {
    let (hi, lo) = (max(a.luminance, b.luminance), min(a.luminance, b.luminance))
    return (hi + 0.05) / (lo + 0.05)
}

/// Colours for one appearance. The three moods are calm, amber (10 minutes) and hot (1 minute).
struct Skin {
    let text, secondary, tertiary, hairline, glass, rim: RGBA
    let track: RGBA        // the groove the answer thumb slides in
    let accents: [RGBA]    // per mood: words and lines
    let fills: [RGBA]      // per mood: the solid Join key, the same bright colour in both appearances
    let onFill, thumb, onThumb, error: RGBA
    let meshes: [[RGBA]]   // nine points of a 3 x 3 mesh, per mood

    private func blend<T>(_ stops: [T], _ urgency: Double, _ between: (T, T, Double) -> T) -> T {
        let u = min(max(urgency, 0), 1)
        return u <= 0.5 ? between(stops[0], stops[1], u * 2) : between(stops[1], stops[2], u * 2 - 1)
    }
    func mesh(urgency: Double) -> [RGBA] {
        blend(meshes, urgency) { a, b, t in zip(a, b).map { mix($0, $1, t) } }
    }
    func accent(urgency: Double) -> RGBA { blend(accents, urgency, mix) }
    func fill(urgency: Double) -> RGBA { blend(fills, urgency, mix) }
    /// Small words in the mood colour, on a wash of it: leaned toward the text colour to stay readable.
    func ink(urgency: Double) -> RGBA { mix(accent(urgency: urgency), text, 0.4) }

    private static func stops(_ hex: [UInt32]) -> [RGBA] { hex.map { RGBA(hex: $0) } }

    static let dark = Skin(
        text: RGBA(1, 1, 1, 0.97), secondary: RGBA(1, 1, 1, 0.80), tertiary: RGBA(1, 1, 1, 0.68),
        hairline: RGBA(1, 1, 1, 0.13), glass: RGBA(1, 1, 1, 0.055), rim: RGBA(1, 1, 1, 0.42),
        track: RGBA(1, 1, 1, 0.07),
        accents: stops([0x7CCBFF, 0xFFB547, 0xFF7A59]),
        fills: stops([0x7CCBFF, 0xFFB547, 0xFF6B47]),
        onFill: RGBA(hex: 0x06121A), thumb: RGBA(1, 1, 1, 0.96), onThumb: RGBA(hex: 0x0A141B),
        error: RGBA(hex: 0xFF8A80),
        // Near-black at the edges; the mood lives behind the dial (the middle points).
        meshes: [
            stops([0x090B0E, 0x0A1324, 0x090B0E, 0x0A1730, 0x123A66, 0x0C1A38, 0x08090C, 0x090B0E, 0x08090C]),
            stops([0x0C0B0A, 0x141009, 0x0C0B0A, 0x1B1105, 0x5C3600, 0x1F1006, 0x09090A, 0x0C0B0A, 0x09090A]),
            stops([0x0E0A0A, 0x180B0A, 0x0E0A0A, 0x230905, 0x701A06, 0x2B070A, 0x0A090A, 0x0E0A0A, 0x0A090A]),
        ])

    static let light = Skin(
        text: RGBA(hex: 0x08171F), secondary: RGBA(hex: 0x08171F, 0.80), tertiary: RGBA(hex: 0x08171F, 0.70),
        hairline: RGBA(0, 0, 0, 0.11), glass: RGBA(1, 1, 1, 0.55), rim: RGBA(1, 1, 1, 0.95),
        track: RGBA(0, 0, 0, 0.06),
        accents: stops([0x0A4F80, 0xC25E00, 0xB4260A]),
        fills: stops([0x7CCBFF, 0xFFB547, 0xFF6B47]),
        onFill: RGBA(hex: 0x06121A), thumb: RGBA(hex: 0x08171F), onThumb: .white,
        error: RGBA(hex: 0xA50E12),
        meshes: [
            stops([0xF5F6F8, 0xEEF3F9, 0xF5F6F8, 0xE4EEF9, 0xBFDDF8, 0xE9EBF8, 0xF7F8F9, 0xF5F6F8, 0xF7F8F9]),
            stops([0xF8F6F4, 0xFAF3E8, 0xF8F6F4, 0xFCEFD8, 0xFFD58F, 0xFAEBDA, 0xF8F8F7, 0xF8F6F4, 0xF8F8F7]),
            stops([0xF8F5F5, 0xFAEDEA, 0xF8F5F5, 0xFCE5DF, 0xFFC2B0, 0xFAE2E2, 0xF8F7F7, 0xF8F5F5, 0xF8F7F7]),
        ])
}
