// Screenshots, the demo film and the icon, drawn by the same views the app shows (ImageRenderer,
// no screen recording) from the made-up day in Demo.swift. The clock and taps are simulated.
// The menu bar strip and backdrop stand in for the system's.
import AppKit
import SwiftUI

@MainActor
func render(into dir: URL, withVideo: Bool) throws {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let settled = 100.0    // an animation clock value long after the entrance
    let focus = Demo.meetings[1]   // Design review, 12:00
    let row = Demo.meetings[2]     // Customer call

    func demo(granola: Bool = false) -> AppModel {
        let model = Demo.model(granola: granola)
        model.openedAt = settled - 20
        model.clock = { settled }
        return model
    }

    func still(_ name: String, _ date: Date, _ model: AppModel, dark: Bool = true, still reduce: Bool = false) throws {
        var moment = Moment(now: date, clock: settled + 0.35, opened: model.openedAt, still: reduce)
        moment.fastForward = true   // digits at rest, not mid-roll
        try save(PopoverScene(model: model, moment: moment, scrolls: false)
            .frame(maxHeight: 900, alignment: .top)
            .fixedSize(horizontal: false, vertical: true)
            .padding(20)
            .background(Color(backdrop(dark))), dark: dark, to: dir.appendingPathComponent("\(name).png"))
        print("\(name).png")
    }

    for dark in [true, false] {
        let suffix = dark ? "dark" : "light"
        try still("panel-\(suffix)", Demo.now, demo(), dark: dark)
        try still("panel-last-minutes-\(suffix)", focus.start.addingTimeInterval(-247), demo(), dark: dark)
        let during = demo(granola: true)
        during.meetings[1].answer = .accepted
        try still("panel-during-\(suffix)", focus.start.addingTimeInterval(174), during, dark: dark)
        try save(MenuStates(model: demo(), dark: dark), dark: dark, to: dir.appendingPathComponent("menubar-\(suffix).png"))
        print("menubar-\(suffix).png")
        let done = demo()
        try still("panel-done-\(suffix)", Demo.date(9, 18, 30), done, dark: dark)
    }

    try still("state-10-minutes", focus.start.addingTimeInterval(-599), demo())
    try still("state-start-moment", focus.start.addingTimeInterval(0.3), demo())
    try still("state-reduce-motion", Demo.now, demo(), still: true)

    let open = demo(granola: true)
    (open.expanded, open.expandedAt) = (row.id, settled - 5)
    try still("state-row-open", Demo.now, open)
    open.saving = .init(id: row.id, answer: .accepted)
    open.move = .init(id: row.id, from: row.answer, at: settled - 5)
    try still("state-saving", Demo.now, open)
    (open.saving, open.move) = (nil, nil)
    open.problem = .init(id: row.id, answer: .accepted, message: "Google Calendar didn't respond.", at: settled - 5)
    try still("state-answer-failed", Demo.now, open)

    let plain = demo()
    var prefs = plain.prefs
    prefs.answerInvites = false
    plain.pretend(prefs)
    (plain.expanded, plain.expandedAt) = (row.id, settled - 5)
    try still("state-without-answers", Demo.now, plain)

    for (name, change): (String, (AppModel) -> Void) in [
        ("state-no-access", { $0.access = .denied }),
        ("state-first-ask", { $0.access = .waiting }),
        ("state-no-calendars", { $0.chosen = [] }),
        ("state-no-link", { $0.meetings = [Demo.meeting("Lunch with the team", Demo.date(9, 11), 60, nil, nil)] }),
        ("state-no-link-granola", {
            $0.hasGranola = true
            var p = $0.prefs
            p.granola = true
            $0.pretend(p)
            $0.meetings = [Demo.meeting("Lunch with the team", Demo.date(9, 11), 60, nil, nil)]
        }),
        ("state-busy-day", {
            $0.meetings = Demo.meetings + [
                Demo.meeting("Quarterly planning with a very long title that has to wrap and then truncate", Demo.date(9, 11), 45, .accepted, Demo.teams),
                Demo.meeting("Overlapping call", Demo.date(9, 14, 15), 30, .declined, Demo.zoom),
                Demo.meeting("Focus block", Demo.date(9, 17), 45, nil, nil),
            ]
        }),
    ] {
        let model = demo()
        change(model)
        try still(name, Demo.now, model)
    }

    for dark in [true, false] {
        let welcome = demo()
        welcome.welcoming = true
        try snapshot(welcome, dark: dark, to: dir.appendingPathComponent("welcome-\(dark ? "dark" : "light").png"))
        let all = demo(granola: true)
        try snapshot(all, dark: dark, to: dir.appendingPathComponent("settings-\(dark ? "dark" : "light").png"))
    }

    try popStills(into: dir)
    if withVideo {
        try popFilm(into: dir)
        try film(demo(), focus: focus, row: row, into: dir)
    }
}

