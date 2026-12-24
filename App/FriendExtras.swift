import SwiftUI

// ---- a rank's badge

/// The Slash logo in the rank's colour, or the rank's own picture (rankBadge.ts on a PC).
struct Rank: Identifiable {
    let id, name: String, color: Color, icon: String?
    init?(_ j: Json?) {
        guard let j, !j.text("id").isEmpty else { return nil }
        id = j.text("id")
        name = j.both("name")
        color = j.text("color").range(of: "^#[0-9a-fA-F]{6}$", options: .regularExpression) == nil ? .primary : Color(hex: UInt32(j.text("color").dropFirst(), radix: 16) ?? 0xFFFFFF)
        icon = j.text("icon").range(of: #"^/v1/ranks/[\w-]+/logo\.png(\?v=[\w.-]+)?$"#, options: .regularExpression) == nil ? nil : j.text("icon")
    }
}

/// The Slash logo players have next to their nicks: squares cut across the middle, each half moved a little (img/badge.svg on a PC).
struct SlashMark: Shape {
    private static let squares = ["011110", "110011", "110000", "011110", "000011", "110011", "011110"]
    func path(in r: CGRect) -> Path {
        Self.logo.applying(CGAffineTransform(scaleX: r.height / 472, y: r.height / 472).translatedBy(x: -308, y: -276))
    }
    private static let logo: Path = {
        let all = Path { p in
            for (y, row) in squares.enumerated() { for (x, on) in row.enumerated() where on == "1" { p.addRect(CGRect(x: 326 + x * 62, y: 295 + y * 62, width: 62, height: 62)) } }
        }
        func half(_ by: Double, _ corners: [(Double, Double)]) -> Path {
            let side = Path { p in
                p.addLines(corners.map { CGPoint(x: $0.0, y: $0.1) })
                p.closeSubpath()
            }
            return all.intersection(side).offsetBy(dx: by, dy: -by)
        }
        var both = half(-9, [(0, 0), (1002.8, 0), (0, 1002.8)])
        both.addPath(half(9, [(1045.2, 0), (2000, 0), (2000, 2000), (0, 2000), (0, 1045.2)]))
        return both
    }()
    /// For the menus of iOS, which show pictures in their own size and the colour of the text.
    @MainActor static let picture = UIGraphicsImageRenderer(size: CGSize(width: 13, height: 15)).image { c in
        c.cgContext.addPath(SlashMark().path(in: CGRect(x: 0, y: 0, width: 13, height: 15)).cgPath)
        c.cgContext.fillPath()
    }.withRenderingMode(.alwaysTemplate)
}

/// A nick with what goes before it: the rank and the clan's tag, as on a PC.
struct Nick: View {
    let name: String, rank: Rank?
    var clan = ""
    var body: some View {
        HStack(spacing: 6) {
            if let rank {
                Group {
                    if let icon = rank.icon { AsyncImage(url: URL(string: Social.shared.server + icon)) { $0.resizable().scaledToFit() } placeholder: { Color.clear }.frame(width: 16, height: 16) } else {
                        SlashMark().fill(rank.color).frame(width: 13, height: 15)
                    }
                }
                .accessibilityLabel(rank.name)
            }
            if !clan.isEmpty { Text("[\(clan)]").font(.outfit(14, bold: true)).foregroundStyle(Launcher.shared.look.light) }
            Text(name).font(.outfit(15, bold: true)).lineLimit(1)
        }
    }
}

/// Which rank's badge is next to the nick; with more Minecraft accounts, each may have its own in the game.
struct BadgeChoice: View {
    @Environment(Launcher.self) private var app
    let me: Me
    var body: some View {
        let ranks = me.raw.list("ranks").compactMap { Rank($0) }
        if !ranks.isEmpty {
            Card {
                Heading(sign: Signs.of("crown"), title: t("Ranga przy nicku", "Rank next to the nick"))
                Nick(name: me.person.name, rank: Rank(me.raw.object("badgeRank")))
                choose(ranks, t("Odznaka", "Badge"), me.raw.text("badgeChoice"), t("Najważniejsza ranga (\(ranks[0].name))", "The most important rank (\(ranks[0].name))"), nil)
                if let own = me.raw.object("characterBadges"), me.minecraft.count > 1 {
                    ForEach(me.minecraft, id: \.uuid) { m in choose(ranks, t("W grze: \(m.name)", "In the game: \(m.name)"), own.text(m.uuid), t("Jak całe konto", "Same as the account"), m.uuid) }
                }
            }
        }
    }

