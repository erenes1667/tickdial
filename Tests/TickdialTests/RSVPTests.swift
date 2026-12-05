import Foundation
import Testing
@testable import Tickdial

let listJSON = Data("""
{"items":[
 {"id":"s_20261128T140000Z","start":{"dateTime":"2026-11-28T17:00:00+00:00"},"attendees":[]},
 {"id":"s_20261205T140000Z","start":{"dateTime":"2026-12-05T12:00:00-05:00"},
  "attendees":[{"email":"sam@acme.example","responseStatus":"accepted","organizer":true},
               {"email":"me@acme.example","self":true,"responseStatus":"needsAction"}]}
]}
""".utf8)

@Test func theInstanceIsFoundByUIDAndStartTime() throws {
    #expect(googleUID("abc_R20261031T130000@google.com/RID=815058000") == "abc_R20261031T130000@google.com")
    let args = listArguments(calendar: "me@acme.example", uid: "abc@google.com", start: t("05 17:00"))
    #expect(Array(args.prefix(4)) == ["calendar", "events", "list", "--params"])
    let params = try JSONSerialization.jsonObject(with: Data(args[4].utf8)) as! [String: Any]
    #expect(params["iCalUID"] as? String == "abc@google.com")
    #expect(params["singleEvents"] as? Bool == true)
    #expect(params["calendarId"] as? String == "me@acme.example")
    #expect(try instance(in: listJSON, start: t("05 17:00")).id == "s_20261205T140000Z")
}

@Test func anEmptyCalendarSettingMeansThePrimaryCalendar() {
    var prefs = Prefs()
    #expect(prefs.answerCalendar == "primary")
    prefs.googleCalendar = "  team@acme.example "
    #expect(prefs.answerCalendar == "team@acme.example")
}

@Test func patchChangesOnlyYourAnswerAndSendsNoMail() throws {
    let found = try instance(in: listJSON, start: t("05 17:00"))
    let args = try patchArguments(found, calendar: "primary", answer: .tentative)
    #expect(Array(args.prefix(4)) == ["calendar", "events", "patch", "--params"])
    let params = try JSONSerialization.jsonObject(with: Data(args[4].utf8)) as! [String: Any]
    #expect(params["sendUpdates"] as? String == "none")
    #expect(params["eventId"] as? String == "s_20261205T140000Z")
    #expect(params["calendarId"] as? String == "primary")
    let body = try JSONSerialization.jsonObject(with: Data(args[6].utf8)) as! [String: Any]
    let guests = body["attendees"] as! [[String: Any]]
    #expect(guests.map { $0["responseStatus"] as! String } == ["accepted", "tentative"])
    #expect(guests[0]["organizer"] as? Bool == true)   // nothing else is dropped
}

@Test func failuresAreShortSentences() {
    let api = Data(#"{"error":{"code":401,"message":"Request had invalid authentication credentials."}}"#.utf8)
    #expect(throws: RSVPError("Request had invalid authentication credentials.")) { try instance(in: api, start: t("05 17:00")) }
    #expect(throws: RSVPError("This meeting isn't on that Google Calendar.")) { try instance(in: Data(#"{"items":[]}"#.utf8), start: t("05 17:00")) }
}

@Test func printedCommandIsShellSafe() {
    #expect(shellCommand("gws", ["--json", #"{"a":"it's"}"#]) == #"gws --json '{"a":"it'\''s"}'"#)
}

@Test func aChosenGwsPathWinsAndAMissingOneIsNotReplaced() {
    let usual = ["/a/gws", "/b/gws"]
    #expect(findGWS(chosen: "", usual: usual, exists: { $0 == "/b/gws" }) == "/b/gws")
    #expect(findGWS(chosen: "/c/gws", usual: usual, exists: { _ in true }) == "/c/gws")
    #expect(findGWS(chosen: "/c/gws", usual: usual, exists: { $0 == "/a/gws" }) == nil)
    #expect(findGWS(chosen: "", usual: usual, exists: { _ in false }) == nil)
}

// MARK: which guest is you

@Test func onlyYourSettingAndYourAccountCountAsYou() {
    // A shared calendar is often named after its owner, so calendar names never count.
    #expect(myAddresses(setting: "Me@Acme.example", account: "me@acme.example") == ["mailto:me@acme.example"])
    #expect(myAddresses(setting: "primary", account: "iCloud") == [])
    #expect(myAddresses(setting: "", account: "other@acme.example") == ["mailto:other@acme.example"])
}

// MARK: the control is optional

@Test func yesNoMaybeNeedsBothTheSwitchAndTheTool() {
    #expect(!canAnswer(switchedOn: false, gws: "/a/gws"))
    #expect(!canAnswer(switchedOn: true, gws: nil))
    #expect(canAnswer(switchedOn: true, gws: "/a/gws"))
}