func backdrop(_ dark: Bool) -> RGBA { RGBA(hex: dark ? 0x101114 : 0xC9CBD1) }

private struct MenuStrip: View {
    let model: AppModel
    let now: Date
    let dark: Bool
    var style = MenuBarStyle.titleAndTime
    let width: CGFloat

    var body: some View {
        let text = menuBarText(menuBarState(model.meetings, now: now, calendar: model.calendar), style: style)
        HStack(spacing: 18) {
            Spacer()
            if text.isEmpty {
                Image(nsImage: menuBarIcon(on: now, calendar: model.calendar)).renderingMode(.template)
            } else {
                Text(text)
            }
            Text(now.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
        }
        .font(.system(size: NSFont.menuBarFont(ofSize: 0).pointSize).monospacedDigit())
        .foregroundStyle(dark ? Color.white : Color.black)
        .padding(.horizontal, 16)
        .frame(width: width, height: 28)
        .background(Color(RGBA(hex: dark ? 0x1E1E1E : 0xECECEC)))
    }
}

/// The menu bar in its four states, with a word on each.
private struct MenuStates: View {
    let model: AppModel
    let dark: Bool

    var body: some View {
        let focus = Demo.meetings[1]
        let rows: [(String, Date, MenuBarStyle)] = [
            ("Next meeting", Demo.now, .titleAndTime),
            ("During it, time left", focus.start.addingTimeInterval(180), .titleAndTime),
            ("Time only", Demo.now, .timeOnly),
            ("Nothing left today: the date", Demo.date(9, 18, 30), .titleAndTime),
        ]
        VStack(alignment: .leading, spacing: 10) {
            ForEach(rows, id: \.0) { label, date, style in
                VStack(alignment: .leading, spacing: 4) {
                    Text(label)
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color(RGBA(hex: dark ? 0xA9ADB6 : 0x2C313A)))
                    MenuStrip(model: model, now: date, dark: dark, style: style, width: 380)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                }
            }
        }
        .padding(16)
        .background(Color(backdrop(dark)))
    }
}

// MARK: - Settings window

/// AppKit controls can't be drawn by ImageRenderer, so this lays the real view out in an
/// off-screen window and asks AppKit to draw it.
@MainActor
private func snapshot(_ model: AppModel, dark: Bool, to url: URL) throws {
    let height: CGFloat = model.welcoming ? 1160 : 1090
    let host = NSHostingView(rootView: SettingsView(model: model, scrolls: false)
        .frame(width: 480, height: height)
        .background(Color(nsColor: .windowBackgroundColor)))
    host.frame = NSRect(x: 0, y: 0, width: 480, height: height)
    // An off-screen window is never the front one, so switches are drawn in their quiet colours.
    let window = NSWindow(contentRect: host.frame, styleMask: [.titled], backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    window.contentView = host
    window.isReleasedWhenClosed = false
    RunLoop.current.run(until: Date().addingTimeInterval(0.6))
    guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw RSVPError("Could not draw settings.") }
    window.appearance?.performAsCurrentDrawingAppearance {
        host.cacheDisplay(in: host.bounds, to: rep)
    }
    try writePNG(rep.cgImage, to: url)   // not in this Mac's display profile
    window.close()
    print(url.lastPathComponent)
}

// MARK: - Film

