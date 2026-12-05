// The working day as an instrument. Meetings are blocks on the ring (solid = accepted,
// hatched = not answered, half strength = maybe, grey = past). The accent arc inside runs from
// now to the next meeting, so the wait visibly burns down. In the last five minutes the
// whole ring turns into the countdown. Nothing here is ornament.
import SwiftUI

/// The answer to the focus meeting changing: the new fill wipes along its block.
struct Wipe {
    let from: Answer?
    let progress: Double
}

struct Dial: View {
    let meetings: [Meeting]
    let focus: Meeting?
    let window: ClosedRange<Date>
    let reading: Reading
    var footnote: String?
    var wipe: Wipe?
    var focusAnswer: Answer?
    let moment: Moment
    let skin: Skin
    let accent: RGBA

    static let height: CGFloat = 244
    static let centre = CGPoint(x: 170, y: 126)
    static let ring: CGFloat = 96     // radius of the meeting band
    private let band: CGFloat = 18
    private var centre: CGPoint { Self.centre }
    private var ring: CGFloat { Self.ring }

    /// Seconds since the five minute mark, while counting down to the start.
    private var lastFive: Double? {
        guard let focus else { return nil }
        let left = focus.start.timeIntervalSince(moment.now)
        return left > 0 && left <= 300 ? 300 - left : nil
    }

    var body: some View {
        ZStack {
            Canvas { context, _ in draw(&context) }
            readout.position(x: centre.x, y: centre.y)
        }
        .frame(width: 340, height: Self.height)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(reading.caption) \(reading.value.text)\(footnote.map { ", \($0)" } ?? "")")
    }

    // MARK: centre

