// The countdown pop-up's rules, then the real controller and window under a stand-in menu bar item.
// The meetings are made up and nothing is pressed, so nothing is joined.
import AppKit
import Carbon.HIToolbox
import SwiftUI
import Testing
@testable import Tickdial

private let noon = Demo.date(9, 12)
private let popHoldTested = 0.35     // "0" stands at least this long
private func call(_ title: String, _ start: Date, link: MeetingLink? = Demo.zoom, answer: Answer? = .accepted) -> Meeting {
    Demo.meeting(title, start, 30, answer, link)
}

@Test func backToBackAndSameMinuteMeetingsGetOnePopUpEach() {
    let first = call("A", Demo.date(9, 11, 30)), second = call("B", noon)
    // The first one ends as the second starts: the second is still counted.
    #expect(popTarget([first, second], now: Demo.date(9, 11, 59), counted: [first.start])?.id == second.id)
    // Two in the same minute: the one with a link, and only once.
    let lunch = call("Lunch", noon, link: nil)
    #expect(popTarget([lunch, second], now: Demo.date(9, 11, 59), counted: [])?.id == second.id)
    #expect(popTarget([lunch, second], now: Demo.date(9, 11, 59), counted: [noon]) == nil)
}

@Test func noPopUpForAStartThatPassedDuringSleepOrForAnInviteYouDeclined() {
    #expect(popTarget([call("A", noon)], now: noon.addingTimeInterval(0.1), counted: []) == nil)
    #expect(popTarget([call("A", noon)], now: noon.addingTimeInterval(3600), counted: []) == nil)
    #expect(popTarget([call("A", noon, answer: .declined)], now: Demo.date(9, 11), counted: []) == nil)
}

@Test func thePopUpSitsUnderTheItemOnItsOwnScreen() {
    let main = CGRect(x: 0, y: 0, width: 1470, height: 956)
    // A second display to the left of the main one, with its own menu bar.
    let side = CGRect(x: -1920, y: 100, width: 1920, height: 1080)
    let item = CGRect(x: -300, y: 1156, width: 150, height: 24)
    let frame = popFrame(item: item, screen: side, visible: CGRect(x: -1920, y: 100, width: 1920, height: 1056))
    #expect(side.contains(frame) && frame.midX == item.midX && frame.maxY < item.minY)
    // Hard against the right edge it stays on the screen.
    let edge = popFrame(item: CGRect(x: 1440, y: 932, width: 30, height: 24), screen: main,
                        visible: CGRect(x: 0, y: 0, width: 1470, height: 932))
    #expect(edge.maxX == main.maxX && edge.maxY <= 932)
}

/// Pixels that differ from clear, to check what the scene draws. Into our own cleared bitmap:
/// ImageRenderer's cgImage can hand back an earlier picture when there is nothing to draw.
@MainActor private func ink(_ scene: PopScene) -> Int {
    let canvas = CGContext(data: nil, width: Int(popSize.width), height: Int(popSize.height), bitsPerComponent: 8, bytesPerRow: 0,
                           space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    canvas.clear(CGRect(origin: .zero, size: popSize))
    ImageRenderer(content: scene).render { _, draw in draw(canvas) }
    let rep = NSBitmapImageRep(cgImage: canvas.makeImage()!)
    var n = 0
    for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) where rep.colorAt(x: x, y: y)!.alphaComponent > 0.5 { n += 1 }
    }
    return n
}

@MainActor @Test func noLinkFadesAwayOneButtonWithoutGranolaAndReduceMotionDoesNotTravel() {
    func scene(_ service: Service?, granola: Bool, t: Double, still: Bool = false) -> PopScene {
        PopScene(service: service, granola: granola, t: t, lead: 3, still: still)
    }
    #expect(ink(scene(nil, granola: true, t: -1.5)) > 100)
    #expect(ink(scene(nil, granola: true, t: 1.2)) == 0)
    // Granola off or missing: one button, about half the paint of two.
    let one = ink(scene(.zoom, granola: false, t: 3)), two = ink(scene(.zoom, granola: true, t: 3))
    #expect(one > 100 && Double(two) > Double(one) * 1.6)
    // Reduce Motion: the disc is already in place as it fades in.
    #expect(ink(scene(.zoom, granola: true, t: -2.5, still: true)) > 100)
}

