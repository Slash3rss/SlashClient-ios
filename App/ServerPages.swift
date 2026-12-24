import SwiftUI

/// A server from the list lista.slash3rss.dev, as core.js read it.
struct Server: Decodable, Identifiable, Equatable {
    let id, ip, name, description, motd: String
    let modes, versions: [String]
    let votes, players, most: Int
    let online, promoted: Bool
    let icon, banner, website, discord: String
}

/// What a server answered this phone; without a status it did not.
private struct Live {
    let status: ServerStatus?, icon: UIImage?, motd: AttributedString, at = Date()

    init(_ s: ServerStatus?) {
        status = s
        // the size is known before the picture is opened, and a real one has 64 points
        icon = s?.icon.flatMap { UIImage(data: $0) }.flatMap { $0.size.width <= 512 && $0.size.height <= 512 ? $0 : nil }
        motd = (s?.motd ?? []).reduce(into: AttributedString()) { all, w in
            var piece = AttributedString(w.text)
            let font = Font.outfit(12, bold: w.bold)
            piece.font = w.italic ? font.italic() : font
            if let c = w.color { piece.foregroundColor = Color(hex: UInt32(c)) }
            all += piece
        }
    }
}

@MainActor @Observable private final class Lives {
    static let shared = Lives()
    var all: [String: Live] = [:]
    @ObservationIgnored private var busy = 0

    /// Asks when the server comes on screen, and again after a minute; a few at a time, so a long list does not choke a phone's connection.
    func ask(_ ip: String) async {
        do {
            try await Task.sleep(for: .milliseconds(400)) // the list may be just rushing by
            while busy >= 6 { try await Task.sleep(for: .milliseconds(100)) }
        } catch { return }
        if let old = all[ip], old.at.timeIntervalSinceNow > -60 { return }
        busy += 1
        defer { busy -= 1 }
        all[ip] = Live(try? await ServerStatus.of(ip))
    }
}

extension LastPlace {
    /// The server's own icon, or the picture the game made of the world.
    @MainActor func picture(_ dir: URL) async -> UIImage? {
        switch self {
        case .server(let ip):
            await Lives.shared.ask(ip)
            return Lives.shared.all[ip]?.icon
        case .world(let name): return UIImage(contentsOfFile: dir.appending(path: "saves/\(name)/icon.png").path)
        }
    }
}

/// Only a server's own page says these; `bars` are players on average, for the last 1, 7 and 30 days.
private struct More: Decodable { let views, record: Int; let since: String; let bars: [String: [Double]]; let reviews: [Review] }
private struct Review: Decodable { let user, picture, text, date: String; let rating: Int }

private struct WebPicture: View {
    let url: String
    var body: some View { AsyncImage(url: URL(string: url)) { $0.resizable() } placeholder: { Color.well }.accessibilityHidden(true) }
}

struct ServersPage: View {
    @Environment(Launcher.self) private var app
    @State private var list: [Server]?
    @State private var trouble = false
    @State private var query = ""
    @State private var mode = ""
    @State private var sort = 0
    @State private var open: Server?
    @State private var popular: [Popular] = []
    @State private var unknown: String?
    @State private var round = 0
    @State private var most = 40

