// The popover: one continuous object, no cards. Mood background, the day dial, the
// meeting, Join, one sliding answer control, then all of today and tomorrow.
// Width 380, edges at 20 / 360. Type: 11 / 13 / 17 / display.
// Drawn as a pure function of (model, Moment); see Motion.swift.
import SwiftUI

extension Color {
    init(_ c: RGBA) { self.init(.sRGB, red: c.r, green: c.g, blue: c.b, opacity: c.a) }
}

let popoverWidth: CGFloat = 380

/// The icons of the meeting apps installed on this Mac, loaded once.
private let serviceIcons: [Service: CGImage] = [
    .zoom: appIcon("us.zoom.xos"), .teams: appIcon("com.microsoft.teams2", "com.microsoft.teams"),
].compactMapValues { $0 }
private let granolaIcon = appIcon(granolaBundleID)

private func clockText(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
private func span(_ m: Meeting) -> String { (m.start..<m.end).formatted(date: .omitted, time: .shortened) }
private func words(_ a: Answer?) -> String {
    switch a {
    case .accepted: "You said Yes"
    case .declined: "You said No"
    case .tentative: "You said Maybe"
    case .needsAction: "Not answered"
    case nil: "Your own event"
    }
}
let answerChoices: [(String, Answer)] = [("Yes", .accepted), ("No", .declined), ("Maybe", .tentative)]

/// The live popover: the same scene, redrawn every frame while it is open.
struct PopoverView: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Full rate while something is travelling, 30 frames a second when only the slow motion is left.
        TimelineView(.animation(minimumInterval: model.lively ? nil : 1.0 / 30, paused: !model.isOpen)) { time in
            let t = time.date.timeIntervalSinceReferenceDate
            PopoverScene(model: model, moment: Moment(now: time.date, clock: t, opened: model.openedAt, still: reduceMotion))
        }
    }
}

struct PopoverScene: View {
    let model: AppModel
    let moment: Moment
    var scrolls = true      // the renderer can't draw a ScrollView
    @Environment(\.colorScheme) private var scheme
    private var skin: Skin { scheme == .dark ? .dark : .light }

    private var focus: Meeting? { focusMeeting(model.meetings, now: moment.now, calendar: model.calendar) }

    /// Cool, amber at 10 minutes, hot at 1 and for the first five minutes in; then cool again.
    private var mood: Double {
        guard model.access == .granted, let focus else { return 0 }
        let into = moment.now.timeIntervalSince(focus.start)
        if into < 0 { return urgency(secondsLeft: -into) }
        return max(0, 1 - max(0, into - 300) / 20)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        let accent = skin.accent(urgency: mood)
        let arrive = moment.spring(since: moment.opened, response: 0.38, damping: 0.75)
        VStack(spacing: 0) {
            header
            if model.access == .granted && !model.chosen.isEmpty { day(accent) } else { accessPanel }
            footer
        }
        .padding(.horizontal, 20)
        .frame(width: popoverWidth)
        .foregroundStyle(Color(skin.text))
        .background(Backdrop(skin: skin, mood: mood, moment: moment))
        .clipShape(shape)
        .overlay(shape.strokeBorder(LinearGradient(
            colors: [Color(skin.rim), Color(skin.rim.opacity(0.14)), Color(skin.rim.opacity(0.3))],
            startPoint: .top, endPoint: .bottom), lineWidth: 1))
        // It drops out of the menu bar rather than appearing.
        .scaleEffect(moment.still ? 1 : 0.96 + 0.04 * arrive, anchor: .top)
        .offset(y: moment.still ? 0 : -12 * (1 - arrive))
        .opacity(min(1, arrive * 2))
    }

