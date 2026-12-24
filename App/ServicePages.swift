import SwiftUI

// ---- one's own bug reports and their answers (they are written on the website, see Bugs)

struct BugsPage: View {
    @Environment(Launcher.self) private var app
    @State private var mine = true
    @State private var opened: Int?

    var body: some View {
        let social = Social.shared
        Page(title: opened.map { t("Zgłoszenie", "Report") + " #\($0)" } ?? t("Zgłoś błąd", "Report a bug"), back: { if opened == nil { app.screen = .settings } else { opened = nil } }) {
            if let opened { BugThread(id: opened) } else {
                BugReport()
                if !social.signedIn { Item(sign: Sign.user, title: t("Zaloguj się, żeby zobaczyć swoje zgłoszenia", "Sign in to see your reports"), note: "") { app.screen = .friends } }
                Chips(options: [(true, t("Moje zgłoszenia", "My reports")), (false, t("Publiczne", "Public"))], chosen: mine) { mine = $0 }
                BugList(mine: mine) { opened = $0 }.id(mine)
            }
        }
    }

    fileprivate static func state(_ b: Json) -> String {
        switch b.text("status") {
        case "confirmed": t("Potwierdzone", "Confirmed")
        case "fixed": t("Naprawione", "Fixed")
        case "closed": t("Zamknięte", "Closed")
        case "duplicate": t("Duplikat", "Duplicate")
        default: t("Otwarte", "Open")
        }
    }

    fileprivate static func who(_ j: Json) -> String { j.text("authorHandle").isEmpty ? t("usunięte konto", "deleted account") : "@" + j.text("authorHandle") }
    fileprivate static func when(_ j: Json) -> String { ago(Date(timeIntervalSince1970: Double(j.int("createdAt")) / 1000)) }

    /// Whether an answer can be added: a private report that is closed takes none (reports from before are public and always do).
    static func takesAnswers(_ b: Json) -> Bool { !b.yes("private") || ["open", "confirmed"].contains(b.text("status")) }
}

private struct BugList: View {
    let mine: Bool, open: (Int) -> Void
    @State private var list: [Json]?
    @State private var trouble: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let trouble { Note(trouble, .bad) } else if let list {
                if list.isEmpty { Note(mine ? t("Nie masz jeszcze zgłoszeń.", "You have no reports yet.") : t("Nie ma jeszcze zgłoszeń.", "There are no reports yet.")) }
                ForEach(Array(list.enumerated()), id: \.offset) { _, b in
                    let answers = t("odpowiedzi: \(b.int("comments"))", "answers: \(b.int("comments"))")
                    Item(sign: Sign.bug, title: b.text("title"), note: "#\(b.int("id")) · \(BugsPage.state(b)) · \(BugsPage.when(b)) · \(answers)") { open(b.int("id")) }
                }
            } else { Note(t("Wczytuję…", "Loading…")) }
        }
        .task(id: Social.shared.me?.id) {
            do { list = try await load() } catch { if !Task.isCancelled { trouble = error.localizedDescription } }
        }
    }

    // shortcut: one's own are picked from the 300 most lately changed, for the server cannot ask by author; give /v1/bugs an author when there are more
    private func load() async throws -> [Json] {
        let social = Social.shared
        guard !mine || social.me != nil else { return [] }
        var all: [Json] = []
        for page in 0..<(mine ? 10 : 1) {
            let j = try await social.call("GET", "/v1/bugs?page=\(page)", auth: social.signedIn)
            all += j.list("bugs")
            if j.list("bugs").isEmpty || all.count >= j.int("total") { break }
        }
        return mine ? all.filter { $0.text("author") == social.me?.id } : all
    }
}

private struct BugThread: View {
    @Environment(Launcher.self) private var app
    let id: Int
    @State private var got: Json?
    @State private var trouble: String?
    @State private var text = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let bug = got?.object("bug") {
                let answers = got?.list("comments") ?? []
                Card {
                    Text(bug.text("title")).font(.outfit(17, bold: true))
                    Note("\(BugsPage.state(bug)) · \(BugsPage.who(bug)) · \(BugsPage.when(bug))")
                    Text(bug.text("body")).textSelection(.enabled)
                }
                ForEach(Array(answers.enumerated()), id: \.offset) { _, a in
                    Card {
                        Text(BugsPage.who(a) + (a.yes("staff") ? t(" · Zespół", " · Team") : "")).font(.outfit(15, bold: true)).foregroundStyle(a.yes("staff") ? app.look.light : .ink)
                        Text(a.text("body")).textSelection(.enabled)
                        Note(BugsPage.when(a))
                    }
                }
                if answers.isEmpty { Note(t("Nikt jeszcze nie odpowiedział.", "Nobody has answered yet.")) }
                if !BugsPage.takesAnswers(bug) { Note(t("Zgłoszenie jest zamknięte. Problem wrócił? Załóż nowe.", "The report is closed. Is the problem back? Write a new one.")) } else if Social.shared.signedIn {
                    Card {
                        TextField(t("Odpowiedz", "Reply"), text: $text, axis: .vertical).lineLimit(2...8).padding(12).glass(10, fill: .well)
                        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !words.isEmpty {
                            Primary(t("Wyślij", "Send")) {
                                app.talk {
                                    _ = try await Social.shared.call("POST", "/v1/bugs/\(id)/comments", ["body": String(words.prefix(4000))])
                                    text = ""
                                    try await load()
                                }
                            }
                        }
                    }
                }
            } else { Note(trouble ?? t("Wczytuję…", "Loading…"), trouble == nil ? .muted : .bad) }
        }
        .task { do { try await load() } catch { if !Task.isCancelled { trouble = error.localizedDescription } } }
    }

    private func load() async throws { got = try await Social.shared.call("GET", "/v1/bugs/\(id)", auth: Social.shared.signedIn) }
}

