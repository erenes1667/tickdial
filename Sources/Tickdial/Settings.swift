// The settings window, which is also the welcome window on first run. Standard controls,
// so it looks and behaves like any Mac settings window.
import SwiftUI

private let setupGuide = URL(string: "https://github.com/erenes1667/tickdial#yes--no--maybe-optional")!

struct SettingsView: View {
    let model: AppModel
    var scrolls = true      // the renderer measures the whole form
    var done: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            Form {
                if model.welcoming { welcome }
                calendars
                menuBar
                countdownPop
                dayRing
                answers
                if model.hasGranola { granola }
                Section {
                    Toggle("Open at login", isOn: Binding(
                        get: { model.welcoming ? model.openAtLoginWanted : model.opensAtLogin },
                        set: { model.welcoming ? (model.openAtLoginWanted = $0) : model.setOpensAtLogin($0) }))
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(!scrolls)
            Divider()
            HStack {
                Spacer()
                Button("Done", action: done)
                    .keyboardShortcut(.defaultAction)
                    .controlSize(.large)
            }
            .padding(12)
        }
        .frame(minWidth: 460, idealWidth: 480, minHeight: 420)
    }

    private var welcome: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text("Your next meeting, counting down in the menu bar.")
                    .font(.headline)
                Text("Pick the calendars to show. Everything here can be changed later: click the countdown, then the gear.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 4)
        }
    }

    private func setting<T>(_ path: WritableKeyPath<Prefs, T>) -> Binding<T> {
        Binding(get: { model.prefs[keyPath: path] }, set: { value in model.update { $0[keyPath: path] = value } })
    }

    @ViewBuilder private var calendars: some View {
        if model.access != .granted {
            Section("Calendars") {
                Text("Tickdial reads the calendars on this Mac to show your meetings and count down to the next one.")
                    .fixedSize(horizontal: false, vertical: true)
                if model.access == .waiting {
                    Button("Allow Calendar Access") { model.requestAccess() }
                } else {
                    Text("Access is off. Turn on Tickdial under Privacy & Security, Calendars.")
                        .foregroundStyle(.secondary)
                    Button("Open System Settings") { model.openPrivacySettings() }
                }
            }
        } else {
            let accounts = Dictionary(grouping: model.calendarList, by: \.account)
            Section {
                ForEach(accounts.keys.sorted(), id: \.self) { account in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(account).font(.callout.weight(.medium)).foregroundStyle(.secondary)
                        ForEach(accounts[account] ?? []) { choice in
                            Toggle(isOn: Binding(get: { model.chosen.contains(choice.id) },
                                                 set: { model.pick(choice.id, $0) })) {
                                HStack(spacing: 8) {
                                    Circle().fill(Color(choice.colour)).frame(width: 9, height: 9)
                                        .accessibilityHidden(true)
                                    Text(choice.title)
                                }
                            }
                            .toggleStyle(.checkbox)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } header: {
                Text("Calendars")
            } footer: {
                Text("Missing one? Add its account in the Calendar app, then it appears here.")
            }
        }
    }

    private var menuBar: some View {
        Section {
            Picker("Menu bar shows", selection: setting(\.menuBarStyle)) {
                Text("Title and time").tag(MenuBarStyle.titleAndTime)
                Text("Time only").tag(MenuBarStyle.timeOnly)
            }
        }
    }

    private var countdownPop: some View {
        Section {
            Toggle("Countdown pop-up", isOn: setting(\.popUp))
            if model.prefs.popUp {
                Picker("Counts down from", selection: setting(\.popSeconds)) {
                    Text("3 seconds").tag(3)
                    Text("5 seconds").tag(5)
                }
            }
        } footer: {
            Text("Drops from the menu bar just before a meeting starts, then turns into the join buttons.")
        }
    }

    private var dayRing: some View {
        Section("Day ring") {
            Picker("Day starts", selection: Binding(get: { model.prefs.dayStart },
                                                    set: { hour in model.update { $0.setDayStart(hour) } })) {
                ForEach(0..<24, id: \.self) { Text(hourName($0)).tag($0) }
            }
            Picker("Day ends", selection: setting(\.dayEnd)) {
                ForEach((model.prefs.hours.lowerBound + 1)...24, id: \.self) { Text(hourName($0)).tag($0) }
            }
        }
    }

    private func hourName(_ hour: Int) -> String {
        if hour == 24 { return "Midnight" }
        let day = Calendar.autoupdatingCurrent.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
        return day.addingTimeInterval(Double(hour) * 3600).formatted(date: .omitted, time: .shortened)
    }

    private var answers: some View {
        Section {
            Toggle("Show Yes / No / Maybe", isOn: setting(\.answerInvites))
            if model.prefs.answerInvites {
                LabeledContent("gws tool") {
                    Label(model.gws.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "Not found",
                          systemImage: model.gws == nil ? "exclamationmark.triangle" : "checkmark.circle")
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                TextField("Path to gws", text: setting(\.gwsPath), prompt: Text("Found automatically"))
                TextField("Google calendar", text: setting(\.googleCalendar), prompt: Text("primary"))
            }
        } header: {
            Text("Answer invites (optional)")
        } footer: {
            VStack(alignment: .leading, spacing: 2) {
                Text("Needs gws, a Google Workspace command line tool that you install and sign in to yourself. Organizers get no email.")
                    .fixedSize(horizontal: false, vertical: true)
                Link("How to set it up", destination: setupGuide)
            }
        }
    }

    private var granola: some View {
        Section {
            Toggle("Show Granola buttons", isOn: setting(\.granola))
        } header: {
            Text("Granola")
        } footer: {
            Text("Starts a Granola note for the next meeting, on its own or together with Join.")
        }
    }
}
