import SwiftUI

/// A profile's mods and their settings as they were at `at`.
struct Snapshot: Identifiable, Equatable {
    let dir: URL, at: Date, label: String, version: String, size: Int64
    var id: String { dir.lastPathComponent }
}

/// Copies of a profile's mods and settings of mods, made by hand and before a change of the version; worlds have copies of their own.
/// The same folders as in the launcher for Android.
enum Snapshots {
    static let folder = "snapshots"
    private static let most = 5, parts = ["mods", "config", "defaultconfigs", "kubejs", "scripts", "modrinth.json", Modpacks.file, Hands.file]
    private static let files = FileManager.default

    static func list(_ p: Profile) -> [Snapshot] {
        ((try? files.contentsOfDirectory(at: p.dir.appending(path: folder), includingPropertiesForKeys: nil)) ?? []).compactMap { dir in
            guard let data = try? Data(contentsOf: dir.appending(path: "snapshot.json")), case let j = Json.of(data), !j.text("version").isEmpty else { return nil }
            return Snapshot(dir: dir, at: Date(timeIntervalSince1970: Double(j.int("at")) / 1000), label: j.text("label"), version: j.text("version"), size: Int64(j.int("size")))
        }
        .sorted { $0.at > $1.at }
    }

    /// iOS shares the space of a copied file until one of the two changes, so a copy takes almost none.
    @discardableResult static func make(_ p: Profile, _ label: String) throws -> Snapshot {
        let root = p.dir.appending(path: folder), part = root.appending(path: "new.part")
        var now = Int(Date.now.timeIntervalSince1970 * 1000)
        // two within one thousandth of a second
        while files.fileExists(atPath: root.appending(path: "\(now)").path) { now += 1 }
        try? files.removeItem(at: part)
        defer { try? files.removeItem(at: part) }
        try files.createDirectory(at: part.appending(path: "files"), withIntermediateDirectories: true)
        var size: Int64 = 0
        for name in parts where files.fileExists(atPath: p.dir.appending(path: name).path) {
            size += Storage.size(p.dir.appending(path: name))
            try files.copyItem(at: p.dir.appending(path: name), to: part.appending(path: "files/" + name))
        }
        try (["at": now, "label": label, "version": p.version, "kind": "", "size": Int(size)] as Json).data.write(to: part.appending(path: "snapshot.json"))
        let to = root.appending(path: "\(now)")
        try files.moveItem(at: part, to: to)
        for old in list(p).dropFirst(most) { try? files.removeItem(at: old.dir) }
        return Snapshot(dir: to, at: Date(timeIntervalSince1970: Double(now) / 1000), label: label, version: p.version, size: size)
    }

    /// The mods as they were, with the version they were for. How it is now goes to a copy of its own first, unless `keep` is off.
    @discardableResult static func restore(_ p: Profile, _ s: Snapshot, keep: Bool = true) throws -> Profile {
        let stage = p.dir.appending(path: ".slashclient/restore"), new = stage.appending(path: "new"), old = stage.appending(path: "old")
        try? files.removeItem(at: stage)
        try files.createDirectory(at: old, withIntermediateDirectories: true)
        try files.copyItem(at: s.dir.appending(path: "files"), to: new)
        // only now: with five of them the new one pushes out the oldest, which can be this one
        if keep { try make(p, t("Przed przywróceniem", "Before restoring")) }
        func move(_ from: URL, _ to: URL) throws { if files.fileExists(atPath: from.path) { try files.moveItem(at: from, to: to) } }
        var moved: [String] = []
        do {
            for name in parts {
                try move(p.dir.appending(path: name), old.appending(path: name))
                moved.append(name)
                try move(new.appending(path: name), p.dir.appending(path: name))
            }
        } catch {
            for name in moved where files.fileExists(atPath: old.appending(path: name).path) {
                try? files.removeItem(at: p.dir.appending(path: name))
                try? files.moveItem(at: old.appending(path: name), to: p.dir.appending(path: name))
            }
            throw error
        }
        try? files.removeItem(at: stage)
        return try Profiles.toVersion(p, s.version)
    }
}

/// What happens to a profile's mods in another version of the game.
struct Move {
    let to: String, ready: [(old: Mod, new: Extra)], fine: Int
    /// Those without a version for it yet, and those Modrinth does not know.
    let missing: [Mod], unknown: [Mod]