/// 17 seconds: it opens, the answer is changed twice, a row opens, the day runs forward to the
/// five minute mark, the seconds tick, the meeting starts and the count-up begins.
/// motion.mp4 is the full film; demo.gif holds the slow background still so it stays small.
@MainActor
private func film(_ model: AppModel, focus: Meeting, row: Meeting, into dir: URL) throws {
    guard let ffmpeg = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"]
        .first(where: FileManager.default.isExecutableFile(atPath:)) else { return print("No ffmpeg, no video.") }
    let fps = 30.0, length = 17.0
    let start = focus.start
    // Real time wherever something changes; fast-forward in between. Open 79 minutes and
    // 3 seconds ahead so a minute rolls over, then 10 minutes, 5 minutes, 1 minute and the start.
    func ease(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
    // (video second, seconds before the start): real-time stretches and what they begin at.
    let real: [(from: Double, to: Double, left: Double)] = [
        (0, 6.4, 79 * 60 + 3), (7.0, 7.9, 600.3), (8.2, 10.4, 300.4), (10.8, 12.0, 60.5), (12.4, length, 2.4),
    ]
    func wall(_ v: Double) -> (date: Date, fast: Bool) {
        var last = real[0]
        for stretch in real {
            if v < stretch.from {   // between two stretches: run the clock forward
                let begin = last.left - (last.to - last.from)
                let part = ease((v - last.to) / (stretch.from - last.to))
                return (start.addingTimeInterval(-(begin + (stretch.left - begin) * part)), true)
            }
            if v < stretch.to { return (start.addingTimeInterval(-(stretch.left - (v - stretch.from))), false) }
            last = stretch
        }
        return (start.addingTimeInterval(-(last.left - (v - last.from))), false)
    }

    let width = popoverWidth + 40
    model.openedAt = 0.25
    func frames(drift: Bool, into folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for n in 0..<Int(length * fps) {
            let v = Double(n) / fps
            let (date, fast) = wall(v)
            // Simulated taps (nothing is sent): "Maybe" at 2.0 s, then "Yes" at 3.5 s so the
            // thumb's slide can be seen, then a row opens and closes.
            let i = model.meetings.firstIndex { $0.id == focus.id }!
            model.meetings[i].answer = v < 2.0 ? focus.answer : v < 3.5 ? .tentative : .accepted
            model.move = v < 2.0 ? nil : v < 3.5 ? .init(id: focus.id, from: focus.answer, at: 2.0)
                : .init(id: focus.id, from: .tentative, at: 3.5)
            if v >= 4.5 && v < 6.0 { (model.expanded, model.expandedAt, model.collapsed) = (row.id, 4.5, nil) }
            else if v >= 6.0 { (model.expanded, model.collapsed, model.collapsedAt) = (nil, row.id, 6.0) }
            else { (model.expanded, model.collapsed) = (nil, nil) }
            var moment = Moment(now: date, clock: v, opened: model.openedAt, still: false)
            moment.fastForward = fast
            moment.drift = drift
            // Pinned to the top: the menu bar and the window never move; a row only grows downward.
            let scene = VStack(spacing: 8) {
                MenuStrip(model: model, now: date, dark: true, width: width)
                PopoverScene(model: model, moment: moment, scrolls: false)
            }
            .frame(width: width, height: 880, alignment: .top)
            .background(Color(backdrop(true)))
            try autoreleasepool {
                try save(scene, dark: true, to: folder.appendingPathComponent(String(format: "f%04d.png", n)))
            }
        }
    }

    func encode(_ folder: URL, _ options: [String], to name: String, skipping seconds: Double = 0) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffmpeg)
        process.arguments = ["-y", "-loglevel", "error", "-framerate", "\(Int(fps))",
                             "-start_number", "\(Int(seconds * fps))",
                             "-i", folder.appendingPathComponent("f%04d.png").path]
            + options + ["-map_metadata", "-1", "-fflags", "+bitexact", dir.appendingPathComponent(name).path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw RSVPError("ffmpeg failed.") }
        print("\(name)  \(Int(length - seconds)) s")
    }

    let temp = FileManager.default.temporaryDirectory.appendingPathComponent("tickdial-frames-\(getpid())")
    defer { try? FileManager.default.removeItem(at: temp) }
    try frames(drift: true, into: temp.appendingPathComponent("film"))
    try encode(temp.appendingPathComponent("film"),
               ["-c:v", "libx264", "-preset", "slow", "-crf", "21", "-pix_fmt", "yuv420p",
                "-vf", "scale=trunc(iw/2)*2:trunc(ih/2)*2", "-movflags", "+faststart"], to: "motion.mp4")
    try frames(drift: false, into: temp.appendingPathComponent("gif"))
    // The GIF skips the entrance: its first frame is what a visitor sees while it loads.
    try encode(temp.appendingPathComponent("gif"),
               ["-vf", "fps=15,scale=560:-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=full[p];"
                + "[b][p]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle", "-loop", "0"],
               to: "demo.gif", skipping: 1)
}

