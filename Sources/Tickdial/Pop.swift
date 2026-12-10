// The countdown pop-up: a drop that falls out of the menu bar, counts 3, 2, 1, 0 and splits
// into the join buttons. Like the panel, it is a pure function of time, so the video renderer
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
    private let morphAt = 0.5   // "0" and its pulse get this long

    private func spring(_ time: Double, _ response: Double, _ damping: Double) -> Double {
        time <= 0 ? 0 : time > 3 ? 1 : Spring(response: response, dampingRatio: damping).value(target: 1.0, time: time)
    }
    private func unit(_ x: Double) -> Double { min(max(x, 0), 1) }

    var body: some View {
        let age = t + Double(lead)
        let morph = service == nil ? 0 : t - morphAt
        let two = service != nil && granola
        // 0 → 1: one drop becomes the button(s). With Reduce Motion nothing travels.
        let split = still ? (morph > 0 ? 1 : 0) : spring(morph, 0.42, 0.66)
        let turned = unit(morph / (still ? 0.25 : 0.2))
        let surface = scheme == .dark ? RGBA(hex: 0x23272F) : RGBA.white
        let hot = skin.fill(urgency: 1)
        let ink = mix(hot, surface, turned)
        let alone = service == nil ? 1 - unit((t - 0.7) / 0.4) : 1
        let appear = unit(age / (still ? 0.25 : 0.06))
        let gone = unit(closing / 0.2)

        // The drop: falls and overshoots, stretched by its own speed, beats on each second.
        let fall = still ? 1 : spring(age, 0.4, 0.6)
        let speed = still ? 0 : fall - spring(age - 1.0 / 60, 0.4, 0.6)
        let count = popDigit(t: t, lead: lead)
        let since = t < 0 ? Double(count) + t : t
        let beat = still || count == lead || since > 0.3 ? 0 : sin(.pi * since / 0.3) * 0.13
        let pulse = still || t < 0 || t > 0.36 ? 0 : sin(.pi * t / 0.36) * 0.3
        let stretch = min(max(speed * 3.2, -0.22), 0.4)
        let sx = (1 - stretch * 0.55 + beat) * (1 + pulse), sy = (1 + stretch - beat * 0.55) * (1 + pulse)
        let y = still ? centre.y : -radius + (centre.y + radius) * fall
        let size = radius * (still ? 1 : 0.45 + 0.55 * unit(age / 0.2))
        let neck = still ? 0 : 1 - unit(age / 0.2)   // what still ties it to the menu bar

        let spread: CGFloat = two ? 31 * split : 0
        let disc = size + (24 - radius) * unit(split)
        let centres = two ? [centre.x - spread, centre.x + spread] : [centre.x]

        return ZStack {
            Canvas { context, _ in
                let colour = GraphicsContext.Shading.color(Color(ink))
                func ellipse(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> Path {
                    Path(ellipseIn: CGRect(x: x - w, y: y - h, width: w * 2, height: h * 2))
                }
                if neck > 0 {
                    var tie = Path()
                    let half = size * 1.5 * neck, waist = size * 0.7 * neck
                    tie.move(to: CGPoint(x: centre.x - half, y: 0))
                    tie.addQuadCurve(to: CGPoint(x: centre.x - size * 0.8 * sx, y: y), control: CGPoint(x: centre.x - waist, y: y * 0.4))
                    tie.addLine(to: CGPoint(x: centre.x + size * 0.8 * sx, y: y))
                    tie.addQuadCurve(to: CGPoint(x: centre.x + half, y: 0), control: CGPoint(x: centre.x + waist, y: y * 0.4))
                    context.fill(tie, with: colour)
                }
                // The thread between the two halves thins out and snaps.
                if two && !still && split > 0 && split < 0.8 {
                    let thread = disc * 0.95 * (1 - split / 0.8)
                    var bridge = Path()
                    bridge.move(to: CGPoint(x: centres[0], y: y - disc * 0.9))
                    bridge.addQuadCurve(to: CGPoint(x: centres[1], y: y - disc * 0.9), control: CGPoint(x: centre.x, y: y + disc * 0.9 - thread * 2))
                    bridge.addLine(to: CGPoint(x: centres[1], y: y + disc * 0.9))
                    bridge.addQuadCurve(to: CGPoint(x: centres[0], y: y + disc * 0.9), control: CGPoint(x: centre.x, y: y - disc * 0.9 + thread * 2))
                    context.fill(bridge, with: colour)
                }
                for x in centres { context.fill(ellipse(x, y, disc * sx, disc * sy), with: colour) }
            }
            .compositingGroup()
            .shadow(color: .black.opacity(scheme == .dark ? 0.5 : 0.22), radius: 7, y: 3)
            .allowsHitTesting(false)

            // The pulse at zero.
            if !still && t >= 0 && t < 0.5 {
                let out = 1 - pow(1 - t / 0.5, 3)
                Circle()
                    .stroke(Color(hot.opacity(1 - t / 0.5)), lineWidth: 5 * (1 - t / 0.5) + 0.5)
                    .frame(width: 2 * (radius + 15 * out), height: 2 * (radius + 15 * out))
                    .position(centre)
                    .allowsHitTesting(false)
            }

            if turned < 1 {
                RollingText(
                    text: "\(count)", previous: "\(count + 1)",
                    progress: count == lead ? 1 : spring(since, 0.28, 0.82), still: still, travel: 24,
                    digit: .system(size: 31, weight: .heavy).width(.compressed).monospacedDigit(),
                    unit: .system(size: 31, weight: .heavy))
                    .foregroundStyle(Color(skin.onFill))
                    .frame(width: 40, height: 38)
                    .clipped()
                    .scaleEffect(x: sx, y: sy)
                    .position(x: centre.x, y: y)
                    .opacity(1 - unit(morph / 0.12))
                    .allowsHitTesting(false)
            }

            if let service, morph > 0 {
                button("join", joinLabel(service), at: centres[0], morph: morph, delay: 0.08, action: join) {
                    PopLogo(service: service, size: 33)
                }
                if two {
                    button("note", "\(joinLabel(service)) and start a Granola note", at: centres[1],
                           morph: morph, delay: 0.15, action: joinWithNote) {
                        ZStack {
                            PopLogo(service: service, size: 27).offset(x: -5, y: -5)
                            granolaLogo.padding(1.5)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color(surface)))
                                .offset(x: 6, y: 6)
                        }
                    }
                }
            }
        }
        .frame(width: popSize.width, height: popSize.height)
        .clipped()      // the drop comes out from under the menu bar, never over it
        .opacity(age < 0 ? 0 : appear * alone * (1 - gone))
        .offset(y: still ? 0 : -14 * gone)
    }

    @ViewBuilder private var granolaLogo: some View {
        if let granolaIcon {
            Image(decorative: granolaIcon, scale: 1).resizable().frame(width: 19, height: 19)
        }
    }

    private func button(_ key: String, _ label: String, at x: CGFloat, morph: Double, delay: Double,
                        action: @escaping () -> Void, @ViewBuilder logo: () -> some View) -> some View {
        let land = still ? unit(morph / 0.25) : spring(morph - delay, 0.36, 0.55)
        return Button(action: action) {
            logo()
                .scaleEffect(still ? 1 : 0.2 + 0.8 * land)
                .rotationEffect(.degrees(still ? 0 : -35 * (1 - land)))
                .opacity(unit(land * 1.6))
                .frame(width: 48, height: 48)
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle(hovered: state.hover == key))
        .scaleEffect(state.hover == key && !still ? 1.12 : 1)
        .onHover { state.hover = $0 ? key : nil }
        .accessibilityLabel(label)
        .help(label)
        .position(x: x, y: centre.y)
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

/// A click on a button counts even though this is never the front window.
private final class FirstClickHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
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
        let wait = max(0, next.start.timeIntervalSince(now) - Double(lead) - 0.4)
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
        panel.contentView = FirstClickHost(rootView: PopLive(
            meeting: meeting, granola: granola, lead: lead, state: state,
            join: { [weak self] in self?.press(note: false) },
            joinWithNote: { [weak self] in self?.press(note: true) }))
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: remove)
    }
}
