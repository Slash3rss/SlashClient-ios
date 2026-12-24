import SwiftUI

/// The code of an invitation to a community in a message; only links to this server or our website count.
func communityCode(_ text: String, _ server: String) -> String? {
    guard let find = try? NSRegularExpression(pattern: #"(?<![\w./-])(?:https?://)?([\w.:-]+)/c/([A-Za-z0-9]{6,16})(?![\w/-])"#) else { return nil }
    let ours = [server.components(separatedBy: "://").last?.lowercased() ?? "", "slashclient.pl", "client.slash3rss.dev"]
    for m in find.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
        if let host = Range(m.range(at: 1), in: text), let code = Range(m.range(at: 2), in: text), ours.contains(text[host].lowercased()) { return text[code].lowercased() }
    }
    return nil
}

/// "Ola, Kuba and 3 more": who gave this emoji; the server names the first 50.
func reactors(_ res: Json, _ emoji: String) -> String {
    let r = res.list("reactions").first { $0.text("emoji") == emoji } ?? [:], names = r.list("users").map { $0.text("name") }, more = r.int("count") - names.count
    return names.isEmpty ? t("Nikt", "Nobody") : names.joined(separator: ", ") + (more > 0 ? t(" i \(more) innych", " and \(more) more") : "")
}

/// A point on the map a friend sent from the game.
struct Waypoint {
    let name, coords, place: String
    init(_ j: Json) {
        name = j.text("name")
        coords = "\(j.int("x")) \(j.int("y")) \(j.int("z"))"
        let d = j.text("dimension"), w = j.text("world"), mode = j.text("mode")
        let dimension = ["minecraft:overworld": "Overworld", "minecraft:the_nether": "Nether", "minecraft:the_end": "End"][d] ?? d.replacingOccurrences(of: "minecraft:", with: "")
        let world = w.hasPrefix("server:") ? w.dropFirst(7) + (mode.isEmpty ? "" : " · " + mode) : w.hasPrefix("world:") ? t("świat ", "world ") + w.dropFirst(6) : ""
        place = [coords, dimension, world].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// A screenshot or a clip on the website, for anyone with its address.
struct MediaLink: Identifiable {
    let id, url, title: String, clip: Bool, size, views: Int, until: Date
    init(_ j: Json, _ server: String) {
        id = j.text("id")
        url = "\(server)/media/\(id)"
        title = j.text("title")
        clip = j.text("kind") == "clip"
        size = j.int("size")
        views = j.int("views")
        until = Date(timeIntervalSince1970: Double(j.int("expiresAt")) / 1000)
    }
}

/// Links to screenshots and clips.
@MainActor enum MediaLinks {
    private static func mine(_ s: Social) async throws -> Json {
        do { return try await s.call("GET", "/v1/media") } catch let e as SocialError where e.status == 404 { throw Problem(t("Serwer SlashClient nie obsługuje jeszcze udostępniania zrzutów i klipów.", "The SlashClient server does not share screenshots and clips yet.")) }
    }

    static func list(_ s: Social) async throws -> [MediaLink] { try await mine(s).list("media").map { MediaLink($0, s.server) } }

    /// A file over the server's limit is not sent at all.
    static func send(_ s: Social, _ file: URL, _ title: String) async throws -> MediaLink {
        let kind = file.pathExtension.lowercased(), clip = kind == "avi", most = try await mine(s).object("limits")?.int(clip ? "clipBytes" : "imageBytes") ?? 0
        let size = try FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int ?? 0
        let big = Problem(t("Plik jest za duży", "The file is too big") + (most > 0 ? t(" (najwyżej \(most >> 20) MB)", " (\(most >> 20) MB at most)") : "") + (clip ? t(". Przytnij klip i spróbuj ponownie.", ". Trim the clip and try again.") : "."))
        if most > 0, size > most { throw big }
        let name = title.trimmingCharacters(in: .whitespaces).prefix(80).addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        do {
            let res = try await s.upload("/v1/media" + (name.isEmpty ? "" : "?title=" + name), Data(contentsOf: file, options: .mappedIfSafe), clip ? "video/x-msvideo" : kind == "png" ? "image/png" : "image/jpeg")
            guard let made = res.object("media") else { throw SocialError("bad_answer") }
            return MediaLink(made, s.server)
        } catch let e as SocialError where e.status == 413 { throw big }
    }

    static func remove(_ s: Social, _ m: MediaLink) async throws {
        // it may have run out meanwhile
        do { _ = try await s.call("DELETE", "/v1/media/\(m.id)") } catch let e as SocialError where e.status == 404 {}
    }
}

/// The community an invite link in a message leads to, with a button to join; nothing when communities are off.
struct CommunityLink: View {
    @Environment(Launcher.self) private var app
    let text: String
    @State private var found: Community?
    @State private var trouble: String?

    var body: some View {
        let all = Social.shared.communities
        if all.there, let code = communityCode(text, Social.address) {
            VStack(alignment: .leading, spacing: 8) {
                if let c = found {
                    CommunityLine(c: c) {}
                    if !c.j.text("description").isEmpty { Note(String(c.j.text("description").prefix(200))) }
                    if all.community(c.id) != nil { Small(t("Otwórz", "Open")) { app.openCommunity(c.id) } } else if c.j.text("state") == "banned" { Note(t("Masz tu bana", "You are banned here")) } else if c.j.text("state") == "full" { Note(t("Pełna", "Full")) } else {
                        Primary(t("Dołącz", "Join")) {
                            app.talk {
                                try await all.act("POST", "/links/\(code)/join")
                                app.openCommunity(c.id)
                            }
                        }
                    }
                } else { Note(trouble ?? t("Wczytuję…", "Loading…")) }
            }
            .task(id: code) { do { found = try await all.link(code) } catch { trouble = error.localizedDescription } }
        }
    }
}

struct WaypointCard: View {
    let w: Waypoint, mine: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text((mine ? t("Wysłano punkt: ", "Sent a waypoint: ") : t("Punkt: ", "Waypoint: ")) + w.name).font(.outfit(15, bold: true))
            Text(w.place)
            if !mine { Note(t("Pojawi się w grze na liście punktów.", "It shows up in the game, on the list of waypoints.")) }
            Small(t("Kopiuj współrzędne", "Copy the coordinates")) { UIPasteboard.general.string = w.coords }
        }
    }
}