    private struct Answer: Decodable { let ready: [Extra], fine, missing, unknown: [String] }

    static func check(_ p: Profile, _ to: String) async throws -> Move {
        let files = try Dictionary(Mods.list(p, .mods).map { (try Install.sha1($0.file), $0) }) { a, _ in a }
        guard !files.isEmpty else { return Move(to: to, ready: [], fine: 0, missing: [], unknown: []) }
        let a: Answer = try await Core.shared.call("move", String(decoding: JSONEncoder().encode(Array(files.keys)), as: UTF8.self), to, Mods.curse(p, .mods, files))
        return Move(to: to, ready: a.ready.compactMap { e in files[e.replaces ?? ""].map { (old: $0, new: e) } }, fine: a.fine.count, missing: a.missing.compactMap { files[$0] }, unknown: a.unknown.compactMap { files[$0] })
    }

    /// Moves the profile; when something fails on the way, its mods are as they were. Returns it with the names of the mods that had to be switched off.
    func run(_ p: Profile, worlds: Bool) async throws -> (Profile, [String]) {
        let before = try Snapshots.make(p, t("Przed zmianą wersji na \(to)", "Before the change to \(to)"))
        if worlds { for w in Worlds.list(p) { try Worlds.backup(p, w) } }
        var there = p, off = Set((missing + unknown).map(\.id))
        there.version = to
        do {
            for u in ready {
                // something it needs may have no version yet, and then neither has it
                do { try await Mods.install(there, .mods, u.new.project, update: u) } catch is Problem { off.insert(u.old.id) }
            }
            var next = Mods.list(p, .mods).filter { $0.on && off.contains($0.id) }, done: [String] = []
            // a library that goes off takes along the mods that need it, or the game would not start at all
            while !next.isEmpty {
                for m in next { try Mods.turn(m, false) }
                done += next.map(\.name)
                let gone = Set(next.map(\.mod))
                next = Mods.list(p, .mods).filter { $0.on && !Mods.needs($0).isDisjoint(with: gone) }
            }
            return (try Profiles.toVersion(p, to), done)
        } catch {
            try Snapshots.restore(p, before, keep: false)
            throw error
        }
    }
}

/// The mode for slower phones; core.js knows the game's settings it changes.
enum Weak {
    private struct Answer: Decodable { let text, state: String }

    static var modes: [(id: String, name: String, about: String)] {
        [
            ("", t("Wyłączony", "Off"), t("Gra z Twoimi ustawieniami grafiki.", "The game with your own graphics settings.")),
            ("light", t("Lekki", "Light"), t("Zasięg widzenia 8, szybka grafika, mniej cząsteczek, bez cieni postaci.", "Render distance 8, fast graphics, fewer particles, no entity shadows.")),
            ("lighter", t("Bardzo lekki", "Very light"), t("Zasięg widzenia 6, bez chmur i cieni, mało cząsteczek, limit 60 FPS, najwyżej 2 GB pamięci.", "Render distance 6, no clouds or shadows, few particles, a limit of 60 FPS, 2 GB of memory at most.")),
        ]
    }

    /// In MB; the lightest mode leaves more memory to iOS.
    static func memory(_ p: Profile, _ asked: Int) -> Int { p.weak == "lighter" ? min(asked, 2048) : asked }

    /// The settings that the mode holds in this profile now; the player's own wait beside them.
    static func held(_ p: Profile) -> Set<String> {
        let state = (try? Data(contentsOf: p.dir.appending(path: ".slashclient/perf-preset.json"))) ?? Data()
        return Set((Json.of(state).object("before") ?? [:]).keys)
    }

    private static let lent = ".slashclient/lent-options.json"
    /// For the test the FPS limit is off.
    static func lend(_ install: Install) async throws { try await apply(install, "benchmark", lent) }
    static func giveBack(_ install: Install) async throws { try await apply(install, "", lent) }

