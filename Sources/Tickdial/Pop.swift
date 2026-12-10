// The countdown pop-up: a drop that falls out of the menu bar, counts 3, 2, 1, 0 and splits
// into the join buttons, then pulls back up. Like the panel, it is a pure function of time, so the video renderer
// draws exactly what the app shows.
import AppKit
import Carbon.HIToolbox
import SwiftUI

let popSize = CGSize(width: 180, height: 100)

/// What changes while the pop-up is on screen.
@Observable
final class PopState {
    var hover: String?
    var pressed: String?    // the button just clicked, held down while it takes
    var settled = false     // nothing moves any more: stop drawing frames
    var closedAt: Date?
    @ObservationIgnored var frames = 0     // frames drawn, so a test can see the drawing stop
}

/// Just under the menu bar item, on its screen, even when the menu bar is tucked away.
func popFrame(item: CGRect, screen: CGRect, visible: CGRect) -> CGRect {
    let top = min(item.minY, visible.maxY) - 1
    let x = min(max(item.midX - popSize.width / 2, screen.minX), screen.maxX - popSize.width)
    return CGRect(x: x, y: top - popSize.height, width: popSize.width, height: popSize.height)
}

/// A digit takes this long to change, and lands exactly on its second: "0" on the start itself.
let popRoll = 0.12
/// The drop leaves the menu bar this long before the first digit's second.
let popEnter = 0.4

/// The digit on the drop at `t` seconds from the start, as it is rolling in or sitting there.
func popShown(t: Double, lead: Int) -> Int { popDigit(t: t + popRoll, lead: lead) }

private let popHold = 0.33          // "0" stands solid this long, then fades out in a few frames
private let popSplitAt = 0.38       // and the drop bursts
private let popRevealAt = [0.43, 0.51]   // Join first, then Join + notes: done about 0.65

/// Where the button(s) are, measured from the pop-up's top left: tile and caption together.
func popButtons(two: Bool) -> [CGRect] {
    let mid = popSize.width / 2
    return (two ? [mid - 33, mid + 33] : [mid]).map { CGRect(x: $0 - 27, y: 14, width: 54, height: 72) }
}

/// Which button is under the pointer.
func popHover(_ point: CGPoint, two: Bool) -> String? {
    zip(["join", "note"], popButtons(two: two)).first { $0.1.contains(point) }?.0
}