    private var header: some View {
        Text(moment.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color(skin.secondary))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 16)
            .padding(.bottom, 4)
            .enters(moment, 0)
            .zIndex(1)   // stays above the light that floods out of the dial
    }

    @ViewBuilder private func day(_ accent: RGBA) -> some View {
        let focus = focus
        let listed = dayList(model.meetings, now: moment.now, calendar: model.calendar)
        let today = listed.map(\.meeting)
        let marks = Dictionary(listed.compactMap { row in row.mark.map { (row.meeting.id, $0) } },
                               uniquingKeysWith: { first, _ in first })
        let tomorrow = model.tomorrow(moment.now)
        let next = tomorrow.first { $0.answer != .declined }
        let move = focus.flatMap { f in model.move?.id == f.id ? model.move : nil }

        Dial(meetings: today, focus: focus,
             window: timelineWindow(today, now: moment.now, calendar: model.calendar, hours: model.prefs.hours),
             reading: focus.map { reading(start: $0.start, end: $0.end, now: moment.now) }
                ?? Reading(caption: today.isEmpty ? "Nothing today" : "Done for today",
                           value: Countdown(text: "Free", previous: "Free", sinceChange: 9)),
             footnote: focus != nil ? nil : next.map { "until \(clockText($0.start)) tomorrow" } ?? "tomorrow too",
             wipe: move.map { Wipe(from: $0.from, progress: moment.spring(since: $0.at, response: 0.45, damping: 1)) },
             focusAnswer: focus.flatMap(model.shownAnswer),
             moment: moment, skin: skin, accent: accent)
            .background { burst }
            .frame(width: popoverWidth - 40)

        if let focus {
            title(focus.title, "\(span(focus))  ·  \(words(model.shownAnswer(focus)))")
            join(focus, accent: accent)
                .enters(moment, 0.12)
            if model.offersGranola {
                granola(focus)
                    .padding(.top, 8)
                    .enters(moment, 0.14)
            }
            answers(focus, height: 36)
                .padding(.top, 12)   // a hurried click on Join must not answer the invite
                .padding(.bottom, 8)
                .enters(moment, 0.16)
        }

        let lists = VStack(spacing: 0) {
            if !today.isEmpty { section("Today", today, from: 0, accent: accent, marks: marks) }
            section("Tomorrow", tomorrow, from: today.count, accent: accent)
        }
        .padding(.horizontal, 8)   // room for the hover fill inside the clip
        // The window grows with an open row, so its answer never hides below the fold.
        Group {
            if let base = listHeight(today: today.count, tomorrow: tomorrow.count) {
                let height = CGFloat(base) + (today + tomorrow).reduce(0) { $0 + opened($1).height }
                let fade = LinearGradient(stops: [.init(color: .black, location: 0),
                                                  .init(color: .black, location: 1 - 14 / height),
                                                  .init(color: .clear, location: 1)],
                                          startPoint: .top, endPoint: .bottom)
                if scrolls {
                    ScrollViewReader { list in
                        ScrollView { lists.padding(.bottom, 24) }
                            .scrollIndicators(.never)
                            .frame(height: height)
                            .mask(fade)
                            // A long day opens with the featured meeting in view, not cut off below.
                            .onChange(of: model.openedAt, initial: true) {
                                if let focus, let i = today.firstIndex(where: { $0.id == focus.id }), i > 4 {
                                    list.scrollTo(focus.id, anchor: .center)
                                }
                            }
                    }
                } else {
                    lists.fixedSize(horizontal: false, vertical: true)
                        .frame(height: height, alignment: .top)
                        .clipped()
                        .mask(fade)
                }
            } else {
                lists
            }
        }
        .padding(.horizontal, -8)
    }

    /// The moment it starts: the countdown ring flies outward and light swells behind it, once,
    /// and both are gone before they reach any words.
    @ViewBuilder private var burst: some View {
        if let focus, !moment.still {
            let into = moment.now.timeIntervalSince(focus.start)
            if into >= 0 && into < 0.6 {
                let accent = skin.fill(urgency: 1)
                let out = 1 - pow(1 - into / 0.6, 3)
                ZStack {
                    Circle()
                        .fill(RadialGradient(colors: [Color(accent.opacity(0.45)), Color(accent.opacity(0))],
                                             center: .center, startRadius: 0, endRadius: 122))
                        .frame(width: 244, height: 244)
                        .opacity(1 - out)
                    Circle()
                        .stroke(Color(accent.opacity(1 - out)), lineWidth: 18 * (1 - out) + 1)
                        .frame(width: 2 * Dial.ring + 44 * out, height: 2 * Dial.ring + 44 * out)
                }
                .frame(width: 0, height: 0)
                .position(Dial.centre)
                .allowsHitTesting(false)
            }
        }
    }

    /// How far a row is open (with spring overshoot), the height that takes and how visible its
    /// controls are. Opening: height first, then controls. Closing: controls first, then height.
    private func opened(_ meeting: Meeting) -> (part: Double, height: CGFloat, reveal: Double) {
        let part, reveal: Double
        if model.expanded == meeting.id {
            part = moment.spring(since: model.expandedAt, response: 0.35, damping: 0.9)
            reveal = (moment.clock - model.expandedAt - 0.04) / 0.12
        } else if model.collapsed == meeting.id {
            part = 1 - moment.spring(since: model.collapsedAt, response: 0.24, damping: 1)
            reveal = 1 - (moment.clock - model.collapsedAt) / 0.1
        } else {
            return (0, 0, 0)
        }
        // The featured meeting is answered in the card above; its row only offers Join.
        let above = meeting.id == focus?.id
        let plain = above || meeting.end <= moment.now || meeting.answer == nil || !model.answering
        let full: CGFloat = (plain ? 34 : 74) + (!above && model.problem?.id == meeting.id ? 36 : 0)
        return (part, full * min(1.05, max(0, part)), min(1, max(0, reveal)))
    }

    private func title(_ name: String, _ line: String) -> some View {
        VStack(spacing: 4) {
            Text(name)
                .font(.system(size: 17, weight: .semibold))
                .tracking(-0.3)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Text(line)
                .font(.system(size: 13).monospacedDigit())
                .foregroundStyle(Color(skin.secondary))
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
        .padding(.bottom, 10)
        .enters(moment, 0.08)
        .accessibilityElement(children: .combine)
    }

    // MARK: Join

    /// Presence grows with the clock: a quiet wash while it is far off, solid and taller from
    /// ten minutes, breathing in the last five, and at the start it jumps and sends rings out.
    private func join(_ meeting: Meeting, accent: RGBA) -> some View {
        let into = moment.now.timeIntervalSince(meeting.start)
        let (solid, near) = joinPresence(secondsLeft: -into)
        let started = into < 0 ? 0 : moment.still ? 1 : moment.spring(since: moment.clock - into, response: 0.35, damping: 0.55)
        let breathing = into >= -300 && into < 300 && !moment.still
        // Locked to the clock, so each swell lands on a tick: every two seconds, every one at the end.
        let wave = breathing ? 0.5 + 0.5 * cos(into * 2 * .pi / (into >= -60 && into < 0 ? 1 : 2)) : 0
        let fill = skin.fill(urgency: mood)
        return Group {
            if let link = meeting.link {
                Button { model.openMeeting(meeting) } label: {
                    JoinKey(label: into >= 0 ? "Join now" : joinLabel(link.service), service: link.service,
                            height: 44 + 4 * solid + 2 * near + 2 * started,
                            solid: solid, fill: fill, accent: accent, skin: skin)
                        .background {
                            if into >= 0 && into < 1.5 && !moment.still {   // three rings, one at a time
                                let p = into.truncatingRemainder(dividingBy: 0.5) / 0.5
                                let out = 1 - pow(1 - p, 3)
                                RoundedRectangle(cornerRadius: 19 + 7 * out, style: .continuous)
                                    .stroke(Color(fill.opacity(0.9 * (1 - p))), lineWidth: 2.5)
                                    .padding(-7 * out)
                            }
                        }
                        .shadow(color: Color(fill.opacity(breathing && scheme == .dark ? 0.2 + 0.4 * wave : 0)),
                                radius: 8 + 16 * wave)
                        .scaleEffect(1 + 0.025 * wave)
                }
                .buttonStyle(PressStyle(hovered: model.hover == "join"))
                .contentShape(.focusEffect, RoundedRectangle(cornerRadius: 19, style: .continuous))
                .onHover { model.hover = $0 ? "join" : nil }
                .keyboardShortcut(.defaultAction)
            } else {
                Text("No meeting link on this invite")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(skin.secondary))
            }
        }
        .frame(height: 52)   // one slot, so nothing below moves as the key grows
    }

    // MARK: Granola

    /// Quiet next to Join: a note for this meeting, or join and take the note in one click.
    private func granola(_ meeting: Meeting) -> some View {
        HStack(spacing: 8) {
            if meeting.link == nil {
                quiet("Start Granola note", key: "note") { model.startGranola(meeting) }
            } else {
                quiet("Granola note", key: "note") { model.startGranola(meeting) }
                quiet("Join + Granola", key: "both") { model.joinWithGranola(meeting) }
            }
        }
    }

    private func quiet(_ label: String, key: String, action: @escaping () -> Void) -> some View {
        let shape = Capsule(style: .circular)
        return Button(action: action) {
            HStack(spacing: 7) {
                if let granolaIcon {
                    Image(decorative: granolaIcon, scale: 1).resizable().frame(width: 18, height: 18)
                } else {
                    Image(systemName: "note.text").font(.system(size: 12, weight: .semibold))
                }
                Text(label).font(.system(size: 13, weight: .medium))
            }
            .frame(maxWidth: .infinity)
            .frame(height: 32)
            .background(shape.fill(Color(model.hover == key ? skin.hairline : skin.glass)))
            .overlay(shape.strokeBorder(Color(skin.hairline), lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(PressStyle(hovered: false))
        .contentShape(.focusEffect, shape)
        .onHover { model.hover = $0 ? key : nil }
    }

    // MARK: answer

    @ViewBuilder private func answers(_ meeting: Meeting, height: CGFloat) -> some View {
        if model.answering, let shown = model.shownAnswer(meeting) {
            let move = model.move?.id == meeting.id ? model.move : nil
            let problem = model.problem?.id == meeting.id ? model.problem : nil
            let since = problem.map { moment.clock - $0.at } ?? 9
            VStack(alignment: .leading, spacing: 6) {
                AnswerControl(
                    shown: shown, from: move?.from ?? shown,
                    progress: move.map { moment.spring(since: $0.at, response: 0.32, damping: 0.88) } ?? 1,
                    saving: model.saving?.id == meeting.id, clock: moment.clock,
                    height: height, skin: skin, hover: model.hover, id: meeting.id,
                    onHover: { model.hover = $0 },
                    onPick: { model.respond(meeting, $0) })
                .offset(x: since < 0.8 && !moment.still ? 7 * sin(since * 34) * exp(-since * 5) : 0)
                if let problem {
                    let choice = answerChoices.first { $0.1 == problem.answer }?.0 ?? "Answer"
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(choice) not saved. Click \(choice) to try again.")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(Color(skin.error))
                        Text(problem.message)
                            .font(.system(size: 11))
                            .foregroundStyle(Color(skin.secondary))
                            .lineLimit(2)
                    }
                }
            }
        }
    }

    // MARK: the days

    private func section(_ title: String, _ items: [Meeting], from index: Int, accent: RGBA,
                         marks: [String: String] = [:]) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.4)
                    .foregroundStyle(Color(skin.tertiary))
                    .accessibilityAddTraits(.isHeader)
                Rectangle().fill(Color(skin.hairline)).frame(height: 1)
            }
            .padding(.top, 12)
            .padding(.bottom, 2)
            if items.isEmpty {
                Text("No meetings")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(skin.tertiary))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 32)
            }
            ForEach(Array(items.enumerated()), id: \.element.id) { i, meeting in
                row(meeting, mark: marks[meeting.id], accent: accent)
                    .enters(moment, 0.2 + Double(index + i) * 0.012)
            }
        }
        .enters(moment, 0.2 + Double(index) * 0.012)
    }

    private func status(_ meeting: Meeting) -> (String, RGBA) {
        if model.saving?.id == meeting.id { return ("Saving", skin.secondary) }
        if model.problem?.id == meeting.id { return ("Not saved", skin.error) }
        if meeting.end <= moment.now { return ("Ended", skin.tertiary) }
        switch meeting.answer {
        case .accepted: return ("Yes", skin.tertiary)
        case .tentative: return ("Maybe", skin.tertiary)
        case .declined: return ("Declined", skin.tertiary)
        case .needsAction: return model.answering ? ("Answer", skin.text) : ("Invited", skin.tertiary)
        case nil: return ("", skin.tertiary)
        }
    }

    /// `mark` is "Next in 5m" or "Now · 12m left": it takes the status's place and the row
    /// wears the urgency colour. A save in flight, or a failed one, still speaks first.
    private func row(_ meeting: Meeting, mark: String?, accent: RGBA) -> some View {
        let ended = meeting.end <= moment.now
        let declined = meeting.answer == .declined
        let dim = ended || declined
        let (open, detail, reveal) = opened(meeting)
        let unsaved = model.saving?.id == meeting.id || model.problem?.id == meeting.id
        let featured = meeting.id == focus?.id
        let (word, wordColour) = mark.flatMap { unsaved ? nil : ($0, skin.ink(urgency: mood)) } ?? status(meeting)
        return VStack(spacing: 0) {
            Button { model.expand(model.expanded == meeting.id ? nil : meeting.id) } label: {
                HStack(spacing: 10) {
                    Swatch(answer: meeting.answer, colour: mark != nil ? accent : dim ? skin.tertiary : skin.secondary)
                    Text(clockText(meeting.start))
                        .font(.system(size: 13).monospacedDigit())
                        .foregroundStyle(Color(mark != nil ? skin.text : dim ? skin.tertiary : skin.secondary))
                        .frame(width: 58, alignment: .trailing)
                    Text(meeting.title)
                        .font(.system(size: 13))
                        .strikethrough(declined)
                        .foregroundStyle(Color(dim ? skin.tertiary : skin.text))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(word)
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color(wordColour))
                        .fixedSize()   // the title gives way, never the countdown
                }
                .frame(height: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(clockText(meeting.start)), \(meeting.title), \(words(meeting.answer))\(ended ? ", ended" : "")\(mark.map { ", \($0)" } ?? "")")
            .accessibilityHint(model.answering && !featured ? "Shows join and answer" : "Shows join")

            if open > 0.001 {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Until \(clockText(meeting.end))")
                            .padding(.leading, 30)   // under the times
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(Color(skin.secondary))
                        Spacer()
                        rowJoin(meeting).padding(.trailing, -8)   // its words end where the statuses end
                    }
                    .frame(height: 28)
                    if !ended && !featured { answers(meeting, height: 32) }
                }
                .opacity(reveal)
                .offset(y: moment.still ? 0 : -6 * (1 - reveal))
                .frame(height: detail, alignment: .top)
                .clipped()
            }
        }
        .background {
            let shape = RoundedRectangle(cornerRadius: 10)
            ZStack {
                shape.fill(Color(skin.glass.opacity(max(min(1, open), model.hover == meeting.id ? 1 : 0))))
                if mark != nil {   // above the hover fill, which would bleach it in light
                    shape.fill(Color(accent.opacity(0.14)))
                    shape.strokeBorder(Color(accent.opacity(0.4)), lineWidth: 1)
                }
            }
            .padding(.horizontal, -8)
        }
        .onHover { inside in
            model.hover = inside ? meeting.id : nil
            // It stays open once it is: closing on the way to the footer would move the footer.
            if inside { model.hoverRow(meeting.id) } else { model.leftRow(meeting.id) }
        }
    }

    /// In a row, Join is a quiet text button; only a meeting about to start earns a filled one.
    @ViewBuilder private func rowJoin(_ meeting: Meeting) -> some View {
        if let link = meeting.link {
            let soon = meeting.start.timeIntervalSince(moment.now) <= 900 && meeting.end > moment.now
            let key = "join|\(meeting.id)"
            Button { model.openMeeting(meeting) } label: {
                HStack(spacing: 6) {
                    ServiceIcon(service: link.service, size: 18)
                    Text(joinLabel(link.service)).font(.system(size: 13, weight: .semibold))
                }
                .foregroundStyle(Color(soon ? skin.onFill : skin.accents[0]))
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(Capsule(style: .circular)
                    .fill(Color(soon ? skin.fills[0] : model.hover == key ? skin.glass : RGBA(0, 0, 0, 0))))
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle(hovered: false))
            .onHover { model.hover = $0 ? key : meeting.id }
        } else {
            Text("No meeting link").font(.system(size: 11)).foregroundStyle(Color(skin.tertiary))
        }
    }

    // MARK: access and footer

    private var accessPanel: some View {
        let (title, line, button, action): (String, String, String, () -> Void) = switch model.access {
        case .waiting: ("Allow calendar access", "Tickdial shows your meetings from the calendars on this Mac.",
                        "Allow Calendar Access", { model.requestAccess() })
        case .denied: ("Calendar access is off", "Turn on Tickdial in Privacy & Security, under Calendars.",
                       "Open System Settings", { model.openPrivacySettings() })
        case .granted: ("No calendars picked", "Pick the calendars to show in Settings.",
                        "Open Settings", { model.showSettings() })
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 17, weight: .semibold))
            Text(line)
                .font(.system(size: 13))
                .foregroundStyle(Color(skin.secondary))
                .fixedSize(horizontal: false, vertical: true)
            Button(action: action) {
                Text(button)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color(skin.onFill))
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .background(RoundedRectangle(cornerRadius: 19, style: .continuous).fill(Color(skin.fills[0])))
            }
            .buttonStyle(PressStyle(hovered: false))
            .padding(.top, 12)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 20)
        .padding(.bottom, 4)
        .enters(moment, 0.08)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            Rectangle().fill(Color(skin.hairline)).frame(height: 1)
            HStack {
                Button { model.setOpensAtLogin(!model.opensAtLogin) } label: {
                    HStack(spacing: 8) {
                        MiniSwitch(on: model.opensAtLogin, skin: skin)
                        Text("Open at login")
                    }
                    .frame(height: 28)
                    .contentShape(Rectangle())
                }
                .onHover { model.hover = $0 ? "login" : nil }
                .foregroundStyle(Color(model.hover == "login" ? skin.text : skin.secondary))
                .accessibilityValue(model.opensAtLogin ? "On" : "Off")
                Spacer()
                Button { model.showSettings() } label: {
                    Image(systemName: "gearshape")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .onHover { model.hover = $0 ? "settings" : nil }
                .foregroundStyle(Color(model.hover == "settings" ? skin.text : skin.secondary))
                .accessibilityLabel("Settings")
                .help("Settings (⌘,)")
                .keyboardShortcut(",")
                .padding(.trailing, 8)
                Button { NSApplication.shared.terminate(nil) } label: {
                    HStack(spacing: 8) {
                        Text("Quit")
                        Text("⌘Q").foregroundStyle(Color(skin.tertiary))
                    }
                    .frame(height: 28)
                    .contentShape(Rectangle())
                }
                .onHover { model.hover = $0 ? "quit" : nil }
                .foregroundStyle(Color(model.hover == "quit" ? skin.text : skin.secondary))
                .keyboardShortcut("q")
            }
            .buttonStyle(.plain)
            .font(.system(size: 13))
        }
        .padding(.top, 10)
        .padding(.bottom, 10)
        .enters(moment, 0.26)
    }
}