    private func choose(_ ranks: [Rank], _ title: String, _ now: String, _ first: String, _ character: String?) -> some View {
        var all: [(String, String)] = [("", first)]
        for r in ranks { all.append((r.id, r.name)) }
        all.append(("none", t("Bez odznaki rangi", "No rank badge")))
        let rows = all
        return Pick(label: title, value: rows.first { $0.0 == now }?.1 ?? first) {} options: {
            ForEach(rows, id: \.0) { id, name in Button(name) { app.talk { try await Social.shared.setBadge(id, character) } } }
        }
    }
}

// ---- people met lately

struct Suggestions: View {
    @Environment(Launcher.self) private var app
    @State private var list: [Json] = []
    @State private var most = 3
    var body: some View {
        let social = Social.shared
        VStack(spacing: 12) {
            if !list.isEmpty {
                Card {
                    Heading(sign: Sign.invite, title: t("Propozycje", "Suggestions"))
                    ForEach(list.prefix(most).map(Person.init)) { p in
                        Row(person: p, line: Self.met(list.first { $0.text("id") == p.id } ?? [:])) {
                            Tool(sign: Sign.add, name: t("Dodaj: \(p.name)", "Add: \(p.name)"), color: app.look.light) {
                                app.talk(t("Wysłano zaproszenie do \(p.name).", "Invited \(p.name).")) { _ = try await social.invite(p.handle); drop(p) }
                            }
                            Tool(sign: Sign.close, name: t("Nie proponuj: \(p.name)", "Do not suggest: \(p.name)")) { app.talk { _ = try await social.call("POST", "/v1/friends/suggestions/\(p.id)/dismiss"); drop(p) } }
                        }
                    }
                    if list.count > most { Small(t("Pokaż więcej", "Show more"), .muted) { most += 3 } }
                }
            }
        }
        // an older server, or switched off: nothing to show
        .task(id: "\(social.connected) \(social.friends.count)") { if social.connected { list = (try? await social.call("GET", "/v1/friends/suggestions?limit=24").list("suggestions")) ?? [] } }
    }

    private func drop(_ p: Person) { list.removeAll { $0.text("id") == p.id } }

    /// Why someone is suggested: where they met and for how long.
    static func met(_ j: Json) -> String {
        let minutes = j.int("minutes"), mutual = j.int("mutual"), server = j.text("server")
        var out: [String] = []
        if minutes > 0 { out.append(t("Graliście razem na \(server)", "You played together on \(server)")) } else if !server.isEmpty { out.append(t("Byliście obok siebie na \(server)", "You were next to each other on \(server)")) }
        if minutes > 0 { out.append(minutes >= 60 ? "\((minutes + 30) / 60) h" : "\(minutes) min") }
        if mutual > 0 { out.append(t("wspólni znajomi: \(mutual)", "mutual friends: \(mutual)")) }
        return out.joined(separator: " · ")
    }
}

// ---- the account: who sees what

struct Privacy: View {
    @AppStorage(Notices.Kind.friends.rawValue) private var tell = true
    var body: some View {
        Card { Switch(title: t("Powiadamiaj, gdy znajomi zaczynają grać", "Tell me when friends start playing"), on: $tell) }
        ShareWith(path: "/v1/me/position-sharing", title: t("Pozycja na minimapie", "Position on the minimap"), note: t("Kto ze znajomych na tym samym serwerze widzi Cię na swojej minimapie.", "Which friends on the same server see you on their minimap."))
        ShareWith(path: "/v1/me/popular-sharing", title: t("Czego używam", "What I use"), note: t("Komu pokazać, jakich modów używasz i na jakich serwerach grasz (lista „Popularne wśród znajomych”).", "Who sees which mods you use and which servers you play on (the list “Popular among friends”)."))
        ProfilePrivacy()
    }
}

/// Nothing shows until the server answers, or when it does not know the setting.
private struct ShareWith: View {
    @Environment(Launcher.self) private var app
    let path, title, note: String
    @State private var now: Json?
    var body: some View {
        let names = [("off", t("Nikomu", "Nobody")), ("all", t("Wszystkim znajomym", "All friends")), ("some", t("Wybranym znajomym", "Chosen friends"))]
        let mode = now?.text("mode") ?? "", picked = Set(now?["friends"] as? [String] ?? [])
        VStack {
            if let now, !now.has("enabled") || now.yes("enabled") {
                Card {
                    Pick(label: title, value: names.first { $0.0 == mode }?.1 ?? names[0].1) {} options: { ForEach(names, id: \.0) { m, name in Button(name) { save(m, picked) } } }
                    Note(note)
                    if mode == "some" { Picks(people: Social.shared.friends.map(\.person), picked: Binding(get: { picked }, set: { save(mode, $0) })) }
                }
            }
        }
        .task { now = try? await Social.shared.call("GET", path) }
    }

