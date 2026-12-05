// Builds the gws calls that write your answer. Pure; System.swift runs them.
import Foundation

struct RSVPError: Error, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
}

struct GoogleInstance {
    let id: String
    let attendees: [[String: Any]]
    let attendeesOmitted: Bool
}

/// EventKit appends "/RID=…" to the external ID of a changed instance of a series.
func googleUID(_ externalID: String) -> String { externalID.components(separatedBy: "/RID=")[0] }

/// The answer control shows only when you turned it on and there is a tool to write with.
func canAnswer(switchedOn: Bool, gws: String?) -> Bool { switchedOn && gws != nil }

/// Guest addresses that mean you, for invites the system doesn't flag as yours (it often
/// doesn't for Google accounts): the one in Settings and the account's own. Never a
/// calendar's name: a shared calendar is usually named after its owner.
func myAddresses(setting: String, account: String) -> Set<String> {
    Set([setting, account].filter { $0.contains("@") }.map { "mailto:\($0.lowercased())" })
}

/// A path you set wins outright; if it is wrong, say so rather than running another one.
func findGWS(chosen: String, usual: [String], exists: (String) -> Bool) -> String? {
    chosen.isEmpty ? usual.first(where: exists) : exists(chosen) ? chosen : nil
}

private func json(_ object: Any) -> String {
    let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes])
    return String(decoding: data, as: UTF8.self)
}

func listArguments(calendar: String, uid: String, start: Date) -> [String] {
    let iso = ISO8601DateFormatter()
    return ["calendar", "events", "list", "--params", json([
        "calendarId": calendar, "iCalUID": uid, "singleEvents": true,
        "timeMin": iso.string(from: start - 60), "timeMax": iso.string(from: start + 60),
    ] as [String: Any])]
}

/// Parses gws output; throws the API's own message when there is one.
func reply(_ data: Data) throws -> [String: Any] {
    guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    else { throw RSVPError("Google Calendar didn't respond.") }
    if let error = root["error"] as? [String: Any] {
        throw RSVPError(error["message"] as? String ?? "Google Calendar refused the request.")
    }
    return root
}

func instance(in data: Data, start: Date) throws -> GoogleInstance {
    let iso = ISO8601DateFormatter()
    let items = try reply(data)["items"] as? [[String: Any]] ?? []
    let match = items.first {
        (($0["start"] as? [String: Any])?["dateTime"] as? String).flatMap(iso.date) == start
    }
    guard let match, let id = match["id"] as? String
    else { throw RSVPError("This meeting isn't on that Google Calendar.") }
    return GoogleInstance(id: id, attendees: match["attendees"] as? [[String: Any]] ?? [],
                          attendeesOmitted: match["attendeesOmitted"] as? Bool ?? false)
}

/// Sends the guest list back with only your own status changed, so no one is dropped.
func patchArguments(_ instance: GoogleInstance, calendar: String, answer: Answer) throws -> [String] {
    var guests = instance.attendees
    guard let me = guests.firstIndex(where: { $0["self"] as? Bool == true })
    else { throw RSVPError("You're not on the guest list.") }
    guests[me]["responseStatus"] = answer.rawValue
    var body: [String: Any] = ["attendees": guests]
    if instance.attendeesOmitted { body["attendeesOmitted"] = true }
    return ["calendar", "events", "patch", "--params", json([
        "calendarId": calendar, "eventId": instance.id, "sendUpdates": "none",
    ]), "--json", json(body)]
}

func shellCommand(_ tool: String, _ arguments: [String]) -> String {
    let plain = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_@%+=:,./-"))
    return ([tool] + arguments).map { a in
        a.unicodeScalars.allSatisfy(plain.contains) ? a : "'" + a.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }.joined(separator: " ")
}
