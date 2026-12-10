// Pure meeting logic: no AppKit, no EventKit, covered by Tests/.
import Foundation

/// Your answer to an invite. The raw values are Google's `responseStatus`.
enum Answer: String { case accepted, declined, tentative, needsAction }

struct Meeting: Identifiable, Equatable {
    let uid: String        // iCal UID, shared by every instance of a series
    var title: String
    var start: Date
    var end: Date
    var answer: Answer?    // nil: nothing to answer (own event, no guests)
    var link: MeetingLink?
    var id: String { "\(uid)|\(Int(start.timeIntervalSince1970))" }
}

// MARK: - Days

func meetings(on day: Date, from all: [Meeting], calendar: Calendar) -> [Meeting] {
    guard let span = calendar.dateInterval(of: .day, for: day) else { return [] }
    return all.filter { $0.start < span.end && $0.end > span.start }
        .sorted { ($0.start, $0.end) < ($1.start, $1.end) }
}

/// One meeting seen through several calendars (yours and a shared one) is one meeting.
/// The copy that can be answered, then the one with a link, wins.
func unique(_ all: [Meeting]) -> [Meeting] {
    func worth(_ m: Meeting) -> Int { (m.answer == nil ? 0 : 2) + (m.link == nil ? 0 : 1) }
    var order: [String] = [], kept: [String: Meeting] = [:]
    for m in all {
        if let seen = kept[m.id] {
            if worth(m) > worth(seen) { kept[m.id] = m }
        } else {
            order.append(m.id)
            kept[m.id] = m
        }
    }
    return order.compactMap { kept[$0] }
}

/// Which of two meetings goes first, for the menu bar and the pop-up alike: the earlier start, then
/// the one with a link, then the accepted one, then the shorter one.
func goesFirst(_ a: Meeting, _ b: Meeting) -> Bool {
    func key(_ m: Meeting) -> (Date, Int, Int, Date) { (m.start, m.link == nil ? 1 : 0, m.answer == .accepted ? 0 : 1, m.end) }
    return key(a) < key(b)
}

/// The meeting the menu bar and the top card are about: the one running now,
/// else the next one today. Declined meetings never count.
func focusMeeting(_ all: [Meeting], now: Date, calendar: Calendar) -> Meeting? {
    let left = meetings(on: now, from: all, calendar: calendar)
        .filter { $0.end > now && $0.answer != .declined }
        .sorted(by: goesFirst)
    // Running: the latest to start.
    guard let latest = left.last(where: { $0.start <= now })?.start else { return left.first }
    return left.first { $0.start == latest }
}

/// Today's list: every meeting of the day in time order, the featured one included. A mark names
/// the one to look at: the featured meeting before it starts, and any meeting running now.
/// Declined meetings never count, so they are never marked.
func dayList(_ all: [Meeting], now: Date, calendar: Calendar) -> [(meeting: Meeting, mark: String?)] {
    let focus = focusMeeting(all, now: now, calendar: calendar)
    func left(_ date: Date) -> String { compactDuration(minutes: minutesUp(from: now, to: date)) }
    func mark(_ m: Meeting) -> String? {
        guard m.end > now, m.answer != .declined else { return nil }
        if m.start <= now { return "Now · \(left(m.end)) left" }
        return m.id == focus?.id ? "Next in \(left(m.start))" : nil
    }
    return meetings(on: now, from: all, calendar: calendar).map { ($0, mark($0)) }
}

// MARK: - Words

func minutesUp(from: Date, to: Date) -> Int {
    max(1, Int((to.timeIntervalSince(from) / 60).rounded(.up)))
}

/// The dial's form: two-digit minutes, so the big digits don't read as a decimal.
func durationText(minutes: Int) -> String {
    let (h, m) = (minutes / 60, minutes % 60)
    if h == 0 { return "\(m)m" }
    return m == 0 ? "\(h)h" : "\(h)h \(String(format: "%02d", m))m"
}

/// The menu bar's form: as short as it can be.
func compactDuration(minutes: Int) -> String {
    let (h, m) = (minutes / 60, minutes % 60)
    if h == 0 { return "\(m)m" }
    return m == 0 ? "\(h)h" : "\(h)h \(m)m"
}