/// Puts a screenshot or a clip on the website and copies its address.
struct ShareByLink: View {
    @Environment(\.dismiss) private var dismiss
    let shot: Shot
    @State private var title = ""
    @State private var sending = false
    @State private var trouble: String?
    @State private var link: MediaLink?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(shot.clip ? t("Udostępnić klip?", "Share the clip?") : t("Udostępnić zrzut ekranu?", "Share the screenshot?")).font(.outfit(18, bold: true))
                if let link {
                    Text(link.url).textSelection(.enabled)
                    Note(t("Link jest już w schowku. Działa do \(day(link.until)), a usuniesz go w „Moje linki”.", "The link is on the clipboard. It works until \(day(link.until)); delete it under “My links”."))
                    Primary("OK") { dismiss() }
                } else {
                    Note(t("Plik trafi na stronę SlashClient. Każdy, kto dostanie link, zobaczy go bez logowania. Usuniesz go w „Moje linki”.", "The file goes to the SlashClient website. Everyone with the link sees it without signing in. You can delete it under “My links”."))
                    Field(name: t("Tytuł (opcjonalnie)", "Title (optional)"), text: $title)
                    if let trouble { Note(trouble, .bad) }
                    Primary(sending ? t("Wysyłam…", "Sending…") : t("Udostępnij", "Share"), action: send).disabled(sending)
                    if !sending { Small(t("Anuluj", "Cancel"), .muted) { dismiss() } }
                }
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.back).font(.outfit(15)).foregroundStyle(Color.ink).preferredColorScheme(Dress.shared.scheme)
        .presentationDetents([.medium, .large])
        // cannot be left while the file goes: the player would not learn how it ended
        .interactiveDismissDisabled(sending)
    }

    private func send() {
        sending = true
        trouble = nil
        Task {
            do {
                let new = try await MediaLinks.send(.shared, shot.file, title)
                UIPasteboard.general.string = new.url
                link = new
            } catch { trouble = error.localizedDescription }
            sending = false
        }
    }
}

private func day(_ d: Date) -> String { d.formatted(date: .abbreviated, time: .omitted) }

/// What the player has shared so far, to copy again or take down.
struct MyLinks: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var open
    @State private var all: [MediaLink]?
    @State private var trouble: String?
    @State private var removing: MediaLink?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(t("Moje linki", "My links")).font(.outfit(18, bold: true))
                    Spacer(minLength: 0)
                    Tool(sign: Sign.close, name: t("Zamknij", "Close")) { dismiss() }
                }
                if let trouble { Note(trouble, .bad) } else if all == nil { Note(t("Wczytuję…", "Loading…")) } else if all?.isEmpty == true { Note(t("Nie masz jeszcze udostępnionych zrzutów ani klipów.", "You have not shared any screenshots or clips yet.")) }
                ForEach(all ?? []) { row($0) }
            }
            .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Color.back).font(.outfit(15)).foregroundStyle(Color.ink).preferredColorScheme(Dress.shared.scheme)
        .task { await look() }
        .alert(t("Usunąć ten link?", "Delete this link?"), isPresented: Binding($removing), presenting: removing) { m in
            Button(t("Usuń", "Delete"), role: .destructive) {
                Task {
                    do { try await MediaLinks.remove(.shared, m) } catch { trouble = error.localizedDescription; return }
                    await look()
                }
            }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { _ in Text(t("Nikt już go nie otworzy. Plik w telefonie zostaje.", "Nobody will open it any more. The file on the phone stays.")) }
    }

    private func row(_ m: MediaLink) -> some View {
        let name = !m.title.isEmpty ? m.title : m.clip ? t("Klip", "Clip") : t("Zrzut ekranu", "Screenshot"), size = String(format: "%.1f MB", Double(m.size) / 1048576)
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.outfit(15, bold: true)).lineLimit(1)
                Note(size + " · " + t("wyświetleń: \(m.views) · do \(day(m.until))", "views: \(m.views) · until \(day(m.until))"))
            }
            Spacer(minLength: 0)
            Tool(sign: Sign.web, name: t("Otwórz w przeglądarce: \(name)", "Open in the browser: \(name)")) { if let url = URL(string: m.url) { open(url) } }
            Tool(sign: Sign.copy, name: t("Kopiuj link: \(name)", "Copy the link: \(name)")) { UIPasteboard.general.string = m.url }
            Tool(sign: Sign.delete, name: t("Usuń link: \(name)", "Delete the link: \(name)")) { removing = m }
        }
    }

    private func look() async { do { all = try await MediaLinks.list(.shared) } catch { trouble = error.localizedDescription } }
}
