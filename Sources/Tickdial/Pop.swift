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
    var settled = false     // nothing moves any more: stop drawing frames
    var closedAt: Date?
}

/// Just under the menu bar item, on its screen, even when the menu bar is tucked away.
func popFrame(item: CGRect, screen: CGRect, visible: CGRect) -> CGRect {
    let top = min(item.minY, visible.maxY) - 1
    let x = min(max(item.midX - popSize.width / 2, screen.minX), screen.maxX - popSize.width)
    return CGRect(x: x, y: top - popSize.height, width: popSize.width, height: popSize.height)
}

/// "0" lands this long before the start, so the buttons are already there when it begins.
let popEarly = 0.6
private let popSplitAt = -0.3

/// The liquid between two equal drops: it hugs both circles and pinches in the middle, thinner
/// the further apart they are, until it snaps. (The usual metaball construction.)
private func liquidNeck(from x1: CGFloat, to x2: CGFloat, y: CGFloat, radius r: CGFloat) -> Path? {
    let d = x2 - x1, reach = r * 3.5
    guard r > 1, d > 1, d < reach else { return nil }
    let overlap = d < 2 * r ? acos(d / (2 * r)) : 0
    let thin = min(max((d - 2 * r) / (reach - 2 * r), 0), 1)
    let a = overlap + (.pi / 2 - overlap) * (0.62 - 0.34 * thin)
    func at(_ x: CGFloat, _ angle: CGFloat) -> CGPoint { CGPoint(x: x + r * cos(angle), y: y + r * sin(angle)) }
    let p = [at(x1, -a), at(x2, a - .pi), at(x2, .pi - a), at(x1, a)]
    // Handles run along each circle's tangent, so there is no corner where they meet.
    let h = r * min(1.2 + 0.9 * thin, hypot(p[1].x - p[0].x, p[1].y - p[0].y) / r * 0.62) * min(1, d / r)
    func handle(_ q: CGPoint, _ angle: CGFloat) -> CGPoint { CGPoint(x: q.x + h * cos(angle), y: q.y + h * sin(angle)) }
    var path = Path()
    path.move(to: p[0])
    path.addCurve(to: p[1], control1: handle(p[0], .pi / 2 - a), control2: handle(p[1], .pi / 2 + a))
    path.addLine(to: p[2])
    path.addCurve(to: p[3], control1: handle(p[2], -.pi / 2 - a), control2: handle(p[3], a - .pi / 2))
    path.closeSubpath()
    return path
}

/// Where the button(s) sit, measured from the pop-up's top left. One: the meeting app's icon in
/// the middle. Two: that icon, then a capsule with it and Granola's.
func popButtons(two: Bool) -> [CGRect] {
    let y: CGFloat = 20, mid = popSize.width / 2
    return two ? [CGRect(x: mid - 69, y: y, width: 44, height: 44), CGRect(x: mid - 15, y: y, width: 84, height: 44)]
               : [CGRect(x: mid - 22, y: y, width: 44, height: 44)]
}

