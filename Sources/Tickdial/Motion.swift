// Everything that moves is a pure function of two clocks, so the video renderer shows
// exactly what the app shows. No implicit SwiftUI animations anywhere.
import SwiftUI

struct Moment {
    var now: Date      // the wall clock on screen (the video may run it fast)
    var clock: Double  // animation seconds, monotonic
    var opened: Double // `clock` when the popover opened
    var still: Bool    // Reduce Motion: fades only
    var fastForward = false
    var drift = true   // the slow background movement; the GIF holds it still to stay small

    /// 0 → 1 with a spring, `delay` seconds after `start`. Reduce Motion: a short fade.
    func spring(since start: Double, delay: Double = 0, response: Double = 0.5, damping: Double = 0.76) -> Double {
        let t = clock - start - delay
        guard t > 0 else { return 0 }
        if still { return min(1, t / 0.25) }
        return t > 4 ? 1 : Spring(response: response, dampingRatio: damping).value(target: 1.0, time: t)
    }

    /// The staggered entrance: the groups land one after the other within half a second.
    func entrance(_ delay: Double) -> Double {
        spring(since: opened, delay: still ? 0 : delay, response: 0.38, damping: 0.75)
    }
}

extension View {
    /// Rise and fade in, in turn.
    func enters(_ m: Moment, _ delay: Double, rise: CGFloat = 12) -> some View {
        let p = m.entrance(delay)
        return opacity(min(max(p * 2, 0), 1)).offset(y: m.still ? 0 : (1 - p) * rise)
    }
}

/// Digits that roll upward when they change, one line high, so old and new never overlap. `parts` are right-aligned, so "10" to "9" keeps its place.
struct RollingText: View {
    let text: String
    let previous: String
    let progress: Double
    let still: Bool
    let travel: CGFloat
    let digit: Font
    let unit: Font

    var body: some View {
        let new = Array(text)
        let old = Array(String(repeating: " ", count: max(0, new.count - previous.count)) + previous.suffix(new.count))
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            ForEach(new.indices, id: \.self) { i in
                cell(new[i], from: old[i])
            }
        }
        .accessibilityElement()
        .accessibilityLabel(text)
    }

    @ViewBuilder private func cell(_ new: Character, from old: Character) -> some View {
        if new == " " {
            Color.clear.frame(width: 7, height: 1)
        } else if new == old || progress >= 0.999 {
            glyph(new)
        } else {
            // The old glyph leaves upward while the new one follows a full line below it.
            // The old one is gone by halfway; with Reduce Motion it is a plain cross-fade.
            let shift = still ? 0 : travel
            glyph(new)
                .opacity(min(max(still ? progress : progress * 2 - 0.4, 0), 1))
                .offset(y: shift * (1 - progress))
                .overlay(alignment: .bottom) {
                    glyph(old).opacity(max(0, 1 - progress * 2)).offset(y: -shift * progress)
                }
        }
    }

    private func glyph(_ c: Character) -> some View {
        // "h" and "m" step back from their numbers; a word like "Now" stays whole.
        Text(String(c)).font(c.isLetter ? unit : digit)
            .opacity(c.isLetter && text.contains(where: \.isNumber) ? 0.7 : 1)
    }
}