    private func save(_ mode: String, _ friends: Set<String>) { app.talk { now = try await Social.shared.call("POST", path, ["mode": mode, "friends": Array(friends)]) } }
}

private struct ProfilePrivacy: View {
    @Environment(Launcher.self) private var app
    @State private var privacy: Json?
    @State private var suggest: Json?
    @State private var details = false
    private static let path = "/v1/me/profile-privacy"

    var body: some View {
        let seen = suggest?.yes("enabled") == true
        VStack {
            if privacy != nil || seen {
                Card {
                    if let privacy { profile(privacy) }
                    if seen {
                        Switch(title: t("Pokazuj mnie w propozycjach znajomych", "Show me in friend suggestions"), on: Binding(get: { suggest?.yes("visible") ?? false }, set: { on in app.talk { suggest = try await Social.shared.call("POST", "/v1/me/suggestions", ["visible": on]) } }))
                    }
                }
            }
        }
        .task {
            privacy = try? await Social.shared.call("GET", Self.path).object("privacy")
            suggest = try? await Social.shared.call("GET", "/v1/me/suggestions")
        }
    }

    @ViewBuilder private func profile(_ p: Json) -> some View {
        let sees = p.text("visibility"), names = [("public", t("Wszyscy", "Everyone")), ("friends", t("Znajomi", "Friends")), ("private", t("Tylko ja", "Only me"))]
        Pick(label: t("Kto widzi mój profil na stronie", "Who sees my profile on the website"), value: names.first { $0.0 == sees }?.1 ?? sees) {} options: { ForEach(names, id: \.0) { v, name in Button(name) { save(["visibility": v]) } } }
        if sees == "public" { Switch(title: t("Pokazuj profil w wyszukiwarkach", "Show the profile in search engines"), on: Binding(get: { p.yes("indexable") }, set: { save(["indexable": $0]) })) }
        if sees != "private", let parts = p.object("elements") {
            Small(details ? t("Zwiń", "Show less") : t("Co widać na profilu", "What the profile shows"), .muted) { details.toggle() }
            if details {
                ForEach(Self.parts.filter { parts.has($0.0) }, id: \.0) { key, pl, en in
                    Switch(title: t(pl, en), on: Binding(get: { parts.yes(key) }, set: { save(["elements": [key: $0]]) }))
                }
            }
        }
    }

    private func save(_ change: Json) { app.talk { privacy = try await Social.shared.call("POST", Self.path, change).object("privacy") } }

    private static let parts = [
        ("stats", "Statystyki", "Statistics"), ("achievements", "Osiągnięcia", "Achievements"), ("cosmetics", "Noszone kosmetyki", "Cosmetics worn"), ("clan", "Klan", "Clan"),
        ("communities", "Społeczności", "Communities"), ("minecraft", "Konta Minecraft", "Minecraft accounts"), ("friends", "Liczba znajomych", "Number of friends"),
        ("servers", "Serwery, na których grasz", "Servers you play on"), ("lastOnline", "Kiedy ostatnio byłeś online", "When you were last online"), ("streams", "Streamy", "Streams"),
    ]
}

// ---- a player's profile

struct PlayerProfile: View {
    @Environment(Launcher.self) private var app
    @Environment(\.openURL) private var openURL
    let handle: String, own: Bool
    var body: some View {
        let name = handle.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        Asked(path: "/v1/profiles/\(name)") { all in
            let p = all.object("profile") ?? [:]
            Card {
                HStack(spacing: 12) {
                    Face(person: Person(p.merging(["id": ""]) { $1 }))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(p.text("name")).font(.outfit(17, bold: true))
                        Note("@\(p.text("handle"))" + (p.int("memberSince") > 0 ? t(" · w SlashClient od ", " · on SlashClient since ") + day(p.int("memberSince")) : ""))
                    }
                }
                if own, p.text("visibility") == "private" { Note(t("Profil prywatny: inni go nie widzą.", "Private profile: nobody else sees it."), .gold) }
                if own, p.text("visibility") == "friends" { Note(t("Profil widzą tylko znajomi.", "Only friends see this profile."), .gold) }
                ForEach(lines(p), id: \.0) { what, value in Line(what: what, value: value) }
            }
            if let url = URL(string: Social.shared.server + (p.text("url").isEmpty ? "/u/\(name)" : p.text("url"))) {
                Item(sign: Sign.web, title: t("Otwórz profil na stronie", "Open the profile on the website"), note: "") { openURL(url) }
                ShareLink(item: url) {
                    HStack(spacing: 14) {
                        Icon(sign: Sign.share, color: app.look.light, size: 17).frame(width: 24)
                        Text(t("Wyślij link do profilu", "Send a link to the profile")).font(.outfit(15, bold: true))
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 16).frame(minHeight: 48).glass()
                }
                .buttonStyle(Pressed())
            }
            if own { Item(sign: Sign.settings, title: t("Co widzą inni", "What others see"), note: t("Prywatność profilu", "The profile's privacy")) { app.screen = .social } }
        }
    }