@Test func thePointerFindsTheButtonUnderIt() {
    let two = popButtons(two: true)
    #expect(two[0].maxX < two[1].minX && two.allSatisfy { CGRect(origin: .zero, size: popSize).contains($0) })
    #expect(popHover(CGPoint(x: two[0].midX, y: two[0].midY), two: true) == "join")
    #expect(popHover(CGPoint(x: two[1].midX, y: two[1].midY), two: true) == "note")
    #expect(popHover(CGPoint(x: 5, y: 5), two: true) == nil)
    #expect(popHover(CGPoint(x: popSize.width / 2, y: 42), two: false) == "join")
}

@MainActor @Test func whenItLeavesItGoesBackUpIntoTheMenuBar() {
    func scene(_ closing: Double, still: Bool = false) -> PopScene {
        PopScene(service: .zoom, granola: true, t: 5, lead: 3, still: still, closing: closing)
    }
    #expect(ink(scene(0)) > 100)
    #expect(ink(scene(0.34)) == 0)
    let left = ink(scene(0.34, still: true))
    #expect(left == 0, "\(left) pixels left")
}

/// The Zoom tile is the only strongly blue thing the pop-up draws.
private func blue(_ rep: NSBitmapImageRep, atX x: CGFloat) -> Bool {
    let scale = CGFloat(rep.pixelsWide) / popSize.width
    return stride(from: x - 12, through: x - 6, by: 1).contains { px in
        guard let c = rep.colorAt(x: Int(px * scale), y: Int(42 * scale))?.usingColorSpace(.sRGB) else { return false }
        return c.alphaComponent > 0.9 && c.blueComponent > c.redComponent + 0.4
    }
}

@Test func zeroLandsExactlyOnTheStart() {
    #expect(popShown(t: -3, lead: 3) == 3 && popShown(t: -1, lead: 3) == 1)
    #expect(popShown(t: -popRoll - 0.001, lead: 3) == 1)   // "1" until "0" starts to roll in
    #expect(popShown(t: 0, lead: 3) == 0)                  // all the way in as the clock turns
}

@MainActor private func picture(_ t: Double, still: Bool = false) -> NSBitmapImageRep {
    let canvas = CGContext(data: nil, width: Int(popSize.width), height: Int(popSize.height), bitsPerComponent: 8, bytesPerRow: 0,
                           space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    canvas.clear(CGRect(origin: .zero, size: popSize))
    ImageRenderer(content: PopScene(service: .zoom, granola: true, t: t, lead: 3, still: still)).render { _, draw in draw(canvas) }
    return NSBitmapImageRep(cgImage: canvas.makeImage()!)
}

@MainActor @Test func theDropIsWholeThroughOneAndZeroStandsSolidBeforeTheBurst() {
    func colour(_ rep: NSBitmapImageRep, _ x: CGFloat, _ y: CGFloat) -> NSColor {
        rep.colorAt(x: Int(x), y: Int(y))!.usingColorSpace(.sRGB)!
    }
    let mid = popSize.width / 2
    // No waist: the top of the drop is there in the middle all through "1" and "0".
    for t in [-0.6, -0.3, -0.05, 0.1, 0.3] {
        #expect(colour(picture(t), mid, 42 - 19).alphaComponent > 0.9, "t \(t)")
    }
    // The "0" is dark and fully there 0.3 s in: some pixel across its left side is the digit's ink.
    let held = picture(0.3)
    #expect(stride(from: mid - 9, through: mid, by: 1).contains {
        let c = colour(held, $0, 42)
        return c.alphaComponent > 0.9 && c.redComponent < 0.25
    })
}