    private var readout: some View {
        let text = reading.value.text
        let word = !text.contains(where: \.isNumber)   // "Now" and "Free" are as big as any number
        let size: CGFloat = text.count > 4 ? 66 : 80
        let changed = moment.clock - reading.value.sinceChange
        let roll = moment.fastForward ? 1 : moment.spring(since: changed, response: 0.3, damping: 0.9)
        let arrive = moment.spring(since: moment.opened, response: 0.38, damping: 0.75)
        let late = text.hasPrefix("+")
        // The numbers grow when the ring becomes the countdown, and "Now" lands with a bounce.
        var scale = 1.0
        if let lastFive {
            scale = moment.still ? 1.16 : 1.0 + 0.16 * moment.spring(since: moment.clock - lastFive, response: 0.4, damping: 0.65)
            if lastFive >= 290 && !moment.still && !moment.fastForward {   // a beat on each of the last ten
                scale *= 1 + 0.06 * sin(.pi * min(1, reading.value.sinceChange / 0.26))
            }
        } else if reading.caption == "Starting" && !moment.still {
            scale = 0.7 + 0.46 * moment.spring(since: changed, response: 0.35, damping: 0.55)
        } else if late {
            scale = 1.08
        }
        return VStack(spacing: 0) {
            Text(reading.caption)
                .font(.system(size: late ? 13 : 11, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(Color(late ? skin.text : skin.secondary))
            RollingText(
                text: text, previous: reading.value.previous, progress: roll, still: moment.still,
                travel: reading.value.previous.count == text.count ? 20 : 0,   // a new format just cross-fades
                digit: .system(size: size, weight: .heavy).width(.compressed).monospacedDigit(),
                unit: .system(size: word ? 72 : 24, weight: word ? .heavy : .bold).width(.compressed))
                .tracking(-0.5)
                .frame(width: 150, height: 92)
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.1),
                                             .init(color: .black, location: 0.9), .init(color: .clear, location: 1)],
                                     startPoint: .top, endPoint: .bottom))
                .scaleEffect(scale)
            if let footnote {
                Text(footnote)
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Color(skin.secondary))
            }
        }
        .foregroundStyle(Color(skin.text))
        .opacity(min(1, max(0, arrive * 1.5)))
    }

    // MARK: drawing

    private func point(_ radius: CGFloat, _ degrees: Double) -> CGPoint {
        let a = degrees * .pi / 180
        return CGPoint(x: centre.x + radius * cos(a), y: centre.y + radius * sin(a))
    }

    private func arc(_ radius: CGFloat, _ from: Double, _ to: Double) -> Path {
        var path = Path()
        path.addArc(center: centre, radius: radius, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
        return path
    }

    private func line(_ from: CGFloat, _ to: CGFloat, _ degrees: Double) -> Path {
        var path = Path()
        path.move(to: point(from, degrees))
        path.addLine(to: point(to, degrees))
        return path
    }

    private func draw(_ context: inout GraphicsContext) {
        let now = moment.now
        // Last five minutes: the day fades and the ring draws itself again, clockwise from the top.
        let t = lastFive.map { moment.still ? 1 : min(1, max(0, $0 - 0.12) / 0.55) } ?? 0
        let into = focus.map { now.timeIntervalSince($0.start) } ?? -1
        let back = moment.still || into < 0 ? 1 : min(1, into / 0.25)
        let day = lastFive.map { moment.still ? 0 : max(0, 1 - $0 / 0.15) } ?? back
        if day > 0 {
            context.drawLayer { layer in
                layer.opacity = day
                drawDay(&layer)
            }
        }
        if let focus, lastFive != nil {
            let left = focus.start.timeIntervalSince(now)
            let drawn = t * t * (3 - 2 * t)
            let style = StrokeStyle(lineWidth: band, lineCap: .butt)
            context.stroke(arc(ring, -90, 270), with: .color(Color(skin.text.opacity(0.09))), style: style)
            context.stroke(arc(ring, -90, -90 + 360 * drawn * ringFraction(secondsLeft: left)),
                           with: .color(Color(accent)), style: style)
        }
    }

    private func drawDay(_ context: inout GraphicsContext) {
        let now = moment.now
        let sweep = moment.still ? 1 : min(1, moment.spring(since: moment.opened, response: 0.5, damping: 0.95))
        let settle = moment.still ? 1 : moment.spring(since: moment.opened, delay: 0.08, response: 0.5, damping: 0.8)
        let handAt = 120 + (dialAngle(now, in: window) - 120) * settle
        let outer = ring + band / 2, inner = ring - band / 2

        // The day: what is left reads brighter than what is gone.
        let flat = StrokeStyle(lineWidth: band, lineCap: .butt)
        context.stroke(arc(ring, 120, 120 + 300 * sweep), with: .color(Color(skin.text.opacity(0.05))), style: flat)
        if handAt < 120 + 300 * sweep {
            context.stroke(arc(ring, handAt, 120 + 300 * sweep), with: .color(Color(skin.text.opacity(0.06))), style: flat)
        }

        // One tick per hour, a number every two.
        let calendar = Calendar.autoupdatingCurrent
        let hours = Int(window.upperBound.timeIntervalSince(window.lowerBound) / 3600)
        for i in 0...hours {
            let date = window.lowerBound.addingTimeInterval(Double(i) * 3600)
            let degrees = dialAngle(date, in: window)
            guard degrees <= 120 + 300 * sweep + 0.01 else { break }
            context.stroke(line(inner - 3, inner - 8, degrees), with: .color(Color(skin.text.opacity(0.4))), lineWidth: 1)
            let clear = degrees - 120 > 22 && 420 - degrees > 22   // the two ends have their own
            if calendar.component(.hour, from: date) % 2 == 0 && clear {
                let hour = date.formatted(.dateTime.hour(.defaultDigits(amPM: .omitted)))
                context.draw(label(hour, skin.tertiary), at: point(outer + 13, degrees))
            }
        }

        // The wait: from now to the next meeting. Under 8 degrees the countdown says it better.
        if let focus, focus.start > now {
            let to = dialAngle(focus.start, in: window)
            let lit = moment.still ? 1 : min(1, moment.spring(since: moment.opened, delay: 0.25, response: 0.45, damping: 0.9))
            let strength = min(1, max(0, (to - handAt - 4) / 4))
            if strength > 0 && lit > 0.01 {
                context.stroke(arc(inner - 5, handAt, handAt + (to - handAt) * lit), with: .color(Color(accent.opacity(strength))),
                               style: StrokeStyle(lineWidth: 4, lineCap: .butt))
            }
        }

        // Declined meetings are not part of the day you have.
        let attending = meetings.filter { $0.answer != .declined || $0.id == focus?.id }
        let share = lanes(attending)
        for (index, meeting) in attending.enumerated() {
            draw(meeting, lane: share[meeting.id], index: index, &context)
        }

        // The two ends of the day.
        let hour = Date.FormatStyle.dateTime.hour()
        context.draw(label(window.lowerBound.formatted(hour), skin.tertiary), at: point(outer + 13, 120))
        context.draw(label(window.upperBound.formatted(hour), skin.tertiary), at: point(outer + 13, 420))
        // Now: a short needle across the ring, clear of the numbers in the middle.
        context.stroke(line(inner - 3, outer + 1, handAt), with: .color(Color(skin.text)),
                       style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
        let tip = point(outer + 2, handAt)
        context.fill(Path(ellipseIn: CGRect(x: tip.x - 3.5, y: tip.y - 3.5, width: 7, height: 7)),
                     with: .color(Color(skin.text)))
    }

    private func label(_ string: String, _ colour: RGBA) -> Text {
        Text(string).font(.system(size: 11, weight: .semibold).monospacedDigit()).foregroundStyle(Color(colour))
    }

    private func draw(_ meeting: Meeting, lane: Int?, index: Int, _ context: inout GraphicsContext) {
        let grow = moment.still ? 1 : min(1.0, moment.spring(since: moment.opened, delay: 0.14 + Double(index) * 0.05,
                                                              response: 0.45, damping: 0.85))
        guard grow > 0.01 else { return }
        let from = dialAngle(meeting.start, in: window) + 0.5
        let length = max(3.5, dialAngle(meeting.end, in: window) - dialAngle(meeting.start, in: window) - 1)
        let to = from + length * grow
        let isFocus = meeting.id == focus?.id
        let full = band + (isFocus ? 4 : 0)
        let width = lane == nil ? full : (full - 2) / 2
        let radius = ring + (lane.map { ($0 == 0 ? 1 : -1) * (width + 2) / 2 } ?? 0)
        let outline = arc(radius, from, to).strokedPath(StrokeStyle(lineWidth: width, lineCap: .butt))

        if meeting.end <= moment.now {   // gone: the same block, drained of colour
            context.fill(outline, with: .color(Color(skin.text.opacity(0.17))))
            return
        }
        let colour = isFocus ? accent : skin.text.opacity(0.6)
        let answer = isFocus ? focusAnswer : meeting.answer

        func paint(_ answer: Answer?, _ context: inout GraphicsContext) {
            switch answer {
            case .needsAction:
                context.drawLayer { hatch in
                    hatch.clip(to: outline)
                    hatch.fill(outline, with: .color(Color(colour.opacity(0.2))))
                    let box = outline.boundingRect.insetBy(dx: -band, dy: -band)
                    var lines = Path()
                    var x = box.minX - box.height
                    while x < box.maxX {
                        lines.move(to: CGPoint(x: x, y: box.maxY))
                        lines.addLine(to: CGPoint(x: x + box.height, y: box.minY))
                        x += 5.5
                    }
                    hatch.stroke(lines, with: .color(Color(colour)), lineWidth: 2.4)
                }
                context.stroke(outline, with: .color(Color(colour)), lineWidth: 1)
            case .tentative:
                context.fill(outline, with: .color(Color(colour.opacity(0.5))))
            case .declined:
                context.stroke(outline, with: .color(Color(skin.text.opacity(0.4))), lineWidth: 1)
            default:
                context.fill(outline, with: .color(Color(colour)))
            }
        }

        if isFocus, let wipe, wipe.progress < 1 {
            // Old fill ahead of the wipe line, new fill behind it, travelling along the block.
            let cut = from + length * min(1, max(0, wipe.progress))
            var ahead = context
            ahead.clip(to: wedge(cut, to + 1))
            paint(wipe.from, &ahead)
            var behind = context
            behind.clip(to: wedge(from - 1, cut))
            paint(answer, &behind)
        } else {
            paint(answer, &context)
        }
    }

    private func wedge(_ from: Double, _ to: Double) -> Path {
        var path = Path()
        path.move(to: centre)
        path.addArc(center: centre, radius: ring + band + 6, startAngle: .degrees(from), endAngle: .degrees(to), clockwise: false)
        path.closeSubpath()
        return path
    }
}

/// The same legend as the ring, for list rows.
struct Swatch: View {
    let answer: Answer?
    let colour: RGBA

    var body: some View {
        Canvas { context, size in
            let circle = Path(ellipseIn: CGRect(origin: .zero, size: size).insetBy(dx: 0.75, dy: 0.75))
            var slash = Path()
            slash.move(to: CGPoint(x: 1.5, y: size.height - 1.5))
            slash.addLine(to: CGPoint(x: size.width - 1.5, y: 1.5))
            switch answer {
            case .needsAction:
                context.drawLayer { hatch in
                    hatch.clip(to: circle)
                    var lines = Path()
                    var x = -size.height
                    while x < size.width {
                        lines.move(to: CGPoint(x: x, y: size.height))
                        lines.addLine(to: CGPoint(x: x + size.height, y: 0))
                        x += 3.6
                    }
                    hatch.stroke(lines, with: .color(Color(colour)), lineWidth: 1.5)
                }
                context.stroke(circle, with: .color(Color(colour)), lineWidth: 1.25)
            case .tentative:
                context.fill(circle, with: .color(Color(colour.opacity(0.4))))
                context.stroke(circle, with: .color(Color(colour)), lineWidth: 1.75)
            case .declined:
                context.stroke(circle, with: .color(Color(colour)), lineWidth: 1)
                context.stroke(slash, with: .color(Color(colour)), lineWidth: 1.25)
            default:
                context.fill(circle, with: .color(Color(colour)))
            }
        }
        .frame(width: 11, height: 11)
        .accessibilityHidden(true)
    }
}
