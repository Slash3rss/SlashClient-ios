import SwiftUI

/// Profiles given to someone by a short code; the same codes as in the launcher for a PC and for Android.
enum Shares {
    /// Without 0 and O, 1, I and L, like the server's.
    private static let letters = Set("ABCDEFGHJKMNPQRSTUVWXYZ23456789")

    /// A profile's code as typed or pasted, also with words around it; nil when there is none.
    static func code(_ typed: String) -> String? {
        guard typed.count <= 200 else { return nil }
        func good(_ c: String) -> String? { c.count == 8 && c.allSatisfy(letters.contains) ? c : nil }
        let text = typed.uppercased()
        if let whole = good(text.filter { !$0.isWhitespace && $0 != "-" }) { return whole }
        guard let m = text.firstMatch(of: #/(?:^|[^A-Z0-9])([A-Z0-9]{4})-?([A-Z0-9]{4})(?![A-Z0-9])/#) else { return nil }
        return good(String(m.1 + m.2))
    }

    /// ABCD-EFGH is easier to read out.
    static func shown(_ code: String) -> String { "\(code.prefix(4))-\(code.dropFirst(4))" }

    /// The names in a settings file under which it seems to hold a password or a token.
    static func secrets(_ text: String) -> [String] {
        var found = text.matches(of: #/["']?([\w.-]{2,64})["']?\s*[:=]\s*(?:"([^"\n]*)"|'([^'\n]*)'|([^\s,;#}\]"']+))/#).filter { m in
            let value = (m.2 ?? m.3 ?? m.4 ?? "").trimmingCharacters(in: .whitespaces)
            guard value.count >= 4 else { return false }
            let named = m.1.firstMatch(of: #/pass(word|wd|phrase)?|token|secret|api[_-]?key|private[_-]?key|access[_-]?key|auth[_-]?key|webhook|credentials?/#.ignoresCase()) != nil
            let harmless = value.wholeMatch(of: #/(true|false|null|none|nil|undefined|yes|no|on|off|default|changeme|your[\w-]*|<[^>]*>|\$\{[^}]*\}|-?\d+(\.\d+)?)/#.ignoresCase()) != nil
            let about = m.1.firstMatch(of: #/(count|length|size|enabled|visible|timeout|duration|limit|max|min)$/#.ignoresCase()) != nil
            return named && !harmless && !about
        }.map { String($0.1) }
        if text.firstMatch(of: #/https://(?:\w+\.)?discord(?:app)?\.com/api/webhooks/\d+/[\w-]+/#) != nil { found.append("webhook URL") }
        return Array(NSOrderedSet(array: found).array.prefix(6)) as? [String] ?? []
    }

    /// Files that should not go to someone else unasked: with what looks like a secret in them, or (no names) too big to search.
    static func risky(_ p: Profile, options: Bool) -> [String: [String]] {
        var names = options ? ["options.txt"] : []
        for folder in Modpacks.config {
            guard let all = FileManager.default.enumerator(atPath: p.dir.appending(path: folder).path) else { continue }
            for case let name as String in all where name.firstMatch(of: #/\.(json5?|jsonc|toml|properties|cfg|conf|ini|ya?ml|txt|js|snbt)$/#.ignoresCase()) != nil { names.append(folder + "/" + name) }
        }
        var found: [String: [String]] = [:]
        for name in names {
            guard let data = try? Data(contentsOf: p.dir.appending(path: name), options: .mappedIfSafe) else { continue }
            if data.count > 1 << 20 { found[name] = [] } else if case let keys = secrets(String(decoding: data, as: UTF8.self)), !keys.isEmpty { found[name] = keys }
        }
        if case let keys = secrets(p.java), !keys.isEmpty { found[Modpacks.ours] = keys }
        return found
    }

    static func fits(_ data: Data, _ max: Int64) throws {
        guard max == 0 || data.count <= max else { throw Problem(t("Ten profil po spakowaniu ma \(data.count >> 20) MB, a serwer przyjmuje najwyżej \(max >> 20) MB.", "This profile takes \(data.count >> 20) MB when packed, and the server takes \(max >> 20) MB at most.")) }
    }

    /// Packs the profile and gives it a code.
    static func share(_ p: Profile, worlds: Bool, options: Bool, servers: Bool, without: Set<String>, _ max: Int64) async throws -> String {
        let file = try await Task.detached { try await Modpacks.save(p, worlds: worlds, options: options, servers: servers, without: without) }.value
        defer { try? FileManager.default.removeItem(at: file) }
        let data = try Data(contentsOf: file, options: .mappedIfSafe)
        try fits(data, max)
        return try await Social.shared.share(data, p.name, p.version, p.loaderName.lowercased())
    }
}

/// Getting a profile by a code, and giving one's own.
struct SharePage: View {
    @Environment(Launcher.self) private var app
    @State private var typed = ""
    @State private var round = 0
    @State private var codes = false

    var body: some View {
        Page(title: t("Konto i kody", "Account and codes"), back: { app.screen = .profiles }) {
            if let done = app.progress { Note(t("Pobieram… \(Int(done * 100))%", "Downloading… \(Int(done * 100))%"), app.look.light) }
            Chips(options: [(false, t("Na koncie", "On the account")), (true, t("Kody", "Codes"))], chosen: codes) { codes = $0 }
            if codes { typing }
            if !Social.shared.signedIn { SignInCard() } else if codes {
                Asked(path: "/v1/profile-shares", key: round) { Codes(all: $0) { round += 1 } }
            } else { Asked(path: "/v1/cloud-profiles", key: round) { CloudCard(all: $0) { round += 1 } } }
        }
    }

    private var typing: some View {
        Card {
            Heading(sign: Sign.take, title: t("Masz kod profilu?", "Got a profile's code?"))
            Note(t("Wpisz kod od znajomego, z telefonu albo z launchera na komputerze. Powstanie nowy profil.", "Type a friend's code, from a phone or from the launcher on a PC. It makes a new profile."))
            Field(name: t("Kod, np. ABCD-EFGH", "Code, like ABCD-EFGH"), text: $typed).textInputAutocapitalization(.characters)
            Primary(t("Pobierz profil", "Get the profile")) {
                guard let code = Shares.code(typed) else { return app.message = t("To nie wygląda na kod profilu. Ma 8 liter i cyfr.", "This does not look like a profile's code. It has 8 letters and digits.") }
                Task { await app.unpack { try await Social.shared.shared(code) } }
            }
            .disabled(typed.isEmpty || app.progress != nil)
        }
    }
}

private struct Codes: View {
    @Environment(Launcher.self) private var app
    let all: Json, changed: () -> Void
    @State private var chosen = Profiles.current()
    @State private var busy = false
    @State private var dropped: String?
    @State private var worlds = false
    @State private var options = false
    @State private var servers = false
    /// Files that may hold a password, and those the player lets go anyway.
    @State private var risky: [String: [String]] = [:]
    @State private var allowed: Set<String> = []

    var body: some View {
        let limits = all.object("limits") ?? [:], shares = all.list("shares")
        VStack(alignment: .leading, spacing: 12) {
            Card {
                Heading(sign: Sign.share, title: t("Udostępnij profil kodem", "Share a profile by a code"))
                Chips(options: Profiles.all().filter { !$0.deleted }.map { ($0.dir, $0.name) }, chosen: chosen.dir) { dir in chosen = Profiles.all().first { $0.dir == dir } ?? chosen }
                Note(t("Pójdą mody i ich ustawienia. Każdy, kto ma kod, może pobrać kopię. Kod działa \(limits.int("days")) dni.", "Mods and their settings go. Anyone with the code can get a copy. The code works for \(limits.int("days")) days."))
                Switch(title: t("Także światy", "Worlds too"), on: $worlds)
                Switch(title: t("Także opcje gry", "The game's options too"), on: $options)
                Switch(title: t("Także lista serwerów", "The server list too"), on: $servers)
                if !risky.isEmpty {
                    Note(t("W tych plikach mogą być hasła albo tokeny, więc zostaną na telefonie. Włącz te, które na pewno można dać innym.", "These files may hold passwords or tokens, so they stay on the phone. Turn on those that are surely fine to give to others."), .gold)
                    ForEach(risky.sorted { $0.key < $1.key }, id: \.key) { file, keys in
                        Switch(title: (file == Modpacks.ours ? t("Dodatkowe argumenty Javy", "More Java arguments") : file) + "\n" + (keys.isEmpty ? t("za duży, żeby go sprawdzić", "too big to check") : keys.joined(separator: ", ")), on: Binding(get: { allowed.contains(file) }, set: { if $0 { allowed.insert(file) } else { allowed.remove(file) } }))
                    }
                }
                if busy { Note(t("Pakuję i wysyłam…", "Packing and sending…"), app.look.light) }
                Primary(t("Utwórz kod", "Make a code")) {
                    busy = true
                    app.talk {
                        defer { busy = false }
                        let p = chosen, options = self.options, found = await Task.detached { Shares.risky(p, options: options) }.value
                        // the player looks at the list first; a second tap sends
                        guard Set(found.keys).isSubset(of: risky.keys) else {
                            risky = found
                            app.message = t("Sprawdź listę plików, w których mogą być hasła, i dotknij jeszcze raz.", "Look at the list of files that may hold passwords, and tap again.")
                            return
                        }
                        let code = Shares.shown(try await Shares.share(p, worlds: worlds, options: options, servers: servers, without: Set(found.keys).subtracting(allowed), Int64(limits.int("maxBytes"))))
                        UIPasteboard.general.string = code
                        app.message = t("Kod profilu „\(p.name)”: \(code). Jest już skopiowany.", "The code of “\(p.name)”: \(code). It is copied already.")
                        changed()
                    }
                }
                .disabled(busy)
            }
            if !shares.isEmpty {
                Card {
                    Heading(sign: Sign.key, title: t("Twoje kody", "Your codes"))
                    ForEach(Array(shares.enumerated()), id: \.offset) { _, s in one(s) }
                }
            }
        }
        .onChange(of: chosen.dir) { forget() }
        .onChange(of: options) { forget() }
        .alert(t("Usunąć kod \(Shares.shown(dropped ?? ""))?", "Delete the code \(Shares.shown(dropped ?? ""))?"), isPresented: Binding($dropped), presenting: dropped) { code in
            Button(t("Usuń", "Delete"), role: .destructive) {
                app.talk {
                    _ = try await Social.shared.call("DELETE", "/v1/profile-shares/" + code)
                    changed()
                }
            }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { _ in Text(t("Nikt więcej nie pobierze nim profilu. Kto już pobrał, ten ma swoją kopię.", "Nobody else can get the profile with it. Those who did keep their copy.")) }
    }

    private func forget() {
        risky = [:]
        allowed = []
    }

    private func one(_ s: Json) -> some View {
        let code = s.text("code"), shown = Shares.shown(code), until = Date(timeIntervalSince1970: Double(s.int("expiresAt")) / 1000).formatted(date: .abbreviated, time: .omitted)
        return HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(shown).font(.outfit(16, bold: true)).foregroundStyle(Color.gold)
                Text("\(s.text("name")) · Minecraft \(s.text("gameVersion")) · \(Int64(s.int("size")).formatted(.byteCount(style: .file)))").font(.outfit(13)).foregroundStyle(Color.muted)
                Text(t("Pobrania: \(s.int("downloads")) · działa do \(until)", "Downloads: \(s.int("downloads")) · works until \(until)")).font(.outfit(13)).foregroundStyle(Color.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Tool(sign: Sign.copy, name: t("Kopiuj kod \(shown)", "Copy the code \(shown)"), color: app.look.light) {
                UIPasteboard.general.string = shown
                app.message = t("Kod skopiowany.", "The code is copied.")
            }
            ShareLink(item: t("Mój profil „\(s.text("name"))” w SlashClient: \(shown)", "My profile “\(s.text("name"))” in SlashClient: \(shown)")) { Icon(sign: Sign.share, color: app.look.light).frame(width: 44, height: 44) }.accessibilityLabel(t("Wyślij kod \(shown)", "Send the code \(shown)"))
            Tool(sign: Sign.delete, name: t("Usuń kod \(shown)", "Delete the code \(shown)")) { dropped = code }
        }
    }
}