/// One drop, or two halves still joined: circles at `x1` and `x2` with the waist pulled in by
/// `dip` (0: a capsule, `r`: pinched through).
private func waisted(_ x1: CGFloat, _ x2: CGFloat, y: CGFloat, r: CGFloat, dip: CGFloat) -> Path {
    let mid = (x1 + x2) / 2, d = x2 - x1
    var path = Path()
    path.move(to: CGPoint(x: x1, y: y - r))
    path.addCurve(to: CGPoint(x: mid, y: y - r + dip), control1: CGPoint(x: x1 + d * 0.22, y: y - r),
                  control2: CGPoint(x: mid - d * 0.22, y: y - r + dip))
    path.addCurve(to: CGPoint(x: x2, y: y - r), control1: CGPoint(x: mid + d * 0.22, y: y - r + dip),
                  control2: CGPoint(x: x2 - d * 0.22, y: y - r))
    path.addArc(center: CGPoint(x: x2, y: y), radius: r, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
    path.addCurve(to: CGPoint(x: mid, y: y + r - dip), control1: CGPoint(x: x2 - d * 0.22, y: y + r),
                  control2: CGPoint(x: mid + d * 0.22, y: y + r - dip))
    path.addCurve(to: CGPoint(x: x1, y: y + r), control1: CGPoint(x: mid - d * 0.22, y: y + r - dip),
                  control2: CGPoint(x: x1 + d * 0.22, y: y + r))
    path.addArc(center: CGPoint(x: x1, y: y), radius: r, startAngle: .degrees(90), endAngle: .degrees(270), clockwise: false)
    path.closeSubpath()
    return path
}

struct PopScene: View {
    let service: Service?       // nil: no join link, so only the countdown
    let granola: Bool           // the second button: join and take the note
    let t: Double               // seconds since the start; negative before it
    let lead: Int
    let still: Bool             // Reduce Motion: fades only
    var closing = 0.0           // seconds since it was dismissed
    var state = PopState()
    var join: () -> Void = {}
    var joinWithNote: () -> Void = {}

    @Environment(\.colorScheme) private var scheme
    private var skin: Skin { scheme == .dark ? .dark : .light }
    private var surface: Color { Color(scheme == .dark ? RGBA(hex: 0x2A2F38) : RGBA.white) }
    private var coral: Color { Color(skin.fill(urgency: 1)) }

    private let centre = CGPoint(x: popSize.width / 2, y: 42)
    private let radius: CGFloat = 25

    private func spring(_ time: Double, _ response: Double, _ damping: Double) -> Double {
        time <= 0 ? 0 : time > 1.5 ? 1 : Spring(response: response, dampingRatio: damping).value(target: 1.0, time: time)
    }
    private func unit(_ x: Double) -> Double { min(max(x, 0), 1) }
    private func smooth(_ x: Double) -> Double { let u = unit(x); return u * u * (3 - 2 * u) }
    private func between(_ a: CGFloat, _ b: CGFloat, _ k: Double) -> CGFloat { a + (b - a) * k }

    var body: some View {
        let age = t + Double(lead) + popEnter
        let two = service != nil && granola
        let count = popShown(t: t, lead: lead)
        let since = t + popRoll + Double(count)     // since this digit started rolling in
        let settled = since - popRoll               // since it landed
        // Without a link there is nothing to press: the drop goes back up after "0".
        let leaving = service == nil ? max(closing, t - 0.6) : closing

        // Each tick squashes the drop and it rebounds, harder each time; before the next one it
        // draws itself up. So it is never quite still.
        let strength = count == 1 ? 0.16 : count == 2 ? 0.10 : count == 3 ? 0.06 : 0.045
        let wobble = still || count == 0 || settled < 0 ? 0 :
            strength * (exp(-3.4 * settled) * sin(2 * .pi * 2.4 * settled) / 0.72 - 0.45 * sin(.pi * unit((settled - 0.42) / 0.44)))
        // The halves fly a little past their places and spring back. Leaving runs it backwards.
        let sep = still || service == nil ? 0 : spring(t - popSplitAt, 0.2, 0.6) * (1 - smooth((leaving - 0.06) / 0.12))
        let rise = still ? 0 : unit((leaving - 0.16) / 0.18)

        let fall = still ? 1 : spring(age, 0.4, 0.6)
        let speed = still ? 0 : fall - spring(age - 1.0 / 60, 0.4, 0.6)
        let stretch = min(max(speed * 3.2, -0.22), 0.4) + 0.35 * sin(.pi * rise)
        let sx = 1 - stretch * 0.55 + wobble, sy = 1 + stretch - wobble * 0.85
        let y = still ? centre.y : between(between(-radius, centre.y, fall), -radius * 2, rise * rise)
        let size = radius * (still ? 1 : 0.45 + 0.55 * unit(age / 0.2))
        // What ties it to the menu bar: on the way out of it, and again on the way back.
        let tie = still ? 0 : max(1 - unit(age / 0.2), rise > 0 && rise < 0.8 ? sin(.pi * rise / 0.8) : 0)

        let rects = popButtons(two: two)
        let xs = rects.enumerated().map { i, rect in
            still ? rect.midX : between(centre.x, rect.midX, sep)
        }

        // How far each icon has been uncovered, and the coral that is left behind it.
        func peel(_ i: Int) -> Double {
            still ? unit((t - 0.45) / 0.18) : unit((t - popRevealAt[i]) / 0.1) * (1 - unit(leaving / 0.08))
        }
        func drained(_ i: Int) -> Double {
            still ? 0 : smooth((t - popRevealAt[i] - 0.05) / 0.1) * (1 - unit(leaving / 0.06))     // all back before they move
        }

        return ZStack {
            Canvas { context, _ in
                let paint = GraphicsContext.Shading.color(coral)
                func drop(_ x: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
                    Path(ellipseIn: CGRect(x: x - w, y: y - h, width: w * 2, height: h * 2))
                }
                if tie > 0 && y > 0 {
                    var neck = Path()
                    let half = size * 1.5 * tie, waist = size * 0.7 * tie
                    neck.move(to: CGPoint(x: centre.x - half, y: 0))
                    neck.addQuadCurve(to: CGPoint(x: centre.x - size * 0.8 * sx, y: y), control: CGPoint(x: centre.x - waist, y: y * 0.4))
                    neck.addLine(to: CGPoint(x: centre.x + size * 0.8 * sx, y: y))
                    neck.addQuadCurve(to: CGPoint(x: centre.x + half, y: 0), control: CGPoint(x: centre.x + waist, y: y * 0.4))
                    context.fill(neck, with: paint)
                }
                if still {
                    context.opacity = 1 - unit((t - 0.35) / 0.1)
                    if service == nil { context.opacity = 1 }
                    context.fill(drop(centre.x, size, size), with: paint)
                    return
                }
                if two {
                    let r = between(size, 22, unit(sep))
                    let d = xs[1] - xs[0]
                    let apart = unit(d / (2 * r + 14))
                    let dip = r * apart * apart
                    if d < 0.5 {
                        context.fill(drop(centre.x, size * sx, size * sy), with: paint)
                    } else if apart < 0.97 {
                        context.fill(waisted(xs[0], xs[1], y: y, r: r * min(sy, 1.05), dip: dip), with: paint)
                    } else {
                        for i in 0...1 { context.fill(drop(xs[i], r * (1 - drained(i)), r * (1 - drained(i))), with: paint) }
                    }
                } else {
                    // One button, or none: the one drop.
                    let left = service == nil ? 1 : 1 - drained(0)
                    context.fill(drop(centre.x, size * sx * left, size * sy * left), with: paint)
                }
            }
            .compositingGroup()
            .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.22), radius: 7, y: 3)
            .allowsHitTesting(false)

            if t < popSplitAt + 0.1 {
                digits(count, since: since)
                    .scaleEffect(x: sx, y: sy)
                    .position(x: centre.x, y: y)
                    .allowsHitTesting(false)
            }

            if let service, peel(0) > 0 || (!still && sep > 0.9) {
                button("join", joinLabel(service), "Join", rects[0], x: xs[0], y: y, peel: peel(0), at: popRevealAt[0],
                       leaving: leaving, action: join) { _ in
                    PopLogo(service: service, size: 40)
                }
                if two {
                    button("note", "\(joinLabel(service)) and start a Granola note", "+ notes", rects[1], x: xs[1], y: y,
                           peel: peel(1), at: popRevealAt[1], leaving: leaving, action: joinWithNote) { turn in
                        ZStack {
                            PopLogo(service: service, size: 40)
                            granolaBadge.rotationEffect(.degrees(turn)).offset(x: 14, y: 14)
                        }
                    }
                }
            }
        }
        .frame(width: popSize.width, height: popSize.height)
        .clipped()      // the drop comes out from under the menu bar, never over it
        .compositingGroup()     // fade it as one picture
        .opacity(age < 0 || (!still && rise >= 1) ? 0 : still ? unit(age / 0.25) * (1 - unit(leaving / 0.25)) : 1)
    }

    /// The old number sinks and is gone before the new one is half there. Nothing is ever cut
    /// by an edge. "0" fades away entirely before the drop splits.
    private func digits(_ count: Int, since: Double) -> some View {
        let p = count == lead ? 1 : unit(since / popRoll)
        let out = unit(p / 0.45), come = unit((p - 0.45) / 0.55)     // never both at once
        let away = service == nil ? 0 : unit((t - popHold) / 0.06)
        func glyph(_ n: Int, _ presence: Double, _ drop: CGFloat) -> some View {
            Text("\(n)").font(.system(size: 31, weight: .heavy).width(.compressed).monospacedDigit())
                .scaleEffect(still ? 1 : 0.55 + 0.45 * presence)
                .offset(y: still ? 0 : drop)
                .opacity(presence)
        }
        return ZStack {
            if p < 1 { glyph(count + 1, 1 - out, 9 * out) }
            glyph(count, come * (1 - away), -9 * (1 - come))
        }
        .foregroundStyle(Color(skin.onFill))
    }

    @ViewBuilder private var granolaBadge: some View {
        if let granolaIcon {
            Image(decorative: granolaIcon, scale: 1).resizable().frame(width: 26, height: 26)
                // Its tile is nearly black: a light edge keeps it apart from what is under it.
                .overlay(RoundedRectangle(cornerRadius: 5.5, style: .continuous)
                    .strokeBorder(.white.opacity(scheme == .dark ? 0.6 : 0.9), lineWidth: 1.25)
                    .padding(2))
        }
    }

    /// A tile and its caption. The coral opens from the middle to show the icon, which lands
    /// from a little large; a coral edge stays for a moment.
    private func button(_ key: String, _ label: String, _ caption: String, _ rect: CGRect, x: CGFloat, y: CGFloat,
                        peel: Double, at reveal: Double, leaving: Double, action: @escaping () -> Void,
                        @ViewBuilder logo: (Double) -> some View) -> some View {
        let hovered = state.hover == key, pressed = state.pressed == key
        let land = still ? 1 : spring(t - reveal, 0.22, 0.6)
        let scale = (still ? 1 : 1.15 - 0.15 * land) * (still ? 1 : pressed ? 0.86 : hovered ? 1.08 : 1)
        let turn = still ? 0 : 360 * (spring(t - reveal, 0.28, 0.85) - 1)
        let there = still ? peel : unit((t - reveal - 0.06) / 0.08) * (1 - unit(leaving / 0.06))    // caption and edge
        let edge = there * (1 - unit((t - 1.5) / 0.5))
        let icon = CGPoint(x: x, y: y)
        return ZStack {
            if hovered || pressed {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(pressed ? coral : surface)
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(coral, lineWidth: 2))
                    .frame(width: rect.width + 4, height: rect.height - 2)
                    .shadow(color: .black.opacity(0.25), radius: 5, y: 2)
                    .opacity(1 - unit(leaving / 0.06))
                    .position(x: x, y: rect.midY - 1)
                    .allowsHitTesting(false)
            }
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(coral, lineWidth: 2)
                .frame(width: 37, height: 37)
                .scaleEffect(scale)
                .opacity(edge)
                .position(icon)
                .allowsHitTesting(false)
            Button(action: action) {
                logo(turn)
                    .frame(width: 64, height: 64)
                    .mask(Circle().frame(width: 76 * peel, height: 76 * peel))
                    .scaleEffect(scale)
                    .opacity(still ? peel : peel > 0.12 ? 1 : 0)
                    .frame(width: 48, height: 48)
                    .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(hovered: hovered))
            .accessibilityLabel(label)
            .position(icon)
            Text(caption)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(pressed ? Color(skin.onFill) : Color(skin.text))
                .fixedSize()
                .padding(.horizontal, 6)
                .frame(height: 16)
                .background(Capsule().fill(hovered || pressed ? Color.clear : surface))
                .opacity(there)
                .position(x: x, y: y + 32)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
    }
}