    var body: some View {
        let shown = found
        ZStack {
            Page(title: t("Serwery", "Servers")) {
                HStack(spacing: 4) {
                    Field(name: t("Nazwa albo adres", "Name or address"), text: $query)
                    Tool(sign: Sign.refresh, name: t("Odśwież", "Refresh")) {
                        Lives.shared.all = [:]
                        round += 1
                        Task { await load() }
                    }
                }
                let every = t("Wszystkie tryby", "All modes"), sorts = [t("Głosy", "Votes"), t("Gracze", "Players"), t("Nazwa", "Name")]
                HStack(spacing: 12) {
                    Pick(label: t("Tryb", "Mode"), value: mode.isEmpty ? every : mode) {} options: {
                        Button(every) { mode = "" }
                        ForEach(Set((list ?? []).flatMap(\.modes)).sorted(), id: \.self) { m in Button(m) { mode = m } }
                    }
                    Pick(label: t("Kolejność", "Order"), value: sorts[sort]) {} options: { ForEach(0..<3, id: \.self) { i in Button(sorts[i]) { sort = i } } }
                }
                if query.isEmpty {
                    PopularCard(list: popular) { p in
                        let known = list?.first { Self.key($0.ip) == Self.key(p.key) }
                        // of a server we do not list only its name and what it answers itself
                        let s = known ?? Server(id: "", ip: p.key, name: p.name, description: "", motd: "", modes: [], versions: [], votes: 0, players: 0, most: 0, online: true, promoted: false, icon: "", banner: "", website: "", discord: "")
                        ServerRow(s: s, round: round, who: t("Grają: ", "Playing: ") + p.who) { if known == nil { unknown = p.key } else { open = known } }
                    }
                }
                if trouble { Note(t("Nie udało się pobrać listy serwerów. Sprawdź internet i odśwież.", "The server list could not be loaded. Check your connection and refresh."), .bad) } else if list == nil {
                    Note(t("Wczytuję…", "Loading…"))
                } else if shown.isEmpty { Note(t("Żaden serwer nie pasuje.", "No server fits.")) }
                LazyVStack(spacing: 10) {
                    ForEach(shown.prefix(most)) { s in ServerRow(s: s, round: round) { open = s } }
                    if shown.count > most { Item(sign: Sign.down, title: t("Pokaż więcej", "Show more"), note: "") { most += 40 } }
                }
            }
            // over the list, which so stays where the player left it
            .opacity(open == nil ? 1 : 0).allowsHitTesting(open == nil).accessibilityHidden(open != nil)
            if let open { ServerPage(s: open) { self.open = nil } }
        }
        .task { await load() }
        .task { popular = Popular.servers(await Popular.ask()) }
        .onChange(of: query + mode + "\(sort)") { most = 40 }
        .alert(t("Zagrać na \(unknown ?? "")?", "Play on \(unknown ?? "")?"), isPresented: Binding($unknown), presenting: unknown) { at in
            Button(t("Dołącz", "Join")) { app.join(at) }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { _ in Text(t("Tego serwera nie ma na naszej liście, ale grają na nim znajomi. Gra uruchomi się z wybranym profilem.", "This server is not on our list, but friends play on it. The game starts with the chosen profile.")) }
    }

    /// An address the way two are compared: "Play.SkyUp.pl:25565" is "play.skyup.pl".
    private static func key(_ address: String) -> String { address.lowercased().replacingOccurrences(of: #"\.*(:25565)?$"#, with: "", options: .regularExpression) }

    private var found: [Server] {
        let asked = query.trimmingCharacters(in: .whitespaces)
        return (list ?? []).filter { (asked.isEmpty || $0.name.localizedCaseInsensitiveContains(asked) || $0.ip.localizedCaseInsensitiveContains(asked)) && (mode.isEmpty || $0.modes.contains(mode)) }.sorted { a, b in
            // promoted servers stay on top, like on the website
            if a.promoted != b.promoted { return a.promoted }
            switch sort {
            case 0: return a.votes > b.votes
            case 1: return a.players > b.players
            default: return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
        }
    }

    private func load() async {
        trouble = false
        do { list = try await Core.shared.call("servers") } catch { trouble = list == nil }
    }
}

/// A server on the list; `who` of the friends plays there.
private struct ServerRow: View {
    @Environment(Launcher.self) private var app
    let s: Server, round: Int
    var who = ""
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: 12) {
                ServerIcon(s: s, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.name).font(.outfit(15, bold: true)).lineLimit(1)
                    Text(s.ip).font(.outfit(13)).foregroundStyle(app.look.light).lineLimit(1)
                    Motd(s: s)
                    if !who.isEmpty { Text(who).font(.outfit(13)).foregroundStyle(app.look.light).lineLimit(1) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Players(s: s)
            }
            .padding(14).glass(edge: s.promoted ? Color.gold.opacity(0.35) : .glassEdge)
        }
        .buttonStyle(Pressed())
        .task(id: round) { await Lives.shared.ask(s.ip) }
    }
}

private struct ServerIcon: View {
    let s: Server, size: Double
    var body: some View {
        Group { if let icon = Lives.shared.all[s.ip]?.icon { Image(uiImage: icon).resizable().accessibilityHidden(true) } else { WebPicture(url: s.icon) } }
            .frame(width: size, height: size).clipShape(.rect(cornerRadius: 8))
    }
}

private struct Motd: View {
    let s: Server
    var body: some View {
        if let live = Lives.shared.all[s.ip], !live.motd.characters.isEmpty { Text(live.motd).foregroundStyle(Color.muted).lineLimit(2) } else if !s.motd.isEmpty {
            Text(s.motd).font(.outfit(12)).foregroundStyle(Color.muted).lineLimit(2)
        }
    }
}

/// Players and the answer time; a server the list sees but this phone cannot reach is not called offline.
private struct Players: View {
    let s: Server
    var body: some View {
        let live = Lives.shared.all[s.ip], status = live?.status, players = status?.players ?? s.players, most = status?.most ?? s.most
        VStack(alignment: .trailing, spacing: 2) {
            if live != nil, status == nil, !s.online { Text("Offline").font(.outfit(13, bold: true)).foregroundStyle(Color.bad) } else {
                Text("\(players) / \(most)").font(.outfit(13, bold: true)).foregroundStyle(Color.ink).accessibilityLabel(t("Gracze: \(players) z \(most)", "Players: \(players) of \(most)"))
                if let ping = status?.ping { Text("\(ping) ms").font(.outfit(12)).foregroundStyle(ping < 80 ? Color.good : ping < 200 ? Color.gold : Color.bad) } else {
                    Text(live == nil ? "…" : t("bez pingu", "no ping")).font(.outfit(12)).foregroundStyle(Color.muted)
                }
            }
        }
        .lineLimit(1).fixedSize()
    }
}

private struct ServerPage: View {
    @Environment(Launcher.self) private var app
    @Environment(\.openURL) private var openURL
    let s: Server
    let close: () -> Void
    @State private var more: More?
    @State private var trouble = false
    @State private var days = "1"

    var body: some View {
        let site = "https://lista.slash3rss.dev/server/" + s.id
        Page(title: s.name, back: close) {
            if !s.banner.isEmpty { WebPicture(url: s.banner).aspectRatio(468 / 60, contentMode: .fit).clipShape(.rect(cornerRadius: 10)) }
            Card {
                HStack(spacing: 12) {
                    ServerIcon(s: s, size: 56)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.ip).font(.outfit(15, bold: true)).foregroundStyle(app.look.light).textSelection(.enabled)
                        if s.promoted { Text(t("Promowany", "Promoted")).font(.outfit(12)).foregroundStyle(Color.gold) }
                    }
                    Spacer(minLength: 0)
                    Tool(sign: Sign.copy, name: t("Kopiuj adres", "Copy the address")) { UIPasteboard.general.string = s.ip }
                    Players(s: s)
                }
                Motd(s: s)
                Pick(label: t("Profil", "Profile"), value: app.profile.name) {} options: {
                    ForEach(Profiles.visible()) { p in
                        Button(p.name + (s.versions.contains(p.version) ? t(" · pasuje", " · fits") : "")) {
                            Profiles.choose(p)
                            app.profile = p
                        }
                    }
                }
                if !s.versions.isEmpty, !s.versions.contains(app.profile.version) {
                    Note(t("Serwer nie podaje, że działa z Minecraftem \(app.profile.version). Może nie wpuścić.", "The server does not say it works with Minecraft \(app.profile.version). It may not let you in."), .gold)
                }
                Primary(t("GRAJ", "PLAY")) {
                    app.join(s.ip)
                }
                .disabled(app.starting || app.progress != nil)
            }
            Item(sign: Sign.add, title: t("Dodaj do gry", "Add to the game"), note: t("Do listy serwerów profilu „\(app.profile.name)”", "To the server list of the profile “\(app.profile.name)”")) {
                app.talk {
                    let new = try ServerFile.add(s.name, s.ip, to: app.profile)
                    app.message = new ? t("Serwer jest na liście w grze.", "The server is on the game's list.") : t("Ten serwer jest już na liście w grze.", "This server is already on the game's list.")
                }
            }
            VoteItem(server: s) { go(site) }
            if !s.website.isEmpty { Item(sign: Sign.web, title: t("Strona serwera", "The server's website"), note: s.website) { go(s.website) } }
            if !s.discord.isEmpty { Item(sign: Sign.discord, title: "Discord", note: s.discord) { go(s.discord) } }
            about
            if let more { players(more); reviews(more, site) } else { Note(trouble ? t("Reszty nie udało się wczytać. Sprawdź internet.", "The rest could not be loaded. Check your connection.") : t("Wczytuję…", "Loading…")) }
        }
        .task { await Lives.shared.ask(s.ip) }
        .task { do { more = try await Core.shared.call("server", s.id) } catch { trouble = true } }
    }