    private func day(_ ms: Int) -> String { Date(timeIntervalSince1970: Double(ms) / 1000).formatted(date: .long, time: .omitted) }

    /// What a player hides, and what they do not have, takes no space.
    private func lines(_ p: Json) -> [(String, String)] {
        var out = [(t("Rangi", "Ranks"), p.list("ranks").map { $0.both("name") }.joined(separator: ", "))]
        if let st = p.object("stats") {
            out.append((t("Czas gry", "Play time"), "\(st.int("hours")) h"))
            out.append((t("Dni z rzędu", "Days in a row"), t("\(st.int("streak")), najwięcej \(st.int("bestStreak"))", "\(st.int("streak")), best \(st.int("bestStreak"))")))
            if st.has("sparks") { out.append((t("Iskry", "Sparks"), st.int("sparks").formatted())) }
        }
        if let a = p.object("achievements") { out.append((t("Osiągnięcia", "Achievements"), t("\(a.int("unlocked")) z \(a.int("total"))", "\(a.int("unlocked")) of \(a.int("total"))"))) }
        out.append((t("Klan", "Clan"), p.object("clan")?.text("name") ?? ""))
        out.append((t("Społeczności", "Communities"), p.list("communities").map { $0.text("name") }.joined(separator: ", ")))
        out.append(("Minecraft", (p["minecraft"] as? [String] ?? []).joined(separator: ", ")))
        out.append((t("Nosi", "Wears"), (p.object("cosmeticNames") ?? [:]).values.compactMap { $0 as? String }.sorted().joined(separator: ", ")))
        return out.filter { !$0.1.isEmpty }
    }
}

// ---- "Popular among friends": what friends who share it use

/// A mod or a pack (`key` is its project, as in Found), or a server (`key` is its address).
struct Popular: Identifiable {
    let key, type, name: String, count: Int, friends: [String]
    var id: String { key }
    /// "Ola, Kuba and 2 more".
    var who: String { friends.joined(separator: ", ") + (count > friends.count ? t(" i \(count - friends.count) innych", " and \(count - friends.count) more") : "") }

    private init(_ j: Json, _ key: String) {
        self.key = key
        type = j.text("type")
        name = j.text("name").isEmpty ? key : j.text("name")
        friends = j.list("friends").map { $0.text("name") }.filter { !$0.isEmpty }
        count = max(j.int("count"), friends.count)
    }

    static func content(_ j: Json) -> [Popular] {
        guard j.yes("enabled") else { return [] }
        return j.list("content").compactMap { c -> Popular? in
            let id = c.text("id")
            func fits(_ pattern: String) -> Bool { id.range(of: "^" + pattern + "\\z", options: .regularExpression) != nil }
            switch c.text("source") {
            case "modrinth": return fits("[A-Za-z0-9]{8}") ? Popular(c, id) : nil
            case "curseforge": return fits("[0-9]{1,10}") ? Popular(c, "cf:" + id) : nil
            default: return nil
            }
        }
    }

    static func servers(_ j: Json) -> [Popular] { j.yes("enabled") ? j.list("servers").filter { Social.isAddress($0.text("address")) }.map { Popular($0, $0.text("address")) } : [] }

    /// Empty also when the server has no such lists or the admin turned them off.
    @MainActor static func ask() async -> Json { Social.shared.signedIn ? (try? await Social.shared.call("GET", "/v1/friends/popular?loader=fabric")) ?? [:] : [:] }
}

