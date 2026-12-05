// A made-up day at a made-up company, for the screenshots, the demo film and the icon.
// Nothing here reads a calendar, and nothing is written to your settings.
import Foundation

enum Demo {
    /// March 2027; the 9th is a Tuesday. Local time, so it reads the same everywhere.
    static func date(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        Calendar.autoupdatingCurrent.date(from: DateComponents(year: 2027, month: 3, day: day, hour: hour, minute: minute))!
    }

    static let now = date(9, 10, 41)
    static let zoom = meetingLink(url: "https://zoom.us/j/1000000000", location: nil, notes: nil)
    static let meet = meetingLink(url: nil, location: "https://meet.google.com/abc-defg-hij", notes: nil)
    static let teams = meetingLink(
        url: nil, location: "https://teams.microsoft.com/l/meetup-join/19%3ameeting_demo%40thread.v2/0", notes: nil)

    static func meeting(_ title: String, _ start: Date, _ minutes: Int, _ answer: Answer?, _ link: MeetingLink?) -> Meeting {
        Meeting(uid: title, title: title, start: start, end: start.addingTimeInterval(Double(minutes) * 60),
                answer: answer, link: link)
    }

    static let meetings = [
        meeting("Acme standup", date(9, 9, 30), 15, .accepted, meet),
        meeting("Design review", date(9, 12), 45, .needsAction, zoom),
        meeting("Customer call", date(9, 14), 30, .needsAction, teams),
        meeting("Roadmap planning", date(9, 15), 60, .accepted, zoom),
        meeting("Coffee chat", date(9, 16, 30), 20, .tentative, meet),
        meeting("Acme standup", date(10, 9, 30), 15, .accepted, meet),
        meeting("Launch checklist", date(10, 11), 30, .accepted, zoom),
        meeting("Quarterly review", date(10, 14), 60, .needsAction, zoom),
    ]

    static let calendars = [
        CalendarChoice(id: "work", title: "Work", account: "sam@acme.example", colour: RGBA(hex: 0x3B82F6)),
        CalendarChoice(id: "team", title: "Team events", account: "sam@acme.example", colour: RGBA(hex: 0x10B981)),
        CalendarChoice(id: "home", title: "Personal", account: "iCloud", colour: RGBA(hex: 0xF59E0B)),
    ]

    static func model(granola: Bool = false) -> AppModel {
        let name = "\(appID).demo"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        let model = AppModel(defaults: defaults)
        var prefs = Prefs()
        prefs.answerInvites = true
        prefs.granola = granola
        model.pretend(prefs)
        model.gws = "/opt/homebrew/bin/gws"
        model.hasGranola = granola
        model.access = .granted
        model.calendarList = calendars
        model.chosen = ["work", "team"]
        model.meetings = meetings
        model.now = now
        model.opensAtLogin = true
        return model
    }
}
