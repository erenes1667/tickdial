// What the menu bar item, the panel and Settings show, and what they can do.
import AppKit
import EventKit
import Observation
import ServiceManagement

@Observable
final class AppModel {
    enum Access { case waiting, granted, denied }
    struct Pending { let id: String; let answer: Answer }
    struct Problem { let id: String; let answer: Answer; let message: String; let at: Double }
    /// The answer thumb's last journey, so it can spring from where it was.
    struct Move { let id: String; let from: Answer?; let at: Double }

    private(set) var prefs: Prefs
    var access = Access.waiting
    var meetings: [Meeting] = []
    var calendarList: [CalendarChoice] = []
    var chosen: Set<String> = []  // the calendars shown: your pick, else the likely ones
    var gws: String?            // the tool that writes answers, when found
    var hasGranola = false
    var welcoming = false       // the settings window is the first-run window
    var openAtLoginWanted = true
    var now = Date()
    var isOpen = false
    var lively = false          // something is travelling: draw at full rate
    var openedAt = 0.0          // animation clock
    var expanded: String?       // row showing its Join and RSVP
    var expandedAt = 0.0
    var collapsed: String?      // row on its way closed
    var collapsedAt = 0.0
    var hover: String?
    var saving: Pending?        // answer on its way to Google
    var move: Move?
    var problem: Problem?
    var opensAtLogin = SMAppService.mainApp.status == .enabled

    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored let store = EKEventStore()
    @ObservationIgnored var changed: () -> Void = {}
    @ObservationIgnored var showSettings: () -> Void = {}
    @ObservationIgnored var joined: (Meeting) -> Void = { _ in }
    /// The animation clock. The video renderer replaces it.
    @ObservationIgnored var clock: () -> Double = { Date().timeIntervalSinceReferenceDate }
    @ObservationIgnored private var intent: DispatchWorkItem?
    @ObservationIgnored private var intentRow: String?
    @ObservationIgnored private var settle: DispatchWorkItem?
    /// Answers just sent that the Mac's calendar hasn't synced back yet.
    @ObservationIgnored private var sent: [String: (answer: Answer, at: Date)] = [:]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        prefs = Prefs(defaults)
    }

    var calendar: Calendar { .autoupdatingCurrent }
    var focus: Meeting? { focusMeeting(meetings, now: now, calendar: calendar) }
    var answering: Bool { canAnswer(switchedOn: prefs.answerInvites, gws: gws) }
    var offersGranola: Bool { hasGranola && prefs.granola }
    func today(_ date: Date) -> [Meeting] { Tickdial.meetings(on: date, from: meetings, calendar: calendar) }
    func tomorrow(_ date: Date) -> [Meeting] {
        let day = calendar.date(byAdding: .day, value: 1, to: date)!
        return Tickdial.meetings(on: day, from: meetings, calendar: calendar)
            .filter { $0.start >= calendar.startOfDay(for: day) }
    }
    /// What the control shows: the answer on its way, else the saved one.
    func shownAnswer(_ meeting: Meeting) -> Answer? {
        saving?.id == meeting.id ? saving?.answer : meeting.answer
    }

    // MARK: settings

    /// Change a setting, keep it, and redraw.
    func update(_ change: (inout Prefs) -> Void) {
        change(&prefs)
        prefs.save(to: defaults)
        refresh()
    }

    /// The demo's settings, never written to disk.
    func pretend(_ prefs: Prefs) { self.prefs = prefs }

    func pick(_ id: String, _ on: Bool) {
        var picked = chosen
        if on { picked.insert(id) } else { picked.remove(id) }
        update { $0.calendars = picked.sorted() }
    }

    /// The welcome window's Done: from now on Tickdial starts normally.
    func finishWelcome() {
        update { $0.calendars = chosen.sorted() }
        setOpensAtLogin(openAtLoginWanted)
        defaults.set(true, forKey: "turnedOnOpenAtLogin")
        defaults.set(true, forKey: "welcomed")
        welcoming = false
    }

    // MARK: panel

    func opened() {
        openedAt = clock()
        isOpen = true
        quicken()
    }

    private func quicken() {
        lively = true
        settle?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.lively = false }
        settle = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }

    func closed() {
        intent?.cancel()
        isOpen = false
        (expanded, collapsed, hover, problem, move) = (nil, nil, nil, nil, nil)
    }

    func expand(_ id: String?) {
        guard id != expanded else { return }
        intent?.cancel()
        (collapsed, collapsedAt) = (expanded, clock())
        (expanded, expandedAt) = (id, clock())
        if problem?.id != id { problem = nil }
        quicken()
    }

    /// Hover opens a row after a dwell, so rows don't jump under a pointer on its way elsewhere.
    func hoverRow(_ id: String) {
        intent?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.expand(id) }
        (intent, intentRow) = (work, id)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    func leftRow(_ id: String) {
        if intentRow == id { intent?.cancel() }
    }

    // MARK: calendar

    func requestAccess() {
        store.requestFullAccessToEvents { [self] _, _ in
            DispatchQueue.main.async {
                self.store.reset()
                self.refresh()
            }
        }
    }

    func refresh(now date: Date = Date()) {
        now = date
        defer { changed() }
        gws = gwsPath(chosen: prefs.gwsPath)
        hasGranola = NSWorkspace.shared.urlForApplication(withBundleIdentifier: granolaBundleID) != nil
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: break
        case .notDetermined: access = .waiting; meetings = []; return
        default: access = .denied; meetings = []; return
        }
        access = .granted
        calendarList = calendarChoices(store)
        chosen = Set(prefs.calendars ?? suggestedCalendars(store))
        let calendars = store.calendars(for: .event).filter { chosen.contains($0.calendarIdentifier) }
        meetings = loadMeetings(store, calendars, me: prefs.googleCalendar, now: date).map { m in
            guard let mine = sent[m.id] else { return m }
            if m.answer == mine.answer || Date().timeIntervalSince(mine.at) > 600 { sent[m.id] = nil; return m }
            var m = m
            m.answer = mine.answer
            return m
        }
    }

    // MARK: actions

    func respond(_ meeting: Meeting, _ answer: Answer) {
        guard saving == nil, meeting.answer != answer, answering, let gws else { return }
        move = Move(id: meeting.id, from: meeting.answer, at: clock())
        saving = Pending(id: meeting.id, answer: answer)
        problem = nil
        quicken()
        let calendarID = prefs.answerCalendar
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try sendRSVP(meeting, answer, gws: gws, calendar: calendarID) }
            DispatchQueue.main.async { [self] in
                saving = nil
                switch result {
                case .success:
                    sent[meeting.id] = (answer, Date())
                    store.refreshSourcesIfNecessary()
                    refresh()
                case .failure(let error):
                    move = Move(id: meeting.id, from: answer, at: clock())   // thumb springs back
                    problem = Problem(id: meeting.id, answer: answer,
                                      message: (error as? RSVPError)?.message ?? error.localizedDescription,
                                      at: clock())
                }
            }
        }
    }

    /// The dry run passes its own opener, so it walks the same path as the button.
    func openMeeting(_ meeting: Meeting, open: (URL) -> Bool = { NSWorkspace.shared.open($0) }) {
        guard let link = meeting.link else { return }
        join(link, open: open)
        joined(meeting)
    }

    func startGranola(_ meeting: Meeting) {
        NSWorkspace.shared.open(granolaLink(uid: meeting.uid, start: meeting.start))
    }

    /// Granola first, so the meeting window ends up in front.
    func joinWithGranola(_ meeting: Meeting) {
        startGranola(meeting)
        openMeeting(meeting)
    }

    func setOpensAtLogin(_ on: Bool) {
        do { try on ? SMAppService.mainApp.register() : SMAppService.mainApp.unregister() }
        catch { NSLog("Open at login failed: \(error)") }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
    }
}