    private func go(_ address: String) { if let url = URL(string: address) { openURL(url) } }

    private var about: some View {
        Card {
            Heading(sign: Sign.servers, title: t("O serwerze", "About the server"))
            if !s.description.isEmpty { Text(s.description) }
            if !s.modes.isEmpty { Note(t("Tryby: ", "Modes: ") + s.modes.joined(separator: ", ")) }
            if !s.versions.isEmpty { Note(t("Wersje: ", "Versions: ") + s.versions.prefix(40).joined(separator: ", ")) }
            if let more {
                Flow {
                    ForEach([(t("Rekord graczy", "Most players"), "\(more.record)"), (t("Wyświetlenia", "Views"), "\(more.views)"), (t("Na liście od", "On the list since"), more.since)].filter { !["", "0"].contains($0.1) }, id: \.0) { name, value in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name).font(.outfit(12)).foregroundStyle(Color.muted)
                            Text(value).font(.outfit(15, bold: true))
                        }
                        .padding(.trailing, 12)
                    }
                }
            }
        }
    }

    private func players(_ more: More) -> some View {
        Card {
            Heading(sign: Sign.fps, title: t("Gracze", "Players"))
            Chips(options: [("1", t("24 godziny", "24 hours")), ("7", t("7 dni", "7 days")), ("30", t("30 dni", "30 days"))], chosen: days) { days = $0 }
            let bars = more.bars[days] ?? [], top = max(1, bars.max() ?? 1)
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(Array(bars.enumerated()), id: \.offset) { _, n in Rectangle().fill(n > 0 ? app.look.accent : Color.faint.opacity(0.3)).frame(height: max(2, 110 * n / top)) }
            }
            .frame(height: 110, alignment: .bottom).accessibilityHidden(true)
            Note(t("Najwięcej na wykresie: \(Int(top))", "Highest bar: \(Int(top))"))
        }
    }

    private func reviews(_ more: More, _ site: String) -> some View {
        Card {
            Heading(sign: Sign.star, title: t("Opinie", "Reviews") + (more.reviews.isEmpty ? "" : " (\(more.reviews.count))"))
            if more.reviews.isEmpty { Note(t("Nie ma jeszcze opinii o tym serwerze.", "There are no reviews of this server yet.")) }
            ForEach(Array(more.reviews.enumerated()), id: \.offset) { _, r in
                HStack(alignment: .top, spacing: 12) {
                    WebPicture(url: r.picture).frame(width: 36, height: 36).clipShape(.circle)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(r.user).font(.outfit(15, bold: true))
                        HStack(spacing: 8) {
                            Icon(sign: String(repeating: Sign.star, count: r.rating), color: .gold, size: 11)
                            Text(r.date).font(.outfit(12)).foregroundStyle(Color.muted)
                        }
                        .accessibilityElement().accessibilityLabel(t("Ocena \(r.rating) na 5, \(r.date)", "Rated \(r.rating) of 5, \(r.date)"))
                        Text(r.text).font(.outfit(14))
                    }
                }
            }
            Item(sign: Sign.edit, title: t("Napisz opinię na stronie listy", "Write a review on the list's website"), note: "lista.slash3rss.dev") { go(site) }
        }
    }
}

