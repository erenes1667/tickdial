import Foundation
import Testing
@testable import Tickdial

private func link(url: String? = nil, location: String? = nil, notes: String? = nil) -> MeetingLink? {
    meetingLink(url: url, location: location, notes: notes)
}

// MARK: Zoom opens the Zoom app

@Test func linkWithoutPasswordOpensTheZoomApp() {
    let z = link(location: "https://us02web.zoom.us/j/1111111111")
    #expect(z?.service == .zoom)
    #expect(z?.web.absoluteString == "https://us02web.zoom.us/j/1111111111")
    #expect(z?.app?.absoluteString == "zoommtg://zoom.us/join?confno=1111111111")
}

@Test func passwordIsCarriedOver() {
    let z = link(url: "https://zoom.us/j/88800000000?pwd=Ab3x.1")
    #expect(z?.app?.absoluteString == "zoommtg://zoom.us/join?confno=88800000000&pwd=Ab3x.1")
}

@Test func htmlNotesPickTheJoinLinkNotTheOtherZoomPages() {
    let notes = """
    <a href="https://us02web.zoom.us/launch/jc/88800000000">launch</a>
    <a href="https://us02web.zoom.us/meetings/88800000000/invitations?signature=x">invite</a>
    <a href="https://us02web.zoom.us/j/88800000000?pwd=zz&amp;from=addon">join</a>
    """
    #expect(link(notes: notes)?.app?.absoluteString == "zoommtg://zoom.us/join?confno=88800000000&pwd=zz")
}

@Test func passwordFromTheNotesFillsALocationLinkForTheSameMeeting() {
    let z = link(location: "https://us02web.zoom.us/j/123456789",
                 notes: "Join: https://us02web.zoom.us/j/999?pwd=other or https://us02web.zoom.us/j/123456789?pwd=right.")
    #expect(z?.app?.absoluteString == "zoommtg://zoom.us/join?confno=123456789&pwd=right")
}

@Test func vanityZoomLinksStayInTheBrowser() {
    let vanity = link(location: "https://zoom.us/my/acme-room")
    #expect(vanity?.service == .zoom)
    #expect(vanity?.web.absoluteString == "https://zoom.us/my/acme-room")
    #expect(vanity?.app == nil)
}

// MARK: Google Meet and Microsoft Teams

@Test func googleMeetIsFoundInTheNotesAndOpensInTheBrowser() {
    let notes = """
    Join with Google Meet: https://meet.google.com/abc-defg-hij
    Learn more at: https://support.google.com/a/users/answer/9282720
    """
    let meet = link(notes: notes)
    #expect(meet?.service == .meet)
    #expect(meet?.web.absoluteString == "https://meet.google.com/abc-defg-hij")
    #expect(meet?.app == nil)
}

@Test func teamsLinksOpenTheTeamsAppWithTheWebAsFallback() {
    let web = "https://teams.microsoft.com/l/meetup-join/19%3ameeting_ABC%40thread.v2/0?context=%7b%22Tid%22%3a%221%22%7d"
    let teams = link(notes: "Microsoft Teams meeting\nClick here to join<\(web)>\nhttps://teams.microsoft.com/meetingOptions/?x=1")
    #expect(teams?.service == .teams)
    #expect(teams?.web.absoluteString == web)
    #expect(teams?.app?.absoluteString == "msteams:/l/meetup-join/19%3ameeting_ABC%40thread.v2/0?context=%7b%22Tid%22%3a%221%22%7d")
}

@Test(arguments: ["https://teams.microsoft.com/meet/2345678901234?p=AbCd", "https://teams.live.com/meet/9351234567890"])
func shortTeamsLinksStayInTheBrowser(_ url: String) {
    let teams = link(location: url)
    #expect(teams?.service == .teams)
    #expect(teams?.web.absoluteString == url)
    #expect(teams?.app == nil)
}

@Test func zoomBeatsTheMeetLinkGoogleAddsByItself() {
    let both = link(location: "https://meet.google.com/abc-defg-hij", notes: "https://zoom.us/j/123456789")
    #expect(both?.service == .zoom)
}

// MARK: anything else

@Test func anyOtherLinkInTheEventAddressOrPlaceOpensTheBrowser() {
    #expect(link(url: "https://whereby.com/acme", location: "Room 4")?.service == .other)
    #expect(link(location: "Room 4, https://acme.webex.com/meet/sam.")?.web.absoluteString == "https://acme.webex.com/meet/sam")
    #expect(link(location: "Room 4") == nil)
}

@Test func linksInTheNotesAreNotGuessedAtAndLookAlikesAreNotZoom() {
    #expect(link(location: "Room 4", notes: "Agenda: https://docs.example.com/agenda") == nil)
    #expect(link(notes: "https://notzoom.us.evil.example/j/1") == nil)
}

// MARK: opening

private func opened(_ link: MeetingLink, appWorks: Bool) -> [String] {
    var log: [String] = []
    join(link) { url in
        log.append(url.absoluteString)
        return url.scheme == "https" || appWorks
    }
    return log
}

@Test func joinOpensTheAppAndNothingElse() {
    let z = link(url: "https://zoom.us/j/123")!
    #expect(opened(z, appWorks: true) == ["zoommtg://zoom.us/join?confno=123"])
}

@Test func joinFallsBackToTheWebOnlyWhenTheAppCannotOpen() {
    let z = link(url: "https://zoom.us/j/123")!
    #expect(opened(z, appWorks: false) == ["zoommtg://zoom.us/join?confno=123", "https://zoom.us/j/123"])
}

@Test func joinButtonsSayWhereTheyGo() {
    #expect(joinLabel(.zoom) == "Join in Zoom")
    #expect(joinLabel(.meet) == "Join Google Meet")
    #expect(joinLabel(.teams) == "Join in Teams")
    #expect(joinLabel(.other) == "Join meeting")
}

// MARK: Granola

/// What Granola does with the link: reads the query, percent-decodes the value a second
/// time, then parses the JSON.
private func asGranolaReads(_ url: URL) throws -> (action: String?, source: String?, event: [String: Any]) {
    let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
    // URLSearchParams also turns "+" into a space.
    let items = Dictionary(uniqueKeysWithValues: parts.percentEncodedQueryItems!.map {
        ($0.name, $0.value!.replacingOccurrences(of: "+", with: " ").removingPercentEncoding!)
    })
    let raw = items["event"]!.removingPercentEncoding!
    let event = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as! [String: Any]
    return (parts.host, items["creation_source"], event)
}

@Test func theGranolaLinkNamesTheMeetingByCalendarUIDAndStart() throws {
    let read = try asGranolaReads(granolaLink(uid: "abc123@google.com", start: t("05 17:00")))
    #expect(read.action == "put-document")
    #expect(read.source == "tickdial")
    #expect(read.event["iCalUID"] as? String == "abc123@google.com")
    #expect((read.event["start"] as? [String: String])?["dateTime"] == "2026-12-05T17:00:00Z")
}

@Test func oddCharactersInAUIDSurviveGranolasDoubleDecoding() throws {
    let uid = "a+b %zz&c=d#100%@example.com"
    let url = granolaLink(uid: uid, start: t("05 17:00"))
    #expect(url.scheme == "granola")
    #expect(try asGranolaReads(url).event["iCalUID"] as? String == uid)
}
