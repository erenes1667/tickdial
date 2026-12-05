// Everything that touches the Mac: Calendar (EventKit), other apps and the gws CLI.
import AppKit
import EventKit

/// A calendar you can pick in Settings. Plain data, so the demo can make its own.
struct CalendarChoice: Identifiable, Equatable {
    let id, title, account: String
    let colour: RGBA
}

func calendarChoices(_ store: EKEventStore) -> [CalendarChoice] {
    store.calendars(for: .event).map { c in
        let rgb = c.color.usingColorSpace(.sRGB) ?? .gray
        return CalendarChoice(id: c.calendarIdentifier, title: c.title, account: c.source?.title ?? "Other",
                              colour: RGBA(rgb.redComponent, rgb.greenComponent, rgb.blueComponent))
    }
    .sorted { ($0.account, $0.title) < ($1.account, $1.title) }
}

/// Ticked in the welcome window: everything except holiday feeds and birthdays.
func suggestedCalendars(_ store: EKEventStore) -> [String] {
    store.calendars(for: .event)
        .filter { $0.type != .subscription && $0.type != .birthday }
        .map(\.calendarIdentifier)
}

/// Timed, not cancelled events of today and tomorrow.
func loadMeetings(_ store: EKEventStore, _ chosen: [EKCalendar], me: String, now: Date) -> [Meeting] {
    guard !chosen.isEmpty else { return [] }   // an empty list would mean "every calendar"
    let calendar = Calendar.autoupdatingCurrent
    let from = calendar.startOfDay(for: now)
    let to = calendar.date(byAdding: .day, value: 2, to: from)!
    let events = store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: chosen))
        .filter { !$0.isAllDay && $0.status != .canceled }
        .map { e in
            Meeting(uid: googleUID(e.calendarItemExternalIdentifier ?? e.calendarItemIdentifier),
                    title: e.title.flatMap { $0.isEmpty ? nil : $0.trimmingCharacters(in: .whitespaces) } ?? "(No title)",
                    start: e.startDate, end: e.endDate, answer: answer(of: e, me: me),
                    link: meetingLink(url: e.url?.absoluteString, location: e.location, notes: e.notes))
        }
    return unique(events)
}

/// Your own status on the invite. `isCurrentUser` is not always set for Google accounts, so
/// an address also counts: the one in Settings, or the account or calendar named after it.
private func answer(of event: EKEvent, me: String) -> Answer? {
    let mine = Set([me, event.calendar?.title ?? "", event.calendar?.source?.title ?? ""]
        .filter { $0.contains("@") }.map { "mailto:\($0.lowercased())" })
    let guest = event.attendees?.first { $0.isCurrentUser || mine.contains($0.url.absoluteString.lowercased()) }
    guard let guest else { return nil }
    switch guest.participantStatus {
    case .accepted: return .accepted
    case .declined: return .declined
    case .tentative: return .tentative
    default: return .needsAction
    }
}

// MARK: - Other apps

/// The app's icon, flattened to plain sRGB: the system image carries an extended range
/// that dims everything else the renderer draws. Nil when the app isn't installed.
func appIcon(_ bundleIDs: String...) -> CGImage? {
    guard let url = bundleIDs.lazy.compactMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }).first,
          let canvas = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                                 space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(cgContext: canvas, flipped: false)
    NSWorkspace.shared.icon(forFile: url.path).draw(in: NSRect(x: 0, y: 0, width: 64, height: 64))
    return canvas.makeImage()
}

let granolaBundleID = "com.granola.app"

// MARK: - gws

/// Apps started at login get a bare PATH, so look where gws and its node live.
func usualGWSPaths() -> [String] {
    let home = FileManager.default.homeDirectoryForCurrentUser.path
    let nvm = "\(home)/.nvm/versions/node"
    let nodes = ((try? FileManager.default.contentsOfDirectory(atPath: nvm)) ?? [])
        .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
    return nodes.map { "\(nvm)/\($0)/bin/gws" }
        + ["/opt/homebrew/bin/gws", "/usr/local/bin/gws", "\(home)/.npm-global/bin/gws", "\(home)/.cargo/bin/gws"]
}

func gwsPath(chosen: String) -> String? {
    findGWS(chosen: (chosen.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath,
            usual: usualGWSPaths(), exists: FileManager.default.isExecutableFile(atPath:))
}

func runGWS(_ gws: String, _ arguments: [String]) throws -> Data {
    let process = Process(), output = Pipe()
    process.executableURL = URL(fileURLWithPath: gws)
    process.arguments = arguments
    let bin = (gws as NSString).deletingLastPathComponent
    process.environment = ["HOME": NSHomeDirectory(), "USER": NSUserName(), "PATH": "\(bin):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"]
    process.currentDirectoryURL = URL(fileURLWithPath: "/")
    process.standardOutput = output
    process.standardError = FileHandle.nullDevice
    try process.run()
    let timeout = DispatchWorkItem { process.terminate() }
    DispatchQueue.global().asyncAfter(deadline: .now() + 20, execute: timeout)
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    timeout.cancel()
    // gws prints API errors as JSON with a non-zero exit; reply() turns those into words.
    if process.terminationStatus != 0, !data.contains(UInt8(ascii: "{")) {
        throw RSVPError("Google Calendar didn't respond.")
    }
    return data.drop { $0 != UInt8(ascii: "{") }
}

func findInstance(_ meeting: Meeting, gws: String, calendar: String) throws -> GoogleInstance {
    try instance(in: runGWS(gws, listArguments(calendar: calendar, uid: meeting.uid, start: meeting.start)),
                 start: meeting.start)
}

func sendRSVP(_ meeting: Meeting, _ answer: Answer, gws: String, calendar: String) throws {
    let found = try findInstance(meeting, gws: gws, calendar: calendar)
    _ = try reply(runGWS(gws, patchArguments(found, calendar: calendar, answer: answer)))
}