/// Other authors' programs inside the app, with their licences.
struct LicencesPage: View {
    @Environment(\.openURL) private var openURL
    @State private var opened = ""

    private struct One { let name, use, kind, site, text: String }
    private static let all: [One] = {
        let folder = Bundle.main.bundleURL.appending(path: "natives/licenses"), java = Bundle.main.bundleURL.appending(path: "java/legal/java.base/LICENSE")
        func text(_ name: String) -> String { (try? String(contentsOf: folder.appending(path: name + ".txt"), encoding: .utf8)) ?? "" }
        return [
            One(name: "SDL", use: t("Okno gry, dotyk i pady", "The game's window, touch and gamepads"), kind: "zlib", site: "https://www.libsdl.org", text: text("SDL")),
            One(name: "LWJGL", use: t("Łączy Minecrafta z telefonem", "Connects Minecraft with the phone"), kind: "BSD-3-Clause", site: "https://www.lwjgl.org", text: text("LWJGL")),
            One(name: "MoltenVK", use: t("Grafika gry na układzie Apple", "The game's graphics on Apple's chip"), kind: "Apache-2.0", site: "https://github.com/KhronosGroup/MoltenVK", text: text("MoltenVK")),
            One(name: "OpenAL Soft", use: t("Dźwięk w grze", "Sound in the game"), kind: "LGPL-2.0", site: "https://github.com/kcat/openal-soft", text: text("OpenAL Soft")),
            One(name: "FreeType", use: t("Rysuje litery w grze", "Draws letters in the game"), kind: "FTL", site: "https://freetype.org", text: text("FreeType")),
            One(name: "SPIRV-Cross", use: t("Przygotowuje shadery dla grafiki", "Prepares shaders for the graphics chip"), kind: "Apache-2.0", site: "https://github.com/KhronosGroup/SPIRV-Cross", text: text("SPIRV-Cross")),
            One(name: "shaderc", use: t("Przygotowuje shadery dla grafiki", "Prepares shaders for the graphics chip"), kind: "Apache-2.0", site: "https://github.com/google/shaderc", text: text("shaderc")),
            One(name: "JNA", use: t("Pozwala grze wołać funkcje telefonu", "Lets the game call the phone's functions"), kind: "Apache-2.0, LGPL-2.1", site: "https://github.com/java-native-access/jna", text: text("JNA")),
            One(name: "libffi", use: t("Pozwala grze wołać funkcje telefonu", "Lets the game call the phone's functions"), kind: "MIT", site: "https://github.com/libffi/libffi", text: text("libffi")),
            One(name: "StikJIT", use: t("Włącza JIT", "Turns JIT on"), kind: "MPL-2.0", site: "https://github.com/StikDebug/StikJIT", text: text("StikJIT")),
            One(name: "idevice", use: t("Włącza JIT", "Turns JIT on"), kind: "MIT", site: "https://github.com/jkcoxson/idevice", text: text("idevice")),
            One(name: "OpenJDK 25", use: t("Java, w której działa Minecraft", "The Java that Minecraft runs in"), kind: "GPL-2.0 + Classpath Exception", site: "https://openjdk.org", text: (try? String(contentsOf: java, encoding: .utf8)) ?? ""),
            One(name: "Fabric Loader, Fabric API", use: t("Uruchamia mody", "Runs mods"), kind: "Apache-2.0", site: "https://fabricmc.net", text: ""),
            One(name: "Outfit", use: t("Krój pisma w launcherze", "The launcher's font"), kind: "OFL-1.1", site: "https://github.com/Outfitio/Outfit-Fonts", text: ""),
            One(name: "Font Awesome Free", use: t("Ikony w launcherze", "The launcher's icons"), kind: "OFL-1.1, CC BY 4.0", site: "https://fontawesome.com", text: ""),
        ]
    }()

    var body: some View {
        Page(title: t("Licencje", "Licences")) {
            Note(t("SlashClient korzysta z tych darmowych programów innych autorów. Dotknij nazwy, żeby przeczytać licencję.", "SlashClient uses these free programs by other authors. Touch a name to read its licence."))
            ForEach(Self.all, id: \.name) { l in
                Card {
                    HStack(spacing: 4) {
                        Button { if l.text.isEmpty { openURL(URL(string: l.site)!) } else { opened = opened == l.name ? "" : l.name } } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.name).font(.outfit(16, bold: true))
                                Text(l.use).font(.outfit(13))
                                Text(l.kind).font(.outfit(13)).foregroundStyle(Color.muted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                        }
                        .buttonStyle(Pressed())
                        Tool(sign: Sign.link, name: t("Strona: \(l.name)", "Website: \(l.name)")) { openURL(URL(string: l.site)!) }
                    }
                    // in pieces: one text of hundreds of lines is slow to draw
                    if opened == l.name {
                        LazyVStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(l.text.components(separatedBy: "\n\n").enumerated()), id: \.offset) { _, part in Text(part).font(.outfit(12)).foregroundStyle(Color.muted) }
                        }
                    }
                }
            }
        }
    }
}