/// The meeting app's own logo. Google Meet has no Mac app to take an icon from, so its camera is drawn.
private struct PopLogo: View {
    let service: Service
    let size: CGFloat

    var body: some View {
        if service == .meet {
            Canvas { c, s in
                let u = s.width / 24
                func shape(_ points: [(CGFloat, CGFloat)], _ hex: UInt32) {
                    var p = Path()
                    p.addLines(points.map { CGPoint(x: $0.0 * u, y: $0.1 * u) })
                    p.closeSubpath()
                    c.fill(p, with: .color(Color(RGBA(hex: hex))))
                }
                shape([(1, 9), (7, 4), (7, 9)], 0xEA4335)
                shape([(1, 9), (7, 9), (7, 15), (1, 15)], 0x2684FC)
                shape([(1, 15), (7, 15), (7, 20), (2.5, 20), (1, 18.5)], 0x0066DA)
                shape([(7, 4), (15.5, 4), (17, 5.5), (17, 9), (13, 12), (13, 9), (7, 9)], 0xFFBA00)
                shape([(7, 15), (13, 15), (13, 12), (17, 15), (17, 18.5), (15.5, 20), (7, 20)], 0x00AC47)
                shape([(13, 12), (17, 8.7), (22, 4.8), (23, 5.4), (23, 18.6), (22, 19.2), (17, 15.3)], 0x00832D)
            }
            .frame(width: size * 0.8, height: size * 0.8)
            .frame(width: size, height: size)
        } else {
            ServiceIcon(service: service, size: size)
        }
    }
}

