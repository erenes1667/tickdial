// Command-line modes. --render and --icon use made-up data and need no permission. The
// others read your calendar: run them through `open` (see run.sh) so the app's own
// calendar permission applies.
import AppKit
import EventKit
import SwiftUI

private let usage = """
Usage:
  --list                                 what Tickdial sees today and tomorrow
  --join-dry-run [title]                 the link Join would open
  --granola-dry-run [title]              the link the Granola button would open
  --rsvp-dry-run <title> yes|no|maybe    find the Google event (read only), print the change
  --pop-dry-run                          show the countdown pop-up for a made-up meeting in 6 s
  --render <dir> [--stills]              screenshots and demo film from made-up data
  --icon <file.png>                      the app icon, 1024 x 1024
  --now <ISO date>                       pretend it is this time
"""

@MainActor
func runCommand(_ arguments: [String]) async -> Int32 {
    var args = arguments
    var now = Date()
    if let i = args.firstIndex(of: "--now"), i + 1 < args.count {
        guard let date = ISO8601DateFormatter().date(from: args[i + 1]) else {
            print("--now wants a date like 2027-03-09T10:41:00+00:00")
            return 64
        }
        now = date
        args.removeSubrange(i...i + 1)
    }
    // "-AppleLocale en_US" and friends are for Foundation, not for us.
    while let i = args.firstIndex(where: { $0.hasPrefix("-Apple") }), i + 1 < args.count {
        args.removeSubrange(i...i + 1)
    }

    do {
        switch args.first {
        case "--render" where args.count == 2 || (args.count == 3 && args[2] == "--stills"):
            try render(into: URL(fileURLWithPath: args[1], isDirectory: true), withVideo: args.count == 2)
            return 0
        case "--icon" where args.count == 2:
            try save(IconArt(), dark: true, to: URL(fileURLWithPath: args[1]), scale: 1)
            return 0
        case "--pop-dry-run":
            guard NSRunningApplication.runningApplications(withBundleIdentifier: appID).count > 1 else {
                print("Open Tickdial first: the pop-up drops from its menu bar item.")
                return 1
            }
            DistributedNotificationCenter.default().postNotificationName(popDryRun, object: nil, deliverImmediately: true)
            print("Watch under Tickdial's menu bar item: a made-up meeting starts in 6 seconds. Its buttons join nothing.")
            return 0
        case "--list", "--join-dry-run", "--granola-dry-run", "--rsvp-dry-run":
            return try await calendarCommand(args, now: now)
        default:
            print(usage)
            return 64
        }
    } catch {
        print("Failed: \((error as? RSVPError)?.message ?? error.localizedDescription)")
        return 1
    }
}

@MainActor
private func calendarCommand(_ args: [String], now: Date) async throws -> Int32 {
    let model = AppModel()
    if EKEventStore.authorizationStatus(for: .event) == .notDetermined {
        _ = try? await model.store.requestFullAccessToEvents()
        model.store.reset()
    }
    model.refresh(now: now)
    guard model.access == .granted else {
        print("No calendar access (\(model.access)). Allow Tickdial in Privacy & Security > Calendars.")
        return 2
    }

    func upcoming(_ title: String) -> Meeting? {
        model.meetings.sorted { $0.start < $1.start }
            .first { $0.end > now && $0.title.localizedCaseInsensitiveContains(title) }
    }
    let when = Date.FormatStyle(date: .abbreviated, time: .shortened)

    switch args.first {
    case "--list":
        print("Calendars shown: \(model.chosen.count) of \(model.calendarList.count)")
        for m in model.today(now) + model.tomorrow(now) {
            let link = m.link.map { "\($0.service)" } ?? "none"
            print("\(m.start.formatted(when))  \(m.title)  [\(m.answer?.rawValue ?? "own event")]  link: \(link)")
        }
        let text = menuBarText(menuBarState(model.meetings, now: now, calendar: model.calendar), style: model.prefs.menuBarStyle)
        print("Menu bar: \"\(text)\"")
        print("Day ring: \(model.prefs.hours.lowerBound) to \(model.prefs.hours.upperBound)")
        print("Yes/No/Maybe: \(model.answering ? "on, calendar \(model.prefs.answerCalendar), \(model.gws ?? "")" : "off")")
        print("Granola buttons: \(model.offersGranola ? "on" : "off")")
        print("Open at login: \(model.opensAtLogin ? "on" : "off")")
    case "--join-dry-run":
        guard let m = args.count > 1 ? upcoming(args[1]) : model.focus, let link = m.link else {
            print("No upcoming meeting with a meeting link matches.")
            return 1
        }
        print("Meeting: \(m.title), \(m.start.formatted(when))")
        print("Link on the invite: \(link.web.absoluteString)")
        model.openMeeting(m) { url in
            let handler = NSWorkspace.shared.urlForApplication(toOpen: url)?.lastPathComponent ?? "nothing"
            print("Would open: \(url.absoluteString)  (handled by \(handler))")
            return handler != "nothing"
        }
    case "--granola-dry-run":
        guard let m = args.count > 1 ? upcoming(args[1]) : model.focus else {
            print("No upcoming meeting matches.")
            return 1
        }
        let url = granolaLink(uid: m.uid, start: m.start)
        print("Meeting: \(m.title), \(m.start.formatted(when))")
        print("Would open: \(url.absoluteString)  (handled by \(NSWorkspace.shared.urlForApplication(toOpen: url)?.lastPathComponent ?? "nothing"))")
    case "--rsvp-dry-run" where args.count == 3:
        let answers: [String: Answer] = ["yes": .accepted, "no": .declined, "maybe": .tentative]
        guard let m = upcoming(args[1]), let answer = answers[args[2].lowercased()] else {
            print("No upcoming meeting matches, or the answer is not yes/no/maybe.")
            return 1
        }
        guard let gws = model.gws else {
            print("gws was not found.")
            return 1
        }
        let calendar = model.prefs.answerCalendar
        print("Meeting: \(m.title), \(m.start.formatted(when)), current answer: \(m.answer?.rawValue ?? "none")")
        print("Lookup (read-only, running now):\n  \(shellCommand("gws", listArguments(calendar: calendar, uid: m.uid, start: m.start)))")
        let found = try findInstance(m, gws: gws, calendar: calendar)
        let mine = found.attendees.first { $0["self"] as? Bool == true }?["responseStatus"] as? String
        print("Found instance \(found.id), \(found.attendees.count) guests, your answer on Google: \(mine ?? "not a guest")")
        print("Would run (NOT run):\n  \(shellCommand("gws", try patchArguments(found, calendar: calendar, answer: answer)))")
    default:
        print(usage)
        return 64
    }
    return 0
}
