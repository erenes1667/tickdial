// Meeting links and the Granola note link. Pure; covered by Tests/.
import Foundation

enum Service: Equatable { case zoom, meet, teams, other }

struct MeetingLink: Equatable {
    let service: Service
    let web: URL      // https link from the invite
    let app: URL?     // link into the desktop app; nil when only the browser can open it
}

/// Opens the desktop app; the web link only if nothing takes the app link.
func join(_ link: MeetingLink, open: (URL) -> Bool) {
    if let app = link.app, open(app) { return }
    _ = open(link.web)
}

func joinLabel(_ service: Service) -> String {
    switch service {
    case .zoom: "Join in Zoom"
    case .meet: "Join Google Meet"
    case .teams: "Join in Teams"
    case .other: "Join meeting"
    }
}

/// Zoom, then Teams, then Meet, wherever they are (event URL, location, notes, often HTML).
/// Meet comes last because Google adds one to invites by itself. Any other link only counts
/// in the event URL or location: links in the notes are too often agendas and documents.
func meetingLink(url: String?, location: String?, notes: String?) -> MeetingLink? {
    let fields = [url, location].compactMap { $0 }.joined(separator: "\n")
    let all = links(in: fields + "\n" + (notes ?? ""))
    return zoom(all) ?? teams(all) ?? meet(all)
        ?? links(in: fields).first.flatMap { $0.url }.map { MeetingLink(service: .other, web: $0, app: nil) }
}

private func links(in text: String) -> [URLComponents] {
    let text = text.replacingOccurrences(of: "&amp;", with: "&")
    let pattern = try! NSRegularExpression(pattern: #"https?://[^\s<>"'\\)]+"#)
    return pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { m in
        let raw = String(text[Range(m.range, in: text)!])
        return URLComponents(string: raw.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:")))
    }
}

private func isHost(_ c: URLComponents, _ domain: String) -> Bool {
    guard c.scheme == "https", let host = c.host?.lowercased() else { return false }
    return host == domain || host.hasSuffix("." + domain)
}

private func zoom(_ all: [URLComponents]) -> MeetingLink? {
    let links = all.filter { isHost($0, "zoom.us") }
    func number(_ c: URLComponents) -> String? {
        let parts = c.path.split(separator: "/")
        guard parts.count == 2, parts[0] == "j", parts[1].allSatisfy(\.isNumber) else { return nil }
        return String(parts[1])
    }
    func password(_ c: URLComponents) -> String? { c.queryItems?.first { $0.name == "pwd" }?.value }

    if let confno = links.lazy.compactMap(number).first {
        let same = links.filter { number($0) == confno }
        let best = same.first { password($0) != nil } ?? same[0]
        var app = URLComponents()
        (app.scheme, app.host, app.path) = ("zoommtg", "zoom.us", "/join")
        app.queryItems = [URLQueryItem(name: "confno", value: confno)]
        if let pwd = password(best) { app.queryItems!.append(URLQueryItem(name: "pwd", value: pwd)) }
        return MeetingLink(service: .zoom, web: best.url!, app: app.url)
    }
    // Personal rooms and webinars have no meeting number: the browser hands them to Zoom.
    let webOnly = links.first { c in ["/my/", "/w/", "/s/"].contains { c.path.hasPrefix($0) } }
    return webOnly?.url.map { MeetingLink(service: .zoom, web: $0, app: nil) }
}

private func teams(_ all: [URLComponents]) -> MeetingLink? {
    let found = all.first { c in
        (isHost(c, "teams.microsoft.com") && (c.path.hasPrefix("/l/meetup-join/") || c.path.hasPrefix("/meet/")))
            || (isHost(c, "teams.live.com") && c.path.hasPrefix("/meet/"))
    }
    guard let found, let web = found.url else { return nil }
    // Microsoft's documented app form of a join link: "msteams:" in place of "https://host".
    var app: URL?
    if found.path.hasPrefix("/l/meetup-join/") {
        let query = found.percentEncodedQuery.map { "?" + $0 } ?? ""
        app = URL(string: "msteams:" + found.percentEncodedPath + query)
    }
    return MeetingLink(service: .teams, web: web, app: app)
}

private func meet(_ all: [URLComponents]) -> MeetingLink? {
    let found = all.first { c in
        isHost(c, "meet.google.com")
            && (c.path.range(of: #"^/[a-z]{3}-[a-z]{4}-[a-z]{3}$"#, options: .regularExpression) != nil
                || c.path.hasPrefix("/lookup/"))
    }
    return found?.url.map { MeetingLink(service: .meet, web: $0, app: nil) }
}

// MARK: - Granola

/// Granola's own link for "the note for this calendar event". It looks the event up by
/// iCal UID and start time, opens the note it already has or starts one, and begins
/// transcribing. A calendar Granola doesn't know gives an empty note.
func granolaLink(uid: String, start: Date) -> URL {
    let event: [String: Any] = ["iCalUID": uid, "start": ["dateTime": ISO8601DateFormatter().string(from: start)]]
    let data = try! JSONSerialization.data(withJSONObject: event, options: [.sortedKeys, .withoutEscapingSlashes])
    // Granola percent-decodes the value twice, so a literal "%" must not be in the JSON.
    let json = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "%", with: "\\u0025")
    let plain = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
    var link = URLComponents()
    (link.scheme, link.host) = ("granola", "put-document")
    link.percentEncodedQueryItems = [
        URLQueryItem(name: "creation_source", value: "tickdial"),
        URLQueryItem(name: "event", value: json.addingPercentEncoding(withAllowedCharacters: plain)),
    ]
    return link.url!
}