// MARK: - The window

/// Never key: whatever you are typing in stays where it was.
private final class PopPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// A click and the pointer count even though this is never the front window.
final class PopHost<V: View>: NSHostingView<V> {
    var pointer: (CGPoint?) -> Void = { _ in }    // from the top left
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self && $0.userInfo != nil }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
                                       owner: self, userInfo: ["pointer": true]))
    }
    private func track(_ event: NSEvent) {
        pointer(CGPoint(x: event.locationInWindow.x, y: bounds.height - event.locationInWindow.y))
    }
    override func mouseEntered(with event: NSEvent) { super.mouseEntered(with: event); track(event) }
    override func mouseMoved(with event: NSEvent) { super.mouseMoved(with: event); track(event) }
    override func mouseExited(with event: NSEvent) { super.mouseExited(with: event); pointer(nil) }
}

private struct PopLive: View {
    let meeting: Meeting
    let granola: Bool
    let lead: Int
    let state: PopState
    let join: () -> Void
    let joinWithNote: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Paused once everything has landed, so a pop-up left on screen costs nothing.
        TimelineView(.animation(paused: state.settled && state.closedAt == nil)) { time in
            let _ = state.frames += 1
            PopScene(service: meeting.link?.service, granola: granola,
                     t: state.settled ? max(5, time.date.timeIntervalSince(meeting.start))
                                      : time.date.timeIntervalSince(meeting.start),
                     lead: lead, still: reduceMotion,
                     closing: state.closedAt.map { max(0, time.date.timeIntervalSince($0)) } ?? 0,
                     state: state, join: join, joinWithNote: joinWithNote)
        }
    }
}