// MARK: - Parts

/// Slow mesh behind everything; its colours carry the urgency. The light drifts and swells on
/// a six second breath, only ever darker than its token, so text contrast holds.
struct Backdrop: View {
    let skin: Skin
    let mood: Double
    let moment: Moment

    var body: some View {
        let t = moment.still || !moment.drift ? 0 : moment.clock - moment.opened
        let wave = { (period: Double, size: Double) -> Float in Float(sin(t * 2 * .pi / period) * size) }
        var colours = skin.mesh(urgency: mood)
        colours[4] = mix(colours[4], colours[1], 0.3 * (0.5 - 0.5 * cos(t * 2 * .pi / 6)))
        return MeshGradient(width: 3, height: 3, points: [
            [0, 0], [0.5 + wave(9, 0.25), 0], [1, 0],
            [0, 0.3 + wave(8, 0.1)], [0.5 + wave(6, 0.3), 0.25 + wave(7, 0.12)], [1, 0.34 + wave(10, 0.12)],
            [0, 1], [0.5 - wave(11, 0.25), 1], [1, 1],
        ], colors: colours.map { Color($0) })
        .background(Color(colours[0]))
        .accessibilityHidden(true)
    }
}

/// The one key on the object. `solid` 0 is the quiet wash it wears while the meeting is far off.
struct JoinKey: View {
    let label: String
    let service: Service
    let height: CGFloat
    let solid: Double
    let fill, accent: RGBA
    let skin: Skin

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 19, style: .continuous)
        HStack(spacing: 10) {
            ServiceIcon(service: service, size: 26)
            Text(label).font(.system(size: 17, weight: .semibold)).tracking(-0.2)
        }
        .foregroundStyle(Color(mix(accent, skin.onFill, solid)))
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .background(shape.fill(Color(mix(accent.opacity(0.14), fill, solid))))
        .overlay(shape.strokeBorder(Color(accent.opacity(0.6 * (1 - solid))), lineWidth: 1))
        .overlay(shape.strokeBorder(LinearGradient(colors: [.white.opacity(0.45 * solid), .clear],
                                                   startPoint: .top, endPoint: .center), lineWidth: 1))
        .contentShape(shape)
    }
}