// ---- voting on the server list

/// One tap with the SlashClient account, as on a PC; without it, the list's website.
struct VoteItem: View {
    @Environment(Launcher.self) private var app
    let server: Server, site: () -> Void
    /// When this player voted; nil when voting works only on the website (no account here, an older server, or switched off).
    @State private var voted: Int?
    @State private var votes: Int?
    @State private var busy = false

    var body: some View {
        let social = Social.shared, count = votes ?? server.votes
        VStack(spacing: 12) {
            if let voted {
                let left = Self.wait(voted, Int(Date.now.timeIntervalSince1970 * 1000))
                if left > 0 {
                    Item(sign: Sign.done, title: t("Dziś już głosowano na ten serwer", "You have voted for this server today"), note: t("Kolejny głos za \(left / 60) h \(left % 60) min. Głosy: \(count).", "The next vote in \(left / 60) h \(left % 60) min. Votes: \(count).")) {}.disabled(true)
                } else {
                    Item(sign: Sign.vote, title: busy ? t("Głosuję…", "Voting…") : t("Głosuj", "Vote"), note: t("Głosy: \(count). Jeden głos dziennie.", "Votes: \(count). One vote a day.")) { vote(social) }.disabled(busy)
                    Small(t("Głosuj na stronie", "Vote on the website"), .muted, action: site)
                }
            } else { Item(sign: Sign.vote, title: t("Zagłosuj na stronie listy", "Vote on the list's website"), note: t("Głosy: \(count). Jeden głos dziennie.", "Votes: \(count). One vote a day."), action: site) }
        }
        .task(id: "\(social.signedIn) \(app.account?.uuid ?? "")") { await ask(social) }
    }

    /// The minutes to the next vote: the list takes one in 24 hours.
    static func wait(_ at: Int, _ now: Int) -> Int { max(0, (at + 86_400_000 - now + 59_999) / 60_000) }

    private func ask(_ social: Social) async {
        guard social.signedIn else { return voted = nil }
        var body: Json = ["ids": [server.id]]
        if let nick = app.account?.name { body["nick"] = nick }
        let j = try? await social.call("POST", "/v1/servers/voted", body)
        voted = j?.yes("enabled") == true ? j?.object("voted")?.int(server.id) ?? 0 : nil
    }

    private func vote(_ social: Social) {
        busy = true
        Task {
            do {
                let a = app.account
                var body: Json = [:]
                if let a { body["nick"] = a.name }
                let path = "/v1/servers/\(server.id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")/vote"
                var j: Json
                do { j = try await social.call("POST", path, body) } catch let e as SocialError where Self.unlinked.contains(e.code) {
                    // an account not linked yet is linked on the way
                    guard let a, !a.offline else { throw e }
                    try await social.signIn(try await app.fresh(a))
                    j = try await social.call("POST", path, body)
                }
                votes = j.has("votes") ? j.int("votes") : server.votes + 1
                app.message = t("Zagłosowano na \(server.name) jako \(j.text("nick")). Dzięki!", "Voted for \(server.name) as \(j.text("nick")). Thanks!")
            } catch let e as SocialError { app.message = Self.trouble(e) } catch { app.message = error.localizedDescription }
            await ask(social)
            busy = false
        }
    }

    private static let unlinked = ["mc_not_linked", "mc_account_not_linked"]

    private static func trouble(_ e: SocialError) -> String {
        switch e.code {
        case "mc_not_linked", "mc_account_not_linked": t("Twoje konto Minecraft nie jest połączone z kontem SlashClient. Wybierz konto Microsoft albo zagłosuj na stronie listy.", "Your Minecraft account is not linked with your SlashClient account. Pick a Microsoft account or vote on the list's website.")
        case "already_voted": t("Dziś już głosowałeś(-aś) na ten serwer. Kolejny głos jutro.", "You have voted for this server today. The next vote is tomorrow.")
        case "already_voted_ip": t("Z Twojego adresu IP ktoś już dziś głosował na ten serwer. Lista pozwala na jeden głos dziennie z jednego adresu.", "Someone has voted for this server from your IP address today. The list allows one vote a day from one address.")
        case "votes_unavailable", "list_failed": t("Głosowanie z launchera jest chwilowo wyłączone. Zagłosuj na stronie listy.", "Voting from the launcher is off for now. Vote on the list's website.")
        case "server_not_found": t("Tego serwera nie ma już na liście.", "This server is not on the list any more.")
        default: t("Nie udało się zagłosować: ", "The vote did not work: ") + e.localizedDescription
        }
    }
}