@MainActor
func save(_ view: some View, dark: Bool, to url: URL, scale: CGFloat = 2) throws {
    let renderer = ImageRenderer(content: view.environment(\.colorScheme, dark ? .dark : .light))
    renderer.scale = scale
    try writePNG(renderer.cgImage, to: url)
}

/// Redraws into plain sRGB first: a mesh gradient can come out in an extended range that
/// reads washed out.
private func writePNG(_ image: CGImage?, to url: URL) throws {
    guard let image,
          let canvas = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                 bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { throw RSVPError("Could not draw \(url.lastPathComponent).") }
    canvas.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    guard let data = NSBitmapImageRep(cgImage: canvas.makeImage()!).representation(using: .png, properties: [:])
    else { throw RSVPError("Could not encode \(url.lastPathComponent).") }
    try data.write(to: url)
}

// MARK: - Countdown pop-up

/// A piece of menu bar with Tickdial's item, and the pop-up under it. `t` nil: no pop-up.
private struct PopStage: View {
    let t: Double?
    let dark: Bool
    var granola = true
    var service: Service? = .zoom
    var still = false
    var hover: String?
    var closing = 0.0
    var pressed: String?
    var pointer: String?

    var body: some View {
        // The item's middle sits 110 from the left, so the pop-up lines up under it.
        let before = (t ?? -60) < -0.001
        let state = PopState()
        (state.hover, state.pressed) = (hover, pressed)
        return ZStack(alignment: .top) {
            Color(backdrop(dark))
            HStack(spacing: 0) {
                Text(before ? "Design review in 1m" : "Design review 45m").frame(width: 180)
                Spacer()
                Text(before ? "Tue 11:59" : "Tue 12:00").padding(.trailing, 14)
            }
            .font(.system(size: NSFont.menuBarFont(ofSize: 0).pointSize).monospacedDigit())
            .foregroundStyle(dark ? Color.white : Color.black)
            .padding(.leading, 20)
            .frame(height: 28)
            .background(Color(RGBA(hex: dark ? 0x1E1E1E : 0xECECEC)))
            if let t {
                PopScene(service: service, granola: granola, t: t, lead: 3, still: still, closing: closing, state: state)
                    .position(x: 110, y: 29 + popSize.height / 2)
            }
            // Where the pointer is in the film (the real one is the system's).
            if let pointer, let rect = popButtons(two: granola).dropFirst(pointer == "note" ? 1 : 0).first {
                Image(nsImage: NSCursor.arrow.image)
                    .position(x: 110 - popSize.width / 2 + rect.midX + 10, y: 29 + 42 + 12)
            }
        }
        .frame(width: 320, height: 136)
    }
}

@MainActor
private func popStills(into dir: URL) throws {
    func still(_ name: String, _ view: some View, dark: Bool) throws {
        try save(view, dark: dark, to: dir.appendingPathComponent("\(name).png"), scale: 3)
        print("\(name).png")
    }
    for dark in [true, false] {
        let suffix = dark ? "dark" : "light"
        try still("pop-before-\(suffix)", PopStage(t: nil, dark: dark), dark: dark)
        try still("pop-count-\(suffix)", PopStage(t: -1.9, dark: dark), dark: dark)
        try still("pop-buttons-\(suffix)", PopStage(t: 3, dark: dark), dark: dark)
        try still("pop-hover-\(suffix)", PopStage(t: 3, dark: dark, hover: "note", pointer: "note"), dark: dark)
    }
    try still("pop-one-button", PopStage(t: 3, dark: true, granola: false), dark: true)
    try still("pop-meet", PopStage(t: 3, dark: true, service: .meet), dark: true)
    try still("pop-no-link", PopStage(t: 0.1, dark: true, service: nil), dark: true)
    try still("pop-reduce-motion", PopStage(t: -1.9, dark: true, still: true), dark: true)
}