/// Which button is under the pointer.
func popHover(_ point: CGPoint, two: Bool) -> String? {
    zip(["join", "note"], popButtons(two: two)).first { $0.1.contains(point) }?.0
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

    private let centre = CGPoint(x: popSize.width / 2, y: 42)
    private let radius: CGFloat = 25

    private func spring(_ time: Double, _ response: Double, _ damping: Double) -> Double {
        time <= 0 ? 0 : time > 1.5 ? 1 : Spring(response: response, dampingRatio: damping).value(target: 1.0, time: time)
    }
    private func unit(_ x: Double) -> Double { min(max(x, 0), 1) }
    private func smooth(_ x: Double) -> Double { let u = unit(x); return u * u * (3 - 2 * u) }
    private func between(_ a: CGFloat, _ b: CGFloat, _ k: Double) -> CGFloat { a + (b - a) * k }

    var body: some View {
        let age = t + Double(lead) + popEarly
        let morph = service == nil ? 0 : t - popSplitAt
        let two = service != nil && granola
        // Without a link there is nothing to press: the drop goes back up right after "0".
        let leaving = service == nil ? max(closing, t - 0.6) : closing

        // First the drop parts in two (sep), then each part opens into its button (open),
        // overshooting once. Leaving runs it backwards.
        let sep = still ? (morph > 0 ? 1 : 0) : spring(morph, 0.3, 0.74) * (1 - smooth((leaving - 0.04) / 0.12))
        let open = still ? sep : spring(morph - 0.07, 0.3, 0.66) * (1 - smooth(leaving / 0.1))
        let rise = still ? 0 : unit((leaving - 0.14) / 0.2)

        // The drop: falls and overshoots, stretched by its own speed, squashes as each second lands.
        let fall = still ? 1 : spring(age, 0.4, 0.6)
        let speed = still ? 0 : fall - spring(age - 1.0 / 60, 0.4, 0.6)
        let count = popDigit(t: t + popEarly, lead: lead)
        let since = count > 0 ? Double(count) + t + popEarly : t + popEarly
        let beat = still || count == lead || since > 0.15 || morph > 0 ? 0 : sin(.pi * since / 0.15) * 0.14
        let stretch = min(max(speed * 3.2, -0.22), 0.4) + 0.35 * sin(.pi * rise)
        let sx = 1 - stretch * 0.55 + beat, sy = 1 + stretch - beat * 0.55
        let y = still ? centre.y : between(between(-radius, centre.y, fall), -radius * 2, rise * rise)
        let size = radius * (still ? 1 : 0.45 + 0.55 * unit(age / 0.2))
        // What ties it to the menu bar: on the way out of it, and again on the way back.
        let tie = still ? 0 : max(1 - unit(age / 0.2), rise > 0 && rise < 0.8 ? sin(.pi * rise / 0.8) : 0)

        let rects = popButtons(two: two)
        let xs = rects.map { between(centre.x, $0.midX, sep) }
        let part = two ? between(size, 19, unit(sep)) : size   // each half's radius

        return ZStack {
            Canvas { context, _ in
                let coral = GraphicsContext.Shading.color(Color(skin.fill(urgency: 1)))
                let surface = GraphicsContext.Shading.color(Color(scheme == .dark ? RGBA(hex: 0x2A2F38) : RGBA.white))
                func blob(_ x: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
                    Path(roundedRect: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h),
                         cornerRadius: min(w, h) / 2, style: .circular)
                }
                if tie > 0 && y > 0 {
                    var neck = Path()
                    let half = size * 1.5 * tie, waist = size * 0.7 * tie
                    neck.move(to: CGPoint(x: centre.x - half, y: 0))
                    neck.addQuadCurve(to: CGPoint(x: centre.x - size * 0.8 * sx, y: y), control: CGPoint(x: centre.x - waist, y: y * 0.4))
                    neck.addLine(to: CGPoint(x: centre.x + size * 0.8 * sx, y: y))
                    neck.addQuadCurve(to: CGPoint(x: centre.x + half, y: 0), control: CGPoint(x: centre.x + waist, y: y * 0.4))
                    context.fill(neck, with: coral)
                }
                if still {          // the drop fades out where it is, the capsule fades in where it will be
                    context.opacity = 1 - unit(morph / 0.2)
                    context.fill(blob(centre.x, size * 2, size * 2), with: coral)
                    guard two && morph > 0 else { return }
                    context.opacity = unit(morph / 0.2)
                    context.fill(blob(rects[1].midX, rects[1].width, rects[1].height), with: surface)
                    context.stroke(blob(rects[1].midX, rects[1].width - 1, rects[1].height - 1),
                                   with: .color(Color(skin.text.opacity(0.14))), lineWidth: 1)
                    return
                }
                guard two else {
                    // One button: the drop shrinks away behind the icon as that grows out of it.
                    let solo = service == nil ? 1 : max(0, 1 - open)
                    context.fill(blob(xs[0], size * 2 * sx * solo, size * 2 * sy * solo), with: coral)
                    return
                }
                if sep < 0.02 {     // still one drop
                    context.fill(blob(centre.x, size * 2 * sx, size * 2 * sy), with: coral)
                    return
                }
                if open < 0.05, let neck = liquidNeck(from: xs[0], to: xs[1], y: y, radius: part) {
                    context.fill(neck, with: coral)
                }
                let solo = 1 - unit((open - 0.05) / 0.95)     // whole while the neck holds it
                context.fill(blob(xs[0], part * 2 * solo, part * 2 * solo), with: coral)
                // The other half stretches into the capsule, which fills it from the middle out.
                let w = between(part * 2, rects[1].width, open), h = between(part * 2, rects[1].height, open)
                context.fill(blob(xs[1], w, h), with: coral)
                let wiped = unit((open - 0.3) / 0.6)
                if wiped > 0 {
                    context.fill(blob(xs[1], w * wiped, h * wiped), with: surface)
                    context.stroke(blob(xs[1], w * wiped - 1, h * wiped - 1),
                                   with: .color(Color(skin.text.opacity(0.14))), lineWidth: 1)
                }
            }
            .compositingGroup()
            .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.22), radius: 7, y: 3)
            .allowsHitTesting(false)

            if morph < 0.12 {
                digits(count, since: since)
                    .scaleEffect(x: sx, y: sy)
                    .position(x: centre.x, y: y)
                    .allowsHitTesting(false)
            }

            if let service, morph > 0 {
                button("join", joinLabel(service), "Join", at: xs[0], rects[0], open: open, y: y, morph: morph, action: join) {
                    PopLogo(service: service, size: 40)
                }
                if two {
                    button("note", "\(joinLabel(service)) and start a Granola note", "Join + notes",
                           at: xs[1], rects[1], open: open, y: y, morph: morph, action: joinWithNote) {
                        HStack(spacing: 2) {
                            PopLogo(service: service, size: 36)
                            granolaLogo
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

    /// The old number leaves through the bottom of the window before the new one is half in. At
    /// the split the "0" leaves the same way.
    private func digits(_ count: Int, since: Double) -> some View {
        let p = count == lead ? 1 : unit(since / 0.16)
        let out = smooth(p / 0.45), come = smooth((p - 0.15) / 0.7)
        let away = smooth((t - popSplitAt) / 0.1)
        let h: CGFloat = 30
        func glyph(_ n: Int) -> some View {
            Text("\(n)").font(.system(size: 31, weight: .heavy).width(.compressed).monospacedDigit())
        }
        return ZStack {
            if p < 1 {
                glyph(count + 1).offset(y: still ? 0 : h * out).opacity(still ? 1 - unit(p * 2) : out < 1 ? 1 : 0)
            }
            glyph(count)
                .offset(y: still ? 0 : -h * (1 - come) + (service == nil ? 0 : h * away))
                .opacity(still ? unit(p * 2 - 1) * (service == nil ? 1 : 1 - unit((t - popSplitAt) / 0.2)) : 1)
        }
        .foregroundStyle(Color(skin.onFill))
        .frame(width: 40, height: 32)
        .clipped()
    }

    @ViewBuilder private var granolaLogo: some View {
        if let granolaIcon {
            Image(decorative: granolaIcon, scale: 1).resizable().frame(width: 36, height: 36)
                // Its tile is nearly black: a light edge keeps it apart from a dark ground.
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(.white.opacity(scheme == .dark ? 0.35 : 0), lineWidth: 1)
                    .padding(3.5))
        }
    }

    private func button(_ key: String, _ label: String, _ short: String, at x: CGFloat, _ rect: CGRect,
                        open: Double, y: CGFloat, morph: Double, action: @escaping () -> Void,
                        @ViewBuilder logo: () -> some View) -> some View {
        let hovered = state.hover == key
        let grown: CGFloat = hovered && !still ? 1.1 : 1
        return ZStack {
            Button(action: action) {
                logo()
                    .scaleEffect(still ? 1 : max(0, open))
                    .frame(width: rect.width, height: rect.height)
                    .contentShape(Capsule(style: .circular))
            }
            .buttonStyle(PressStyle(hovered: hovered))
            .scaleEffect(grown)
            .opacity(still ? unit(morph / 0.2) : open > 0.12 ? 1 : 0)
            .accessibilityLabel(label)
            .position(x: x, y: y)
            if hovered {
                Text(short)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(skin.text))
                    .fixedSize()
                    .padding(.horizontal, 8)
                    .frame(height: 18)
                    .background(Capsule().fill(Color(scheme == .dark ? RGBA(hex: 0x2A2F38) : RGBA.white)))
                    .overlay(Capsule().strokeBorder(Color(skin.hairline), lineWidth: 1))
                    .position(x: x, y: y + rect.height / 2 + 15)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
            }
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
            PopScene(service: meeting.link?.service, granola: granola,
                     t: state.settled ? max(3, time.date.timeIntervalSince(meeting.start))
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
    private(set) var meeting: Meeting?
    private(set) var armed: Date?           // the start the timer is aimed at
    private var dry = false
    private var counted: Set<Date> = []     // starts already counted: one pop-up per minute
    private var timer: DispatchSourceTimer?
    private var timerFor: String?
    private var state = PopState()
    private var ending: DispatchWorkItem?
    private var settling: DispatchWorkItem?
    private var monitors: [Any] = []
    private var activation: NSObjectProtocol?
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
        let wait = max(0, next.start.timeIntervalSince(now) - Double(lead) - popEarly - 0.4)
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
        guard anchor() != nil else { return }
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
        if !dry, let service = meeting.link?.service { watchJoin(service, from: meeting.start) }

        let left = meeting.start.timeIntervalSinceNow
        let settle = DispatchWorkItem { [state] in state.settled = true }
        settling = settle
        let work = DispatchWorkItem { [weak self] in self?.close() }
        ending = work
        if meeting.link != nil { DispatchQueue.main.asyncAfter(deadline: .now() + left + 2, execute: settle) }
        DispatchQueue.main.asyncAfter(wallDeadline: .now() + left + popEnd(hasLink: meeting.link != nil), execute: work)
    }

    private func press(note: Bool) {
        guard let meeting else { return }
        if dry { NSLog("Pop-up dry run: pressed %@", note ? "Join + Granola" : "Join") }
        else if note { model.joinWithGranola(meeting) }
        else { model.openMeeting(meeting) }
        close()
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

    /// The meeting app coming to the front means you are already on your way in.
    private func watchJoin(_ service: Service, from start: Date) {
        let apps: [Service: [String]] = [.zoom: ["us.zoom.xos"], .teams: ["com.microsoft.teams2", "com.microsoft.teams"]]
        guard let mine = apps[service] else { return }
        activation = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            if let id = app?.bundleIdentifier, mine.contains(id), Date() >= start { self?.close() }
        }
    }

    func close(animated: Bool = true) {
        guard let panel, meeting != nil else { return }
        ending?.cancel()
        settling?.cancel()
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if let activation { NSWorkspace.shared.notificationCenter.removeObserver(activation) }
        if let escape { UnregisterEventHotKey(escape) }
        if let escapeHandler { RemoveEventHandler(escapeHandler) }
        if let awake { ProcessInfo.processInfo.endActivity(awake) }
        (activation, escape, escapeHandler, awake) = (nil, nil, nil, nil)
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