/// The first few, and a tap for all of them.
struct PopularCard<One: Identifiable, Row: View>: View {
    let list: [One]
    @ViewBuilder let row: (One) -> Row
    @State private var all = false
    private static var few: Int { 3 }
    var body: some View {
        if !list.isEmpty {
            Card {
                Heading(sign: Sign.friends, title: t("Popularne wśród znajomych", "Popular among friends"))
                ForEach(all ? list : Array(list.prefix(Self.few))) { row($0) }
                if list.count > Self.few { Small(all ? t("Pokaż mniej", "Show fewer") : t("Pokaż wszystkie (\(list.count))", "Show all (\(list.count))"), .muted) { all.toggle() } }
            }
        }
    }
}

// ---- every picture of a conversation in one place

struct MediaCard: View {
    @Environment(Launcher.self) private var app
    let id: String, group: Bool
    @State private var list: [Message]?
    @State private var said: Json = [:]
    @State private var gone: Message?

    var body: some View {
        let social = Social.shared
        Card {
            Heading(sign: Sign.picture, title: t("Zdjęcia z rozmowy", "Pictures of this chat"))
            if list == nil { Note(t("Wczytuję…", "Loading…")) } else if list?.isEmpty == true { Note(t("Nie ma tu jeszcze zdjęć.", "There are no pictures here yet.")) }
            if let l = said.object("limits") {
                let size = Int64(l.int("maxBytes")).formatted(.byteCount(style: .file))
                Note(t("Zdjęcia znikają po \(l.int("days")) dniach, największe \(size), dziennie na osobę: \(l.int("perMemberDay"))", "Pictures go away after \(l.int("days")) days, \(size) at most, a day per person: \(l.int("perMemberDay"))"))
            }
            LazyVStack(alignment: .leading, spacing: 12) {
                ForEach(list ?? []) { m in
                    VStack(alignment: .leading, spacing: 4) {
                        if let p = m.picture { ChatPicture(id: p, shape: Double(max(1, m.w)) / Double(max(1, m.h))) { try await social.picture(p) } } else { Note(t("Zdjęcie zaszyfrowane dla innego urządzenia.", "A picture encrypted for another device.")) }
                        HStack {
                            Note(ago(m.at))
                            if m.from == social.me?.id || said.yes("moderator") { Tool(sign: Sign.delete, name: t("Usuń zdjęcie", "Delete the picture")) { gone = m } }
                        }
                    }
                }
            }
            if said.yes("more"), let last = list?.last { Small(t("Starsze zdjęcia", "Older pictures"), .muted) { load(last.id) } }
        }
        .task(id: id) { load(nil) }
        .alert(t("Usunąć zdjęcie?", "Delete the picture?"), isPresented: Binding($gone), presenting: gone) { m in
            Button(t("Usuń", "Delete"), role: .destructive) {
                app.talk {
                    try await social.deletePicture(Chat(id: id, group: group), m)
                    list?.removeAll { $0.id == m.id }
                }
            }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { _ in Text(t("Zniknie u wszystkich w tej rozmowie. Tego nie da się cofnąć.", "It disappears for everyone in this chat. This cannot be undone.")) }
    }

    private func load(_ before: Int?) {
        app.talk {
            let (new, answer) = try await Social.shared.media(id, group, before)
            list = (before == nil ? [] : list ?? []) + new
            said = answer
        }
    }
}

// ---- the documents changed

/// Says what changed in the terms or the privacy policy until the player says OK.
struct LegalNotices: View {
    @Environment(Launcher.self) private var app
    @State private var list: [Json] = []
    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.offset) { _, n in
                let what = Self.title(n.text("doc")), note = n.text("note")
                Card {
                    Text(note.isEmpty ? what + "." : what + ": " + note)
                    HStack(spacing: 8) {
                        if let url = URL(string: Social.shared.server + Self.page(n.text("doc"))) { Link(destination: url) { Text(t("Zobacz zmiany", "See the changes")).font(.outfit(14, bold: true)).foregroundStyle(app.look.light).frame(minHeight: 44) } }
                        Small("OK", .muted) {
                            app.talk {
                                _ = try await Social.shared.call("POST", "/v1/me/legal-notices/ack", ["doc": n.text("doc"), "version": n.int("version")])
                                list.removeAll { $0.text("doc") == n.text("doc") }
                            }
                        }
                    }
                }
                .padding(.top, 12)
            }
        }
        // an older server has none
        .task(id: Social.shared.connected) { if Social.shared.connected { list = (try? await Social.shared.call("GET", "/v1/me/legal-notices").list("notices")) ?? [] } }
    }

    private static func title(_ doc: String) -> String {
        switch doc {
        case "privacy": t("Zaktualizowaliśmy politykę prywatności", "We updated the privacy policy")
        case "support-terms": t("Zaktualizowaliśmy regulamin wsparcia", "We updated the support terms")
        default: t("Zaktualizowaliśmy regulamin", "We updated the terms")
        }
    }

    private static func page(_ doc: String) -> String {
        switch doc {
        case "privacy": t("/polityka-prywatnosci", "/privacy")
        case "support-terms": t("/wsparcie/regulamin", "/support/terms")
        default: t("/regulamin", "/terms")
        }
    }
}