    /// Before a start: only a mode just picked or switched off changes anything, so what the player sets in the game after that stays.
    /// A benchmark borrows some settings the same way, with a note of its own.
    static func apply(_ install: Install, _ mode: String? = nil, _ note: String = ".slashclient/perf-preset.json") async throws {
        let mode = mode ?? install.profile.weak, file = install.dir.appending(path: note), state = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
        guard !mode.isEmpty || !state.isEmpty else { return }
        let text = (try? String(contentsOf: install.options, encoding: .utf8)) ?? "", new: Answer = try await Core.shared.call("weak", text, state, mode)
        guard new.state != state else { return }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        // first the note of what was there: cut short after the settings, it would take them for the player's own
        try new.state.write(to: file, atomically: true, encoding: .utf8)
        try new.text.write(to: install.options, atomically: true, encoding: .utf8)
    }
}

// ---- the page

/// What a profile has of its own: the account, the mode for slower phones, the game's version and copies of its mods.
struct ProfileOptions: View {
    @Environment(Launcher.self) private var app
    @State private var p = Launcher.shared.edited ?? Launcher.shared.profile
    @State private var copies: [Snapshot] = []
    @State private var back: Snapshot?
    @State private var to = ""
    @State private var move: Move?
    @State private var worlds = 0
    @State private var keepWorlds = true
    @State private var busy = false

