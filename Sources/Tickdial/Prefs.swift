// What you chose in Settings, kept in UserDefaults.
import Foundation

struct Prefs: Equatable {
    var calendars: [String]?        // nil: never picked, so all but holidays and birthdays
    var menuBarStyle = MenuBarStyle.titleAndTime
    var dayStart = 9                // the hours the day ring covers
    var dayEnd = 18
    var answerInvites = false       // Yes / No / Maybe, written with the gws tool
    var googleCalendar = ""         // empty: the primary calendar
    var gwsPath = ""                // empty: look in the usual places
    var granola = true              // Granola buttons, when Granola is installed
    var popUp = true                // the countdown pop-up under the menu bar
    var popSeconds = 3              // 3 or 5

    var answerCalendar: String {
        let chosen = googleCalendar.trimmingCharacters(in: .whitespacesAndNewlines)
        return chosen.isEmpty ? "primary" : chosen
    }
    var hours: ClosedRange<Int> {
        let start = min(max(dayStart, 0), 23)
        return start...min(max(dayEnd, start + 1), 24)
    }

    init() {}

    /// The end moves along, so Settings never shows a day that ends before it starts.
    mutating func setDayStart(_ hour: Int) {
        dayStart = hour
        dayEnd = max(dayEnd, hour + 1)
    }

    init(_ d: UserDefaults) {
        calendars = d.stringArray(forKey: "calendars")
        menuBarStyle = d.string(forKey: "menuBarStyle").flatMap(MenuBarStyle.init) ?? menuBarStyle
        dayStart = d.object(forKey: "dayStart") == nil ? dayStart : d.integer(forKey: "dayStart")
        dayEnd = d.object(forKey: "dayEnd") == nil ? dayEnd : d.integer(forKey: "dayEnd")
        answerInvites = d.bool(forKey: "answerInvites")
        googleCalendar = d.string(forKey: "googleCalendar") ?? ""
        gwsPath = d.string(forKey: "gwsPath") ?? ""
        granola = d.object(forKey: "granola") == nil ? granola : d.bool(forKey: "granola")
        popUp = d.object(forKey: "popUp") == nil ? popUp : d.bool(forKey: "popUp")
        popSeconds = d.integer(forKey: "popSeconds") == 5 ? 5 : 3
    }

    func save(to d: UserDefaults) {
        d.set(calendars, forKey: "calendars")
        d.set(menuBarStyle.rawValue, forKey: "menuBarStyle")
        d.set(dayStart, forKey: "dayStart")
        d.set(dayEnd, forKey: "dayEnd")
        d.set(answerInvites, forKey: "answerInvites")
        d.set(googleCalendar, forKey: "googleCalendar")
        d.set(gwsPath, forKey: "gwsPath")
        d.set(granola, forKey: "granola")
        d.set(popUp, forKey: "popUp")
        d.set(popSeconds, forKey: "popSeconds")
    }
}
