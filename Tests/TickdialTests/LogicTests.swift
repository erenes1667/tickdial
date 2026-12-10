import Foundation
import Testing
@testable import Tickdial

let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    return c
}()

/// "04 17:41:30" -> 2026-12-04T17:41:30Z
func t(_ s: String) -> Date {
    let full = s.count == 8 ? "2026-12-\(s):00" : "2026-12-\(s)"
    return ISO8601DateFormatter().date(from: full.replacingOccurrences(of: " ", with: "T") + "Z")!
}

func meeting(_ title: String, _ start: String, _ end: String, _ answer: Answer? = .accepted, link: MeetingLink? = nil) -> Meeting {
    Meeting(uid: title, title: title, start: t(start), end: t(end), answer: answer, link: link)
}

// MARK: menu bar

@Test func countdownToTheNextMeetingToday() {
    let m = [meeting("Quarterly planning review", "04 19:00", "04 19:45", .needsAction)]
    #expect(menuBarState(m, now: t("04 17:41:30"), calendar: utc)
        == .upcoming(title: "Quarterly plan…", time: "in 1h 19m"))
}

@Test func titlesAreAboutFourteenCharactersAndNeverEndOnAJoiner() {
    #expect(shortTitle(" Design review ") == "Design review")
    #expect(shortTitle("Acme standup!!") == "Acme standup!!")   // exactly fourteen stays whole
    #expect(shortTitle("Sam + Priya + Leo + Nina") == "Sam + Priya…")
    #expect(shortTitle("Kickoff call - Acme") == "Kickoff call…")   // the 14th character is the dash
}

@Test func duringAMeetingShowsOnlyTheTimeLeft() {
    let m = [meeting("Standup", "04 16:45", "04 17:32"), meeting("Later", "04 19:00", "04 19:45")]
    #expect(menuBarState(m, now: t("04 16:50"), calendar: utc) == .ongoing(title: "Standup", time: "42m"))
}

@Test func theShortestTimeForm() {
    #expect(compactDuration(minutes: 1) == "1m")
    #expect(compactDuration(minutes: 42) == "42m")
    #expect(compactDuration(minutes: 60) == "1h")
    #expect(compactDuration(minutes: 65) == "1h 5m")
    #expect(compactDuration(minutes: 232) == "3h 52m")
}

@Test func timeOnlyDropsTheTitle() {
    let state = MenuBarState.ongoing(title: "Standup", time: "42m")
    #expect(menuBarText(state, style: .titleAndTime) == "Standup 42m")
    #expect(menuBarText(state, style: .timeOnly) == "42m")
    #expect(menuBarText(.upcoming(title: "Standup", time: "in 5m"), style: .timeOnly) == "in 5m")
    #expect(menuBarText(.iconOnly, style: .timeOnly) == "")
}

@Test func voiceOverStillHearsWholeSentences() {
    let m = [meeting("Sam + Priya + Leo + Nina", "04 16:45", "04 17:32")]
    #expect(menuBarSpoken(m, now: t("04 16:50"), calendar: utc) == "Sam + Priya + Leo + Nina, 42m left")
    #expect(menuBarSpoken(m, now: t("04 16:40"), calendar: utc) == "Sam + Priya + Leo + Nina, starts in 5m")
    #expect(menuBarSpoken([], now: t("04 16:40"), calendar: utc) == "No meetings left today")
}

@Test func nothingLeftTodayIsIconOnlyEvenWithMeetingsTomorrow() {
    let m = [meeting("Standup", "04 16:45", "04 17:15"), meeting("Tomorrow", "05 17:00", "05 17:45")]
    #expect(menuBarState(m, now: t("04 17:15"), calendar: utc) == .iconOnly)
}

@Test func declinedMeetingsDoNotCountAsLeft() {
    let m = [meeting("Skipped", "04 19:00", "04 19:45", .declined)]
    #expect(menuBarState(m, now: t("04 17:00"), calendar: utc) == .iconOnly)
}

// MARK: the Today list

private func today(_ all: [Meeting], at now: String) -> [String] {
    dayList(all, now: t(now), calendar: utc).map { "\($0.meeting.title): \($0.mark ?? "-")" }
}

@Test func todayListsTheWholeDayAndMarksTheNextMeeting() {
    let m = [meeting("Late", "04 21:30", "04 22:00"), meeting("Standup", "04 16:45", "04 17:00"),
             meeting("Review", "04 19:00", "04 19:45"), meeting("Tomorrow", "05 09:00", "05 09:30")]
    #expect(today(m, at: "04 17:24") == ["Standup: -", "Review: Next in 1h 36m", "Late: -"])
}

@Test func aRunningMeetingReadsNowAndNothingElseReadsNext() {
    let m = [meeting("Review", "04 19:00", "04 19:45"), meeting("Late", "04 21:30", "04 22:00")]
    #expect(today(m, at: "04 19:03") == ["Review: Now · 42m left", "Late: -"])
}

@Test func aMeetingRunningBesideTheFeaturedOneAlsoReadsNow() {
    let m = [meeting("Workshop", "04 18:00", "04 20:00"), meeting("Review", "04 19:00", "04 19:45")]
    #expect(focusMeeting(m, now: t("04 19:15"), calendar: utc)?.title == "Review")
    #expect(today(m, at: "04 19:15") == ["Workshop: Now · 45m left", "Review: Now · 30m left"])
}

@Test func aDeclinedMeetingIsListedButNeverMarked() {
    let m = [meeting("Skipped", "04 19:00", "04 20:00", .declined), meeting("Review", "04 19:30", "04 19:45")]
    #expect(today(m, at: "04 19:10") == ["Skipped: -", "Review: Next in 20m"])
}

