import SwiftUI

/// A server from the list lista.slash3rss.dev, as core.js read it.
struct Server: Decodable, Identifiable, Equatable {
    let id, ip, name, description, motd: String
    let modes, versions: [String]
    let votes, players, most: Int
    let online, promoted: Bool
    let icon, banner, website, discord: String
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
    @State private var most = 40

    var body: some View {
        let shown = found
        ZStack {
            Page(title: t("Serwery", "Servers")) {
                HStack(spacing: 4) {
                    Field(name: t("Nazwa albo adres", "Name or address"), text: $query)
                    Tool(sign: Sign.undo, name: t("Odśwież", "Refresh")) { Task { await load() } }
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
                        let s = list?.first { $0.ip.lowercased() == p.key.lowercased() }, name = s?.name ?? p.name
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(name).font(.outfit(15, bold: true)).lineLimit(1)
                                Text(t("Grają: ", "Playing: ") + p.who).font(.outfit(13)).foregroundStyle(Color.muted).lineLimit(2)
                            }
                            Spacer(minLength: 0)
                            if let s { Tool(sign: Sign.list, name: t("Pokaż: \(name)", "Show: \(name)")) { open = s } }
                            Tool(sign: Sign.play, name: t("Dołącz: \(name)", "Join: \(name)"), color: app.look.light) { app.join(p.key) }
                        }
                        .frame(minHeight: 48)
                    }
                }
                if trouble { Note(t("Nie udało się pobrać listy serwerów. Sprawdź internet i odśwież.", "The server list could not be loaded. Check your connection and refresh."), .bad) } else if list == nil {
                    Note(t("Wczytuję…", "Loading…"))
                } else if shown.isEmpty { Note(t("Żaden serwer nie pasuje.", "No server fits.")) }
                LazyVStack(spacing: 10) {
                    ForEach(shown.prefix(most)) { row($0) }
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
    }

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

    private func row(_ s: Server) -> some View {
        Button { open = s } label: {
            HStack(spacing: 12) {
                WebPicture(url: s.icon).frame(width: 48, height: 48).clipShape(.rect(cornerRadius: 8))
                VStack(alignment: .leading, spacing: 2) {
                    Text(s.name).font(.outfit(15, bold: true)).lineLimit(1)
                    Text(s.ip).font(.outfit(13)).foregroundStyle(app.look.light).lineLimit(1)
                    if !s.motd.isEmpty { Text(s.motd).font(.outfit(12)).foregroundStyle(Color.muted).lineLimit(2) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Players(s: s)
            }
            .padding(14).glass(edge: s.promoted ? Color.gold.opacity(0.35) : .glassEdge)
        }
        .buttonStyle(Pressed())
    }

    private func load() async {
        trouble = false
        do { list = try await Core.shared.call("servers") } catch { trouble = list == nil }
    }
}

private struct Players: View {
    let s: Server
    var body: some View {
        Text(s.online ? "\(s.players) / \(s.most)" : "Offline").font(.outfit(13, bold: true)).foregroundStyle(s.online ? Color.ink : Color.bad)
            .accessibilityLabel(s.online ? t("Gracze: \(s.players) z \(s.most)", "Players: \(s.players) of \(s.most)") : "Offline")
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
    @State private var now: ServerStatus?

    var body: some View {
        let site = "https://lista.slash3rss.dev/server/" + s.id
        Page(title: s.name, back: close) {
            if !s.banner.isEmpty { WebPicture(url: s.banner).aspectRatio(468 / 60, contentMode: .fit).clipShape(.rect(cornerRadius: 10)) }
            Card {
                HStack(spacing: 12) {
                    WebPicture(url: s.icon).frame(width: 56, height: 56).clipShape(.rect(cornerRadius: 8))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.ip).font(.outfit(15, bold: true)).foregroundStyle(app.look.light).textSelection(.enabled)
                        if s.promoted { Text(t("Promowany", "Promoted")).font(.outfit(12)).foregroundStyle(Color.gold) }
                    }
                    Spacer(minLength: 0)
                    Tool(sign: Sign.copy, name: t("Kopiuj adres", "Copy the address")) { UIPasteboard.general.string = s.ip }
                    Players(s: s)
                }
                if let now { Note(t("Teraz: \(now.players) / \(now.most) graczy, \(now.ping) ms", "Now: \(now.players) / \(now.most) players, \(now.ping) ms")) }
                if !s.motd.isEmpty { Note(s.motd) }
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
            if !s.discord.isEmpty { Item(sign: Sign.chat, title: "Discord", note: s.discord) { go(s.discord) } }
            about
            if let more { players(more); reviews(more, site) } else { Note(trouble ? t("Reszty nie udało się wczytać. Sprawdź internet.", "The rest could not be loaded. Check your connection.") : t("Wczytuję…", "Loading…")) }
        }
        .task { now = try? await ServerStatus.of(s.ip) }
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