/// Owns the one timer and the window. Main thread only. Nothing runs between meetings but a
/// single sleeping timer aimed at the next start.
final class CountdownPop {
    private let model: AppModel
    private let anchor: () -> NSWindow?
    private(set) var panel: NSPanel?
    var pressed: String? { state.pressed }
    var frames: Int { state.frames }
    /// How long after the start Escape stays ours. The buttons stay up longer; the key should not.
    var escapeHold = 10.0
    /// What a press does. Tests replace it, so they never join anything.
    lazy var act: (Meeting, _ note: Bool) -> Void = { [model] meeting, note in
        if note { model.joinWithGranola(meeting) } else { model.openMeeting(meeting) }
    }
    private(set) var meeting: Meeting?
    private(set) var armed: Date?           // the start the timer is aimed at
    private var dry = false
    private var counted: Set<Date> = []     // starts already counted: one pop-up per minute
    private var timer: DispatchSourceTimer?
    private var timerFor: String?
    private var state = PopState()
    private var ending: DispatchWorkItem?
    private var settling: DispatchWorkItem?
    private var releasing: DispatchWorkItem?
    private(set) var monitors: [Any] = []
    private(set) var activation: NSObjectProtocol?
    private var escape: EventHotKeyRef?
    private var escapeHandler: EventHandlerRef?
    private var awake: NSObjectProtocol?

    init(model: AppModel, anchor: @escaping () -> NSWindow?) {
        self.model = model
        self.anchor = anchor
    }

    /// Called after every calendar or settings change: aim the timer at the next start.
    func schedule(now: Date = Date()) {
        if !dry, let current = meeting,
           !model.prefs.popUp || !model.meetings.contains(where: { $0.id == current.id && $0.answer != .declined }) {
            close()
        }
        let lead = model.prefs.popSeconds
        let next = model.prefs.popUp ? popTarget(model.meetings, now: now, counted: counted) : nil
        let key = next.map { "\($0.id)|\(lead)|\($0.link?.web.absoluteString ?? "")" }
        guard key != timerFor else { return }
        timer?.cancel()
        (timer, timerFor, armed) = (nil, key, next?.start)
        guard let next else { return }
        // Strict, so App Nap can't hold it back; early, so the window is up before the first digit.
        let source = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        let wait = max(0, next.start.timeIntervalSince(now) - Double(lead) - popEnter - 0.4)
        source.schedule(wallDeadline: .now() + wait, leeway: .milliseconds(20))
        source.setEventHandler { [weak self] in
            guard let self else { return }
            // A clock change or a long sleep: don't pop up for a start that is long gone.
            if next.start.timeIntervalSinceNow > -1 {
                show(next, lead: lead, granola: model.offersGranola, dry: false)
            }
            schedule()
        }
        source.resume()
        timer = source
    }

    /// After sleep, a clock change or a time zone change: throw the old timer away and aim again.
    func replan() {
        timer?.cancel()
        (timer, timerFor, armed) = (nil, nil, nil)
        schedule()
    }

    /// --pop-dry-run: a made-up meeting six seconds from now. Its buttons only close it.
    func rehearse() {
        let meeting = Demo.meeting("Pop-up dry run \(UUID())", Date().addingTimeInterval(6), 30, nil, Demo.zoom)
        show(meeting, lead: model.prefs.popSeconds, granola: model.offersGranola, dry: true)
    }

    /// Joined from the panel or the pop-up. Already in a little early: no countdown for it.
    func joined(_ other: Meeting) {
        if meeting?.id == other.id { close() }
        let wait = other.start.timeIntervalSinceNow
        if wait > 0 && wait <= 600 {
            counted.insert(other.start)
            schedule()
        }
    }

    /// A display was plugged in or out, or rearranged.
    func place() {
        guard let panel, let item = anchor(), let screen = item.screen ?? NSScreen.main else { return }
        panel.setFrame(popFrame(item: item.frame, screen: screen.frame, visible: screen.visibleFrame), display: true)
    }