/// pop.mp4 and pop.gif, real speed, dark above light: the count to the start, both buttons
/// hovered, a click and the way back up; the same with Reduce Motion; and the setting.
@MainActor
private func popFilm(into dir: URL) throws {
    guard let ffmpeg = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"]
        .first(where: FileManager.default.isExecutableFile(atPath:)) else { return print("No ffmpeg, no video.") }
    let temp = FileManager.default.temporaryDirectory.appendingPathComponent("tickdial-pop-\(getpid())")
    try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: temp) }
    let fps = 60.0
    var n = 0
    func frame(_ view: some View) throws {
        try autoreleasepool {
            try save(view.frame(width: 320, height: 300, alignment: .top).background(Color.black), dark: true,
                     to: temp.appendingPathComponent(String(format: "f%04d.png", n)), scale: 3)
        }
        n += 1
    }
    func note(_ words: String) -> some View {
        Text(words).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white).frame(height: 20)
    }
    // In the pop-up's own time. The join button is hovered, then the other, which is clicked;
    // the Reduce Motion pass is left alone until it times out a minute later.
    for still in [false, true] {
        let from = -3.55, leave = still ? 60.0 : 4.46, end = leave + 0.7
        var t = from
        while t < end {
            if still && t > 2.4 && t < 59.2 { t = 59.2 }      // the quiet minute, cut
            let pointer: String? = still ? nil : t >= 3.2 && t < leave ? "note" : t >= 2.2 && t < 3.2 ? "join" : nil
            let pressed: String? = !still && t >= 4.3 ? "note" : nil
            let words = still ? (t < 59 ? "Reduce Motion on" : "Reduce Motion on: left alone, it goes after 60 seconds")
                : t < 0.6 ? "Zero lands as the clock turns" : t < 2.2 ? "The buttons stay up to 60 seconds"
                : t < 4.3 ? "Pointer on each button" : "Click"
            func stage(_ dark: Bool) -> PopStage {
                PopStage(t: t, dark: dark, still: still, hover: pointer, closing: max(0, t - leave),
                         pressed: pressed, pointer: pointer)
            }
            try frame(VStack(spacing: 4) {
                stage(true)
                stage(false).environment(\.colorScheme, .light)
                note(words)
            })
            t += 1 / fps
        }
    }
    // The on/off switch, from the Settings window drawn above.
    let settings = NSImage(contentsOf: dir.appendingPathComponent("settings-dark.png"))?
        .cgImage(forProposedRect: nil, context: nil, hints: nil)?
        .cropping(to: CGRect(x: 0, y: 560, width: 960, height: 270))
    if let settings {
        for _ in 0..<Int(2.5 * fps) {
            try frame(VStack(spacing: 8) {
                Spacer().frame(height: 70)
                Image(decorative: settings, scale: 3)
                note("In Settings: on or off, from 3 or 5 seconds")
            })
        }
    }
    func encode(_ options: [String], to name: String) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: ffmpeg)
        process.arguments = ["-y", "-loglevel", "error", "-framerate", "\(Int(fps))",
                             "-i", temp.appendingPathComponent("f%04d.png").path]
            + options + ["-map_metadata", "-1", "-fflags", "+bitexact", dir.appendingPathComponent(name).path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw RSVPError("ffmpeg failed.") }
        print(name)
    }
    try encode(["-c:v", "libx264", "-preset", "slow", "-crf", "19", "-pix_fmt", "yuv420p",
                "-movflags", "+faststart"], to: "pop.mp4")
    try encode(["-vf", "fps=30,scale=640:-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=full[p];"
                + "[b][p]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle", "-loop", "0"], to: "pop.gif")
}