@MainActor @Test func theButtonsArriveAfterTheHeldZero() throws {
    // Needs the Zoom app for its icon.
    guard serviceIcons[.zoom] != nil else { return }
    let tiles = popButtons(two: true).map(\.midX)
    for still in [false, true] {
        let before = picture(0.35, still: still), after = picture(0.66, still: still)
        #expect(!tiles.contains { blue(before, atX: $0) })
        for x in tiles where !blue(after, atX: x) { Issue.record("no icon at \(x), still \(still)") }
    }
}

/// These share one app, one window level and one Escape key, so they run one at a time.
@Suite(.serialized) @MainActor struct TheRealWindow {
    @MainActor
    private func rig(_ meetings: [Meeting]) -> (CountdownPop, AppModel, NSWindow) {
        _ = NSApplication.shared
        let model = Demo.model()
        model.meetings = meetings
        let item = NSWindow(contentRect: NSRect(x: 400, y: 500, width: 140, height: 24), styleMask: .borderless,
                            backing: .buffered, defer: false)
        item.isReleasedWhenClosed = false
        return (CountdownPop(model: model) { item }, model, item)
    }

    @MainActor @Test func oneTimerIsAimedAtTheNextStartAndFollowsCancelledAndMovedMeetings() {
        let soon = Date().addingTimeInterval(3600)
        let (pop, model, _) = rig([call("A", soon)])
        pop.schedule()
        #expect(pop.armed == soon && pop.panel == nil)   // no window until it is time
        model.meetings = [call("A", soon.addingTimeInterval(900))]
        pop.schedule()
        #expect(pop.armed == soon.addingTimeInterval(900))
        model.meetings = []
        pop.schedule()
        #expect(pop.armed == nil)
        model.meetings = [call("A", soon)]
        var prefs = model.prefs
        prefs.popUp = false
        model.pretend(prefs)
        pop.schedule()
        #expect(pop.armed == nil)
        prefs.popUp = true
        model.pretend(prefs)
        pop.replan()
        #expect(pop.armed == soon)
    }

    @MainActor @Test func theWindowNeverTakesTheKeyboardAndIsReleasedWhenItHides() async throws {
        let meeting = call("A", Date().addingTimeInterval(2))
        let (pop, model, item) = rig([meeting])
        weak var window: NSPanel?
        autoreleasepool {
            pop.show(meeting, lead: 3, granola: false, dry: true)
            window = pop.panel
            #expect(window?.canBecomeKey == false && window?.canBecomeMain == false)
            #expect(window?.styleMask.contains(.nonactivatingPanel) == true)
            #expect(window.map { $0.frame.maxY < item.frame.minY } == true)
        }
        autoreleasepool { pop.close() }
        #expect(pop.panel == nil && pop.meeting == nil)
        try await Task.sleep(for: .seconds(0.6))
        #expect(window?.isVisible != true && window?.contentView == nil)

        // Cancelled, declined or switched off while it is up: it goes.
        for change: (AppModel) -> Void in [
            { $0.meetings = [] },
            { $0.meetings[0].answer = .declined },
            { var p = $0.prefs; p.popUp = false; $0.pretend(p) },
        ] {
            model.meetings = [meeting]
            var on = model.prefs
            on.popUp = true
            model.pretend(on)
            pop.show(meeting, lead: 3, granola: false, dry: false)
            change(model)
            pop.schedule()
            #expect(pop.panel == nil)
        }
        // Joined from the panel.
        pop.show(meeting, lead: 3, granola: false, dry: true)
        pop.joined(meeting)
        #expect(pop.panel == nil)
    }

    @MainActor @Test func theTimerShowsItJustBeforeTheStartAndItHidesByItselfWithoutALink() async throws {
        let meeting = call("Lunch", Date().addingTimeInterval(3.8), link: nil)
        let (pop, _, _) = rig([meeting])
        pop.schedule()
        #expect(pop.panel == nil)
        try await Task.sleep(for: .seconds(1.0))
        #expect(pop.meeting?.id == meeting.id)           // up 3.4 s before the start
        try await Task.sleep(for: .seconds(5.5))
        #expect(pop.panel == nil && pop.armed == nil)    // gone 1.2 s after it
    }