    var body: some View {
        Page(title: p.name, back: { app.screen = .profiles }) {
            PackCard(p: $p)
            Card {
                let own = app.accounts.all.first { $0.uuid == p.account }, chosen = t("Wybrane w launcherze", "The one chosen in the launcher")
                Heading(sign: Sign.user, title: t("Konto w tym profilu", "Account in this profile"))
                Pick(label: t("Konto", "Account"), value: own?.label ?? chosen) {} options: {
                    Button(chosen) { set { $0.account = "" } }
                    ForEach(app.accounts.all, id: \.uuid) { a in Button(a.label) { set { $0.account = a.uuid } } }
                }
            }
            Card {
                Heading(sign: Sign.fps, title: t("Tryb dla słabszych telefonów", "Mode for slower phones"))
                Chips(options: Weak.modes.map { ($0.id, $0.name) }, chosen: p.weak) { mode in set { $0.weak = mode } }
                Note((Weak.modes.first { $0.id == p.weak }?.about ?? "") + (p.weak.isEmpty ? "" : t(" Wyłączenie przywróci Twoje.", " Switching it off brings yours back.")))
            }
            Card {
                Heading(sign: Sign.share, title: t("Wspólne z innymi profilami", "Common with other profiles"))
                Switch(title: t("Ustawienia gry i serwery", "Game settings and servers"), on: Binding(get: { p.shared }, set: { on in set { $0.shared = on } }))
                Switch(title: t("Folder paczek zasobów", "Folder of resource packs"), on: Binding(get: { p.packs }, set: { on in
                    work {
                        if on { try SharedPacks.join(p) }
                        var new = p
                        new.packs = on
                        p = try Profiles.save(new)
                    }
                }))
                Note(t("Wspólne dla wszystkich profili, w których to włączysz.", "Common to all profiles where you switch it on."))
            }
            if app.versions.count > 1 { version }
            Card {
                Heading(sign: Sign.backup, title: t("Kopie modów", "Copies of mods"))
                Note(t("Mody i ich ustawienia, żeby wrócić do nich jednym dotknięciem. Zostaje 5 ostatnich.", "The mods and their settings, to go back to with one tap. The last 5 stay."))
                ForEach(copies) { s in
                    let day = s.at.formatted(date: .abbreviated, time: .shortened)
                    HStack(spacing: 4) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.label).font(.outfit(15, bold: true))
                            Text("\(day) · Minecraft \(s.version) · \(s.size >> 20) MB").font(.outfit(13)).foregroundStyle(Color.muted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Tool(sign: Sign.undo, name: t("Przywróć kopię: \(day)", "Bring back the copy: \(day)"), color: app.look.light) { back = s }
                        Tool(sign: Sign.delete, name: t("Usuń kopię: \(day)", "Delete the copy: \(day)")) { work { try FileManager.default.removeItem(at: s.dir) } }
                    }
                }
                Small(t("Zrób kopię modów", "Make a copy of the mods")) { work { try Snapshots.make(p, t("Ręcznie", "By hand")) } }
            }
            GameFiles(p: p)
            IconShelf(profile: p)
            LoaderChoice(p: $p)
                // these two save it on their own, and PLAY has to know
                .onChange(of: p) { if app.profile.key == p.key { app.profile = p } }
            JavaOptions(p: $p)
        }
        .disabled(busy || app.progress != nil || app.starting)
        .onAppear(perform: look)
        .alert(t("Przywrócić te mody?", "Bring these mods back?"), isPresented: Binding($back), presenting: back) { s in
            Button(t("Przywróć", "Bring back")) { work { p = try Snapshots.restore(p, s) } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { s in
            Text(t("Mody i ich ustawienia będą takie jak w tej kopii, w Minecrafcie \(s.version). Obecny zestaw zapisze się jako nowa kopia. Światy się nie zmienią.", "The mods and their settings will be as in this copy, in Minecraft \(s.version). The present ones are kept as a new copy. Worlds do not change."))
        }
    }

    private var version: some View {
        Card {
            Heading(sign: Sign.update, title: t("Zmień wersję gry", "Change the game's version"))
            Note(t("Światy i mody zostają, a mody dostaną pasujące wersje.", "Worlds and mods stay, and the mods get versions that fit."))
            Chips(options: app.versions.map { ($0, $0) }, chosen: to) { to = $0; move = nil }
            if to == p.version { Note(t("Ten profil jest teraz w tej wersji.", "This profile is in this version now.")) } else {
                if worlds > 0 {
                    Switch(title: t("Najpierw zrób kopie światów (\(worlds))", "First make copies of the worlds (\(worlds))"), on: $keepWorlds)
                    // the list is from the newest
                    if (app.versions.firstIndex(of: to) ?? 0) > (app.versions.firstIndex(of: p.version) ?? 0) {
                        Note(t("To starsza wersja niż teraz. Światów z nowszej gry może nie otworzyć albo je uszkodzić.", "This version is older than the one now. It may not open worlds of a newer game, or may damage them."), .bad)
                    }
                }
                if let move { summary(move) }
                if busy { Note(t("Chwila…", "One moment…"), app.look.light) } else if let move {
                    Primary(t("Przenieś na \(to)", "Move to \(to)")) {
                        work {
                            let (moved, off) = try await move.run(p, worlds: keepWorlds && worlds > 0)
                            p = moved
                            self.move = nil
                            app.message = t("Profil „\(moved.name)” działa teraz w Minecrafcie \(moved.version). Poprzedni zestaw modów jest w kopiach modów.", "The profile “\(moved.name)” now runs Minecraft \(moved.version). The mods from before are under copies of mods.")
                                + (off.isEmpty ? "" : t("\n\nWyłączone mody: ", "\n\nMods switched off: ") + off.joined(separator: ", ") + ".")
                        }
                    }
                } else { Primary(t("Sprawdź mody", "Check the mods")) { work { move = try await Move.check(p, to) } } }
            }
        }
    }

    private func summary(_ m: Move) -> some View {
        func names(_ list: [Mod]) -> String { list.map(\.name).joined(separator: ", ") }
        let lines = [
            t("Mody, które dostaną nową wersję: \(m.ready.count)", "Mods that get a new version: \(m.ready.count)"),
            m.fine > 0 ? t("Pasują już teraz: \(m.fine)", "Already fit: \(m.fine)") : "",
            m.missing.isEmpty ? "" : t("Nie mają jeszcze wersji i zostaną wyłączone: ", "Have no version yet and will be switched off: ") + names(m.missing),
            m.unknown.isEmpty ? "" : t("Launcher ich nie zna, więc też zostaną wyłączone: ", "The launcher does not know them, so they will be switched off too: ") + names(m.unknown),
        ]
        return Note(lines.filter { !$0.isEmpty }.joined(separator: "\n"))
    }

    private func look() {
        copies = Snapshots.list(p)
        worlds = Worlds.list(p).count
        if to.isEmpty { to = p.version }
        // the version may have changed under the chosen profile
        if app.profile.key == p.key { app.profile = Profiles.current() }
    }

    private func set(_ how: @escaping (inout Profile) -> Void) {
        work {
            var new = p
            how(&new)
            p = try Profiles.save(new)
        }
    }

    private func work(_ what: @escaping () async throws -> Void) {
        busy = true
        app.talk {
            defer {
                busy = false
                look()
            }
            try await what()
        }
    }
}