/// About `limit` characters. A cut never ends on "+", "-" and the like.
func shortTitle(_ title: String, limit: Int = 14) -> String {
    let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard t.count > limit else { return t }
    var cut = Substring(t.prefix(limit))
    while let last = cut.last, last.isWhitespace || "+-–—|&/:,·([".contains(last) { cut = cut.dropLast() }
    return cut + "…"
}

enum MenuBarStyle: String { case titleAndTime, timeOnly }

enum MenuBarState: Equatable {
    case iconOnly
    case upcoming(title: String, time: String)
    case ongoing(title: String, time: String)
}

func menuBarState(_ all: [Meeting], now: Date, calendar: Calendar) -> MenuBarState {
    guard let m = focusMeeting(all, now: now, calendar: calendar) else { return .iconOnly }
    if m.start <= now {
        return .ongoing(title: shortTitle(m.title), time: compactDuration(minutes: minutesUp(from: now, to: m.end)))
    }
    return .upcoming(title: shortTitle(m.title), time: "in \(compactDuration(minutes: minutesUp(from: now, to: m.start)))")
}

func menuBarText(_ state: MenuBarState, style: MenuBarStyle) -> String {
    switch state {
    case .iconOnly: ""
    case .upcoming(let title, let time), .ongoing(let title, let time):
        style == .timeOnly ? time : "\(title) \(time)"
    }
}

/// What VoiceOver says: the whole title and whole words, whatever the menu bar shows.
func menuBarSpoken(_ all: [Meeting], now: Date, calendar: Calendar) -> String {
    guard let m = focusMeeting(all, now: now, calendar: calendar) else { return "No meetings left today" }
    if m.start <= now { return "\(m.title), \(compactDuration(minutes: minutesUp(from: now, to: m.end))) left" }
    return "\(m.title), starts in \(compactDuration(minutes: minutesUp(from: now, to: m.start)))"
}

// MARK: - Motion inputs

/// 0 = calm, 0.5 = amber from 10 minutes, 1 = hot from 1 minute. Each change takes 0.6 s
/// and never rests in between: the half-way blend is muddy.
func urgency(secondsLeft: Double) -> Double {
    func passed(_ mark: Double) -> Double { min(max((mark - secondsLeft) / 0.6, 0), 1) }
    return 0.5 * passed(600) + 0.5 * passed(60)
}

/// Join's weight: solid from ten minutes out, taller still from five. Each step takes half a second.
func joinPresence(secondsLeft: Double) -> (solid: Double, near: Double) {
    func passed(_ mark: Double) -> Double { min(max((mark - secondsLeft) / 0.5, 0), 1) }
    return (passed(600), passed(300))
}

/// How much of the countdown ring is left: five minutes round, refilled in 0.4 s for the last one.
func ringFraction(secondsLeft: Double) -> Double {
    let long = max(0, min(1, secondsLeft / 300))
    guard secondsLeft < 60 else { return long }
    let refill = min(1, (60 - secondsLeft) / 0.4)
    return long * (1 - refill) + max(0, secondsLeft / 60) * refill
}

/// What the middle of the dial says about the meeting it is counting.
struct Reading {
    let caption: String
    let value: Countdown
}

/// Before: time to go. At the start: "Now", then how late you are for five minutes. Then time left.
func reading(start: Date, end: Date, now: Date) -> Reading {
    let into = now.timeIntervalSince(start)
    if into < 0 { return Reading(caption: "Starts in", value: countdown(secondsLeft: -into)) }
    if into < 1.2 { return Reading(caption: "Starting", value: Countdown(text: "Now", previous: "Now", sinceChange: into)) }
    if into < 300 {
        func clock(_ s: Int) -> String { String(format: "+%d:%02d", s / 60, s % 60) }
        let s = Int(into)
        return Reading(caption: "Started", value: Countdown(text: clock(s), previous: clock(max(0, s - 1)),
                                                            sinceChange: into - Double(s)))
    }
    return Reading(caption: "Ends in", value: countdown(secondsLeft: max(0, end.timeIntervalSince(now))))
}