    func show(_ meeting: Meeting, lead: Int, granola: Bool, dry: Bool) {
        close(animated: false)
        if !dry { counted.insert(meeting.start) }
        // The open panel already shows the join buttons, and the pop-up would cover its top.
        guard anchor() != nil, dry || !model.isOpen else { return }
        (self.meeting, self.dry, state) = (meeting, dry, PopState())

        let panel = PopPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        let host = PopHost(rootView: PopLive(
            meeting: meeting, granola: granola, lead: lead, state: state,
            join: { [weak self] in self?.press(note: false) },
            joinWithNote: { [weak self] in self?.press(note: true) }))
        let two = granola && meeting.link != nil
        host.pointer = { [state] point in
            let key = point.flatMap { popHover($0, two: two) }
            if state.hover != key { state.hover = key }
        }
        panel.contentView = host
        self.panel = panel
        place()
        panel.orderFrontRegardless()

        awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                      reason: "Meeting countdown")
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        monitors = [
            NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in self?.close() },
            NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
                if event.window !== self?.panel { self?.close() }
                return event
            },
        ].compactMap { $0 }
        watchEscape()
        if !dry, meeting.link != nil { watchJoin() }

        let left = meeting.start.timeIntervalSinceNow
        let settle = DispatchWorkItem { [state] in state.settled = true }
        settling = settle
        let work = DispatchWorkItem { [weak self] in self?.close() }
        ending = work
        let release = DispatchWorkItem { [weak self] in self?.releaseEscape() }
        releasing = release
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + left + escapeHold, execute: release)
        if meeting.link != nil { DispatchQueue.main.asyncAfter(deadline: .now() + left + 2.4, execute: settle) }
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + left + popEnd(hasLink: meeting.link != nil), execute: work)
    }

    /// The button stays down for a moment, so a click never looks like the pop-up timing out.
    func press(note: Bool) {
        guard let meeting, state.pressed == nil else { return }
        state.pressed = note ? "note" : "join"
        let dry = dry
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { [self] in
            // As the calendar has it now: the link may have been changed while the pop-up was up.
            if dry { NSLog("Pop-up dry run: pressed %@", note ? "Join + Granola" : "Join") }
            else { act(model.meetings.first { $0.id == meeting.id } ?? meeting, note) }
            if self.meeting?.id == meeting.id { close() }
        }
    }

    /// Escape without taking the keyboard or asking for Accessibility: a hot key that exists only
    /// while the pop-up is up.
    private func watchEscape() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            let pop = Unmanaged<CountdownPop>.fromOpaque(context!).takeUnretainedValue()
            DispatchQueue.main.async { pop.close() }
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &escapeHandler)
        RegisterEventHotKey(UInt32(kVK_Escape), 0, EventHotKeyID(signature: 0x5449434B, id: 1),
                            GetApplicationEventTarget(), 0, &escape)
    }

    private func releaseEscape() {
        if let escape { UnregisterEventHotKey(escape) }
        if let escapeHandler { RemoveEventHandler(escapeHandler) }
        (escape, escapeHandler) = (nil, nil)
    }

    private func watchJoin() {
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let id = app?.bundleIdentifier { self?.activated(id) }
        }
    }

    /// The meeting app coming to the front means you are already on your way in. During the count
    /// that is remembered and the pop-up goes at zero. (Only a change counts: Zoom already in front
    /// from the call before says nothing about this one.)
    func activated(_ bundleID: String) {
        let apps: [Service: [String]] = [.zoom: ["us.zoom.xos"], .teams: ["com.microsoft.teams2", "com.microsoft.teams"]]
        guard let meeting, !dry, let service = meeting.link?.service, apps[service]?.contains(bundleID) == true else { return }
        let wait = meeting.start.timeIntervalSinceNow
        guard wait > 0 else { return close() }
        ending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.close() }
        ending = work
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + wait, execute: work)
    }

    func close(animated: Bool = true) {
        guard let panel, meeting != nil else { return }
        ending?.cancel()
        settling?.cancel()
        releasing?.cancel()
        releaseEscape()
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        (activation, awake) = (nil, nil)
        (self.panel, meeting) = (nil, nil)
        func remove() {
            panel.orderOut(nil)
            panel.contentView = nil
        }
        guard animated else { return remove() }
        state.closedAt = Date()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.34, execute: remove)
    }
}