@Test func theDialKeepsTwoDigitMinutes() {
    #expect(durationText(minutes: 1) == "1m")
    #expect(durationText(minutes: 60) == "1h")
    #expect(durationText(minutes: 68) == "1h 08m")   // "1h 8m" reads as 1.8m at 80 points
}

// MARK: several calendars

@Test func theSameMeetingOnTwoCalendarsShowsOnce() {
    let zoom = meetingLink(url: "https://zoom.us/j/1", location: nil, notes: nil)
    let shared = meeting("Review", "04 19:00", "04 19:45", nil, link: zoom)
    let mine = meeting("Review", "04 19:00", "04 19:45", .needsAction, link: zoom)
    let other = meeting("Other", "04 20:00", "04 20:30")
    #expect(unique([shared, other, mine]) == [mine, other])   // the copy you can answer wins
    #expect(unique([mine, shared]) == [mine])
}

// MARK: the day ring

@Test func timelineCoversTheChosenHoursAndStretchesForOutliers() {
    #expect(timelineWindow([], now: t("04 15:00"), calendar: utc, hours: 9...18) == t("04 09:00")...t("04 18:00"))
    #expect(timelineWindow([], now: t("04 15:00"), calendar: utc, hours: 12...22) == t("04 12:00")...t("04 22:00"))
    let late = [meeting("Late", "04 22:30", "04 23:15")]
    #expect(timelineWindow(late, now: t("04 07:10"), calendar: utc, hours: 9...18) == t("04 07:00")...t("05 00:00"))
}

// MARK: settings

@Test func settingsSurviveARoundTrip() {
    let name = "tickdial.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }

    let fresh = Prefs(defaults)
    #expect(fresh.calendars == nil)   // never picked: the likely calendars are used
    #expect(fresh.menuBarStyle == .titleAndTime)
    #expect((fresh.dayStart, fresh.dayEnd) == (9, 18))
    #expect(!fresh.answerInvites && fresh.granola)

    var chosen = fresh
    chosen.calendars = []
    chosen.menuBarStyle = .timeOnly
    (chosen.dayStart, chosen.dayEnd) = (12, 22)
    chosen.answerInvites = true
    chosen.googleCalendar = "me@acme.example"
    chosen.gwsPath = "/opt/gws"
    chosen.granola = false
    chosen.save(to: defaults)
    #expect(Prefs(defaults) == chosen)
}

@Test func movingTheStartPastTheEndMovesTheEndAlong() {
    var prefs = Prefs()
    prefs.setDayStart(10)
    #expect((prefs.dayStart, prefs.dayEnd) == (10, 18))
    prefs.setDayStart(20)
    #expect((prefs.dayStart, prefs.dayEnd) == (20, 21))
}

@Test func aDayEndThatIsNotAfterItsStartIsRepaired() {
    let name = "tickdial.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name)!
    defer { defaults.removePersistentDomain(forName: name) }
    defaults.set(18, forKey: "dayStart")
    defaults.set(9, forKey: "dayEnd")
    #expect(Prefs(defaults).hours == 18...19)
}

@Test func thePopUpPicksTheNextStartYouHaveNotDeclinedAndCountsToZero() {
    let now = Demo.date(9, 11, 59)
    let declined = Demo.meeting("No", Demo.date(9, 12), 30, .declined, Demo.zoom)
    let noLink = Demo.meeting("Lunch", Demo.date(9, 12), 30, nil, nil)
    let call = Demo.meeting("Call", Demo.date(9, 12), 30, .accepted, Demo.zoom)
    #expect(popTarget([declined, noLink, call], now: now, counted: [])?.id == call.id)
    #expect(popTarget([declined, noLink, call], now: now, counted: [call.start]) == nil)
    #expect(popTarget([call], now: Demo.date(9, 12), counted: []) == nil)

    #expect([-3, -2.01, -2, -1, -0.01, 0, 5].map { popDigit(t: $0, lead: 3) } == [3, 3, 2, 1, 1, 0, 0])
    #expect(popDigit(t: -3.4, lead: 3) == 3)
    #expect(popEnd(hasLink: true) == 60 && popEnd(hasLink: false) < 2)
}

@Test func thePopUpIsOnFromThreeSecondsUnlessYouSayOtherwise() {
    let name = "tickdial.tests.pop"
    let d = UserDefaults(suiteName: name)!
    d.removePersistentDomain(forName: name)
    #expect(Prefs(d).popUp && Prefs(d).popSeconds == 3)
    var p = Prefs(d)
    (p.popUp, p.popSeconds) = (false, 5)
    p.save(to: d)
    #expect(Prefs(d) == p)
    d.removePersistentDomain(forName: name)
}

@Test func theMenuBarAndThePopUpPickTheSameOfTwoInOneMinute() {
    let invite = Demo.meeting("Invite", Demo.date(9, 12), 60, .needsAction, Demo.zoom)
    let standup = Demo.meeting("Standup", Demo.date(9, 12), 15, .accepted, Demo.zoom)
    let calendar = Calendar.autoupdatingCurrent
    for list in [[invite, standup], [standup, invite]] {
        #expect(popTarget(list, now: Demo.date(9, 11, 59), counted: [])?.id == standup.id)
        #expect(focusMeeting(list, now: Demo.date(9, 11, 59), calendar: calendar)?.id == standup.id)
        #expect(focusMeeting(list, now: Demo.date(9, 12, 5), calendar: calendar)?.id == standup.id)
    }
    // A link beats an acceptance without one.
    let room = Demo.meeting("Room", Demo.date(9, 12), 15, .accepted, nil)
    #expect(popTarget([room, invite], now: Demo.date(9, 11), counted: [])?.id == invite.id)
    #expect(focusMeeting([room, invite], now: Demo.date(9, 11), calendar: calendar)?.id == invite.id)
}