/// What the dial shows, what it is rolling from, and how long ago it changed.
struct Countdown: Equatable {
    let text, previous: String
    let sinceChange: Double
}

/// Whole minutes until the last five, then minutes and seconds.
func countdown(secondsLeft: Double) -> Countdown {
    let ticking = secondsLeft <= 300
    let unit: Double = ticking ? 1 : 60
    let n = max(1, Int((secondsLeft / unit).rounded(.up)))
    func words(_ n: Int) -> String {
        ticking ? String(format: "%d:%02d", n / 60, n % 60) : durationText(minutes: n)
    }
    // At the five minute mark the digits roll from the "6m" that was on screen.
    let previous = ticking && n == 300 ? durationText(minutes: 6) : words(n + 1)
    return Countdown(text: words(n), previous: previous, sinceChange: Double(n) * unit - secondsLeft)
}

/// Degrees clockwise from 3 o'clock: the day sweeps 300°, with the gap at the bottom.
func dialAngle(_ date: Date, in window: ClosedRange<Date>) -> Double {
    let part = date.timeIntervalSince(window.lowerBound) / window.upperBound.timeIntervalSince(window.lowerBound)
    return 120 + 300 * min(max(part, 0), 1)
}

// MARK: - Countdown pop-up

/// The next start worth a countdown: still ahead (so none after a sleep), not declined, not already
/// counted. Two in the same minute count once, for the one you can join.
func popTarget(_ all: [Meeting], now: Date, counted: Set<Date>) -> Meeting? {
    all.filter { $0.start > now && $0.answer != .declined && !counted.contains($0.start) }
        .min(by: goesFirst)
}

/// The digit on the drop: 3, 2, 1 before the start, 0 from it.
func popDigit(t: Double, lead: Int) -> Int { t < 0 ? min(lead, Int((-t).rounded(.up))) : 0 }

/// Seconds after the start at which it goes away by itself: buttons stay a minute.
func popEnd(hasLink: Bool) -> Double { hasLink ? 60 : 1.2 }

// MARK: - The day

/// Hours the dial covers: the chosen working day, stretched to fit outliers and "now".
func timelineWindow(_ today: [Meeting], now: Date, calendar: Calendar, hours base: ClosedRange<Int>) -> ClosedRange<Date> {
    let day = calendar.startOfDay(for: now)
    func hours(_ d: Date) -> Double { d.timeIntervalSince(day) / 3600 }
    let points = today.flatMap { [hours($0.start), hours($0.end)] } + [hours(now)]
    let lo = max(0, min(Double(base.lowerBound), points.min()!.rounded(.down)))
    let hi = min(24, max(Double(base.upperBound), points.max()!.rounded(.up)))
    return day.addingTimeInterval(lo * 3600)...day.addingTimeInterval(hi * 3600)
}

// MARK: - Layout

/// Meetings that overlap share the band: lane 0 or 1. A meeting alone gets the whole band (no entry).
func lanes(_ day: [Meeting]) -> [String: Int] {
    var out: [String: Int] = [:]
    var ends = [Date.distantPast, .distantPast]
    for m in day.sorted(by: { ($0.start, $0.end) < ($1.start, $1.end) }) {
        guard day.contains(where: { $0.id != m.id && $0.start < m.end && $0.end > m.start }) else { continue }
        // ponytail: two lanes; a third meeting at the same time shares the one that frees first
        let lane = ends[0] <= m.start ? 0 : ends[1] <= m.start ? 1 : ends[0] <= ends[1] ? 0 : 1
        out[m.id] = lane
        ends[lane] = m.end
    }
    return out
}

/// Height of the Today and Tomorrow lists when they have to scroll, nil when all of it fits.
/// The cut always lands inside a row, so it reads as "more below".
func listHeight(today: Int, tomorrow: Int) -> Double? {
    guard today + tomorrow > 5 else { return nil }
    let (header, row, limit) = (27.0, 32.0, 250.0)
    let first = today == 0 ? 0 : header + Double(today) * row
    let tops = (0..<today).map { header + Double($0) * row }
        + (0..<tomorrow).map { first + header + Double($0) * row }
    return tops.dropFirst().map { $0 + 24 }.last { $0 <= limit }
}