    @MainActor
    private func click(_ window: NSWindow, x: CGFloat, y: CGFloat) {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 1, pressure: 1)!)
        }
    }

    // A dry run: pressing only closes.
    @MainActor @Test func eachButtonTakesItsClickAndTheEmptySpaceDoesNot() async throws {
        let meeting = call("A", Date().addingTimeInterval(0.5))
        let (pop, _, _) = rig([meeting])
        for x in popButtons(two: true).map(\.midX) {
            pop.show(meeting, lead: 3, granola: true, dry: true)
            try await Task.sleep(for: .seconds(2.2))     // landed and split
            let window = try #require(pop.panel)
            click(window, x: 8, y: 8)
            try await Task.sleep(for: .seconds(0.2))
            #expect(pop.panel != nil)
            click(window, x: x, y: popSize.height - 42)
            try await Task.sleep(for: .seconds(0.05))
            #expect(pop.panel != nil && pop.pressed == (x < popSize.width / 2 ? "join" : "note"))
            try await Task.sleep(for: .seconds(0.4))     // held down for a moment first
            #expect(pop.panel == nil)
        }
    }

    @MainActor @Test func escapeClosesIt() async throws {
        let meeting = call("A", Date().addingTimeInterval(30))
        let (pop, _, _) = rig([meeting])
        pop.show(meeting, lead: 3, granola: false, dry: true)
        var event: EventRef?
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &event)
        SendEventToEventTarget(try #require(event), GetApplicationEventTarget())
        ReleaseEvent(event)
        try await Task.sleep(for: .seconds(0.2))
        #expect(pop.panel == nil)
    }

    @MainActor @Test func joiningEarlyOrFromThePanelMeansNoPopUp() {
        let meeting = call("A", Date().addingTimeInterval(120))
        let (pop, _, _) = rig([meeting])
        pop.schedule()
        #expect(pop.armed == meeting.start)
        pop.joined(meeting)
        #expect(pop.armed == nil)
    }

    /// The real controller and window, watched against the system clock.
    @MainActor @Test func inTheRealWindowTheButtonsShowJustAfterTheHeldZero() async throws {
        guard serviceIcons[.zoom] != nil else { return }
        // A whole second, like a calendar's start.
        let start = Date(timeIntervalSinceReferenceDate: (Date().timeIntervalSinceReferenceDate + 2).rounded(.up))
        let meeting = call("A", start)
        let (pop, _, _) = rig([meeting])
        pop.show(meeting, lead: 3, granola: true, dry: true)
        defer { pop.close(animated: false) }
        let view = try #require(pop.panel?.contentView)
        var first: Double?
        while first == nil && start.timeIntervalSinceNow > -1.5 {
            try await Task.sleep(for: .milliseconds(15))
            guard start.timeIntervalSinceNow < 0.2 else { continue }
            let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
            view.cacheDisplay(in: view.bounds, to: rep)
            let seen = -start.timeIntervalSinceNow
            if popButtons(two: true).map(\.midX).allSatisfy({ blue(rep, atX: $0) }) { first = seen }
        }
        let seen = try #require(first)
        print("Both buttons on screen \(seen) s after the start")
        #expect(seen > popHoldTested && seen <= 0.7)
    }

    /// Whether some pop-up holds the global Escape hot key: asking for it again is refused.
    private func escapeTaken() -> Bool {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(kVK_Escape), 0, EventHotKeyID(signature: 0x54455354, id: 2),
                                         GetApplicationEventTarget(), 0, &ref)
        if let ref { UnregisterEventHotKey(ref) }
        return status == OSStatus(eventHotKeyExistsErr)
    }

    @MainActor @Test func escapeIsHeldOnlyForAWhileAfterTheStartAndTheButtonsStay() async throws {
        let meeting = call("A", Date().addingTimeInterval(0.2))
        let (pop, _, _) = rig([meeting])
        pop.escapeHold = 0.5
        #expect(!escapeTaken())
        pop.show(meeting, lead: 3, granola: false, dry: true)
        #expect(escapeTaken())
        try await Task.sleep(for: .seconds(1.2))
        #expect(!escapeTaken() && pop.panel != nil)
        pop.close(animated: false)
        pop.escapeHold = 10
        pop.show(meeting, lead: 3, granola: false, dry: true)
        #expect(escapeTaken())
        pop.close()
        #expect(!escapeTaken())
    }

    @MainActor @Test func joiningInZoomDuringTheCountClosesItAtZero() async throws {
        let meeting = call("A", Date().addingTimeInterval(1))
        let (pop, _, _) = rig([meeting])
        pop.show(meeting, lead: 3, granola: false, dry: false)
        pop.activated("com.apple.finder")
        pop.activated("us.zoom.xos")
        #expect(pop.panel != nil)                       // still counting
        try await Task.sleep(for: .seconds(0.5))
        #expect(pop.panel != nil)
        try await Task.sleep(for: .seconds(0.9))
        #expect(pop.panel == nil)
        // After the start it goes at once.
        let running = call("B", Date().addingTimeInterval(-1))
        pop.show(running, lead: 3, granola: false, dry: false)
        pop.activated("us.zoom.xos")
        #expect(pop.panel == nil)
    }

    @MainActor @Test func aSecondPopUpTakesOverAndClosingLeavesNothingListening() {
        let first = call("A", Date().addingTimeInterval(30)), second = call("B", Date().addingTimeInterval(60))
        let (pop, _, _) = rig([first, second])
        pop.show(first, lead: 3, granola: false, dry: false)
        let old = pop.panel
        #expect(pop.activation != nil)
        pop.show(second, lead: 3, granola: false, dry: false)
        #expect(pop.meeting?.id == second.id && pop.panel !== old)
        #expect(old?.isVisible == false && old?.contentView == nil)
        pop.close()
        #expect(pop.monitors.isEmpty && pop.activation == nil && !escapeTaken())
    }

    @MainActor @Test func aPressJoinsTheLinkAsItIsNow() async throws {
        let meeting = call("A", Date().addingTimeInterval(30))
        let (pop, model, _) = rig([meeting])
        var joined: [(URL?, Bool)] = []
        pop.act = { joined.append(($0.link?.web, $1)) }     // nothing is opened
        pop.show(meeting, lead: 3, granola: true, dry: false)
        model.meetings[0].link = meetingLink(url: "https://zoom.us/j/2000000000", location: nil, notes: nil)
        pop.press(note: true)
        pop.press(note: false)                              // a second click while it takes: ignored
        try await Task.sleep(for: .seconds(0.5))
        #expect(joined.count == 1 && joined.first?.0 == model.meetings[0].link?.web && joined.first?.1 == true)
    }

    @MainActor @Test func noPopUpWhileThePanelIsOpen() {
        let meeting = call("A", Date().addingTimeInterval(30))
        let (pop, model, _) = rig([meeting])
        model.opened()
        pop.show(meeting, lead: 3, granola: false, dry: false)
        #expect(pop.panel == nil)
        pop.schedule()
        #expect(pop.armed == nil)                           // nor later for the same start
    }

    @MainActor @Test func drawingStopsOnceTheButtonsHaveLanded() async throws {
        let meeting = call("A", Date().addingTimeInterval(0.3))
        let (pop, _, _) = rig([meeting])
        pop.show(meeting, lead: 3, granola: true, dry: true)
        defer { pop.close(animated: false) }
        try await Task.sleep(for: .seconds(1.0))
        let moving = pop.frames
        try await Task.sleep(for: .seconds(0.5))
        #expect(pop.frames > moving + 10)
        try await Task.sleep(for: .seconds(1.8))            // settled 2.4 s after the start
        let landed = pop.frames
        try await Task.sleep(for: .seconds(1.0))
        #expect(pop.frames <= landed + 1)
    }
}