// ---- one's own Twitch and Kick channels

struct StreamsCard: View {
    @Environment(Launcher.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var now: Json?
    /// Given by the server for the page open in the browser; nil when none is.
    @State private var waiting: String?

    private static func name(_ p: String) -> String { p == "kick" ? "Kick" : "Twitch" }
    private func load() async { now = try? await Social.shared.call("GET", "/v1/me/streams") }

    var body: some View {
        VStack {
            if let now, now.yes("enabled") {
                let mine = now.list("accounts"), linked = mine.map { $0.text("platform") }
                Card {
                    Heading(sign: Sign.streams, title: t("Transmisje", "Streams"))
                    Note(t("Gdy nadajesz, znajomi widzą to przy Tobie i mogą otworzyć Twój kanał.", "While you stream, friends see it by your name and can open your channel."))
                    ForEach(Array(mine.enumerated()), id: \.offset) { _, a in
                        let name = Self.name(a.text("platform"))
                        HStack {
                            Text("\(name): \(a.text("name").isEmpty ? a.text("login") : a.text("name"))").frame(maxWidth: .infinity, alignment: .leading)
                            Tool(sign: Sign.close, name: t("Odłącz \(name)", "Unlink \(name)")) { app.talk { _ = try await Social.shared.call("DELETE", "/v1/me/streams/\(a.text("platform"))"); await load() } }
                        }
                    }
                    ForEach((now["platforms"] as? [String] ?? []).filter { ["twitch", "kick"].contains($0) && !linked.contains($0) }, id: \.self) { p in
                        Small(waiting == nil ? t("Połącz \(Self.name(p))", "Link \(Self.name(p))") : t("Czekam na przeglądarkę…", "Waiting for the browser…")) {
                            app.talk {
                                let r = try await Social.shared.call("POST", "/v1/me/streams/\(p)/start")
                                guard let url = URL(string: r.text("url")), url.scheme == "https" else { return }
                                waiting = r.text("state")
                                openURL(url)
                            }
                        }
                    }
                    if !mine.isEmpty {
                        let prefs = now.object("prefs") ?? [:]
                        Switch(title: t("Pokazuj znajomym, że nadaję", "Show friends that I am live"), on: Binding(get: { !prefs.yes("hide") }, set: { set("hide", !$0) }))
                        Switch(title: t("Powiadamiaj znajomych o początku transmisji", "Tell friends when I go live"), on: Binding(get: { !prefs.has("notify") || prefs.yes("notify") }, set: { set("notify", $0) }))
                    }
                }
            }
        }
        .task { await load() }
        .task(id: waiting) { await wait() }
    }

    private func set(_ what: String, _ on: Bool) { app.talk { _ = try await Social.shared.call("POST", "/v1/me/streams/prefs", [what: on]); await load() } }

    /// The browser is in front meanwhile: the server says when the channel is linked.
    private func wait() async {
        guard let state = waiting?.addingPercentEncoding(withAllowedCharacters: .alphanumerics) else { return }
        for _ in 0..<100 {
            try? await Task.sleep(for: .seconds(3))
            if Task.isCancelled { return }
            do {
                if try await !Social.shared.call("GET", "/v1/me/streams/poll?state=\(state)").yes("pending") { break }
            } catch let e as SocialError where e.code != "offline" {
                app.message = e.code == "already_linked" ? t("Ten kanał jest połączony z innym kontem SlashClient.", "This channel is linked to another SlashClient account.") : e.localizedDescription
                break
            } catch {} // no connection for a moment: once more
        }
        await load()
        waiting = nil
    }
}