/// The installed app's icon, or a plain symbol when there is no app for it.
struct ServiceIcon: View {
    let service: Service
    let size: CGFloat

    var body: some View {
        if let icon = serviceIcons[service] {
            Image(decorative: icon, scale: 1).resizable().frame(width: size, height: size)
        } else {
            Image(systemName: service == .other ? "link" : "video.fill")
                .font(.system(size: size * 0.6, weight: .semibold))
                .frame(width: size, height: size)
                .accessibilityHidden(true)
        }
    }
}

struct PressStyle: ButtonStyle {
    let hovered: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(hovered ? 0.06 : 0)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
    }
}

/// One control, three states, one thumb that springs between them. No thumb: not answered.
struct AnswerControl: View {
    let shown: Answer
    let from: Answer
    let progress: Double
    let saving: Bool
    let clock: Double
    let height: CGFloat
    let skin: Skin
    let hover: String?
    let id: String
    var onHover: (String?) -> Void = { _ in }
    var onPick: (Answer) -> Void = { _ in }

    private func slot(_ a: Answer) -> Int? { answerChoices.firstIndex { $0.1 == a } }

    private func words(_ width: CGFloat, _ colour: RGBA) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(answerChoices.enumerated()), id: \.offset) { _, choice in
                HStack(spacing: 6) {
                    if saving && shown == choice.1 {
                        Circle().trim(from: 0, to: 0.72)
                            .stroke(Color(colour), style: StrokeStyle(lineWidth: 1.75, lineCap: .round))
                            .frame(width: 10, height: 10)
                            .rotationEffect(.degrees(clock.truncatingRemainder(dividingBy: 1) * 360))
                    }
                    Text(choice.0).font(.system(size: 13, weight: .medium))
                }
                .frame(width: width, height: height)
            }
        }
        .padding(.horizontal, 3)
        .foregroundStyle(Color(colour))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    var body: some View {
        let to = slot(shown), was = slot(from)
        GeometryReader { geo in
            let width = (geo.size.width - 6) / 3
            // Where the thumb is, in segments, and how present it is.
            // Clamped: a spring may overshoot, the thumb never leaves its groove.
            let place = min(2, max(0, Double(was ?? to ?? 0) + (Double(to ?? was ?? 0) - Double(was ?? to ?? 0)) * progress))
            let presence = to == nil ? max(0, 1 - progress) : was == nil ? progress : 1
            let spot = Capsule(style: .circular)
            ZStack(alignment: .leading) {
                spot.fill(Color(skin.track))
                spot.strokeBorder(Color(skin.hairline), lineWidth: 1)
                words(width, skin.text)
                if presence > 0.01 {
                    // The thumb carries its own dark copy of the words, so they stay whole mid-slide.
                    ZStack(alignment: .leading) {
                        spot.fill(Color(skin.thumb))
                            .frame(width: width, height: height - 6)
                            .shadow(color: .black.opacity(0.22), radius: 4, y: 2)
                            .offset(x: 3 + width * place)
                        words(width, skin.onThumb)
                            .mask(alignment: .leading) {
                                spot.frame(width: width, height: height - 6).offset(x: 3 + width * place)
                            }
                    }
                    .scaleEffect(0.85 + 0.15 * presence, anchor: UnitPoint(x: (3 + width * (place + 0.5)) / geo.size.width, y: 0.5))
                    .opacity(min(1, presence * 3))
                    .allowsHitTesting(false)
                }
                HStack(spacing: 0) {
                    ForEach(Array(answerChoices.enumerated()), id: \.offset) { _, choice in
                        let key = "\(id)|\(choice.0)"
                        Button { onPick(choice.1) } label: {
                            spot.fill(Color(hover == key && shown != choice.1 ? skin.glass : RGBA(0, 0, 0, 0)))
                                .padding(3)
                                .frame(width: width, height: height)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressStyle(hovered: false))
                        .contentShape(.focusEffect, spot)
                        .onHover { onHover($0 ? key : nil) }
                        .accessibilityLabel("Answer \(choice.0)")
                        .accessibilityValue(saving && shown == choice.1 ? "Saving" : "")
                        .accessibilityAddTraits(shown == choice.1 ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 3)
            }
        }
        .frame(height: height)
    }
}

struct MiniSwitch: View {
    let on: Bool
    let skin: Skin

    var body: some View {
        Capsule(style: .circular)
            .fill(Color(on ? skin.thumb : skin.glass))
            .overlay(Capsule(style: .circular).strokeBorder(Color(skin.secondary.opacity(on ? 0 : 0.7)), lineWidth: 1))
            .frame(width: 28, height: 16)
            .overlay(alignment: on ? .trailing : .leading) {
                Circle().fill(Color(on ? skin.onThumb : skin.secondary)).frame(width: 11, height: 11).padding(2.5)
            }
            .accessibilityHidden(true)
    }
}
