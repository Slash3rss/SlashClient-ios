import SwiftUI

// ---- what a profile can be, for the guides and for its editor

/// What runs the game: `id` is `Profile.loader`.
enum GameKind {
    static var all: [(id: String, name: String, about: String)] {
        [
            ("", t("Fabric + mod SlashClient (polecane)", "Fabric + the SlashClient mod (recommended)"), t("Mody, HUD, kosmetyki i znajomi w grze", "Mods, HUD, cosmetics and friends in the game")),
            (Profile.noHud, t("Fabric bez moda SlashClient", "Fabric without the SlashClient mod"), t("Tylko mody, które dodasz", "Only the mods you add")),
            ("neoforge", "NeoForge", t("Mody dla NeoForge", "Mods for NeoForge")),
            ("forge", "Forge", t("Mody dla Forge", "Mods for Forge")),
            ("quilt", "Quilt", t("Mody dla Quilta i Fabrica, razem z modem SlashClient", "Mods for Quilt and Fabric, with the SlashClient mod")),
            (Profile.vanilla, t("Czysta gra (vanilla)", "The plain game (vanilla)"), t("Minecraft bez żadnych dodatków", "Minecraft with nothing added")),
        ]
    }

    /// Whether this one can be there for a version; `kind` is also as the server calls it. Forge before 1.17 wants Java 8, which there is none of for iOS.
    static func may(_ kind: String, _ version: String) -> Bool {
        switch kind {
        case Profile.vanilla, "vanilla": true
        case "neoforge": !Versions.snapshot(version) && Versions.compare(version, "1.20.2") >= 0
        case "forge": !Versions.snapshot(version) && Versions.compare(version, "1.17") >= 0
        default: Versions.compare(version, "1.14") >= 0
        }
    }

    /// Those for a version. Our mod is on NeoForge and Forge only in some, so the note there says how it is in this one.
    static func of(_ version: String) -> [(id: String, name: String, about: String)] {
        all.filter { may($0.id, version) }.map { one in
            guard ["neoforge", "forge"].contains(one.id) else { return one }
            if OurMod.build(version, one.id) != nil { return (one.id, one.name, one.about + t(", razem z modem SlashClient", ", with the SlashClient mod")) }
            let there = (OurMod.all[one.id] ?? [:]).keys.sorted { Versions.compare($0, $1) > 0 }.joined(separator: ", ")
            return (one.id, one.name, one.about + t(", bez moda SlashClient", ", without the SlashClient mod") + (there.isEmpty ? "" : t(" (jest na: \(there))", " (it is there for: \(there))")))
        }
    }

    static func name(_ id: String) -> String { all.first { $0.id == id }?.name ?? id }
}

/// The choice Fabric has as a kind of its own.
struct HudChoice: View {
    @Environment(Launcher.self) private var app
    let kind: String, version: String, on: Bool, set: (Bool) -> Void
    var body: some View {
        if ["quilt", "neoforge", "forge"].contains(kind), OurMod.build(version, kind) != nil {
            Toggle(t("Mod SlashClient w grze", "The SlashClient mod in the game"), isOn: Binding { on } set: { set($0) }).tint(app.look.accent)
        }
    }
}

/// Tells when the chosen loader has nothing for this version yet.
struct LoaderNote: View {
    let kind: String, version: String
    @State private var none = false
    private var asks: Bool { kind == "quilt" || kind == "neoforge" || kind == "forge" }
    var body: some View {
        let name = Profile.title(kind)
        VStack(alignment: .leading) {
            if none { Note(t("\(name) nie ma jeszcze wersji dla Minecrafta \(version). Wybierz inną wersję gry albo Fabric.", "\(name) has no version for Minecraft \(version) yet. Choose another version of the game, or Fabric."), .bad) }
            else if asks, kind != "quilt" { Note(t("Pierwsze uruchomienie trwa kilka minut dłużej, bo \(name) przygotowuje swoją grę.", "The first start takes a few minutes longer, because \(name) prepares its own game.")) }
        }
        .task(id: kind + version) {
            none = false
            guard asks else { return }
            let all: [String]? = try? await Core.shared.call("loaders", version, kind + "-")
            // without a connection nobody knows
            if !Task.isCancelled { none = all?.isEmpty == true }
        }
    }
}

/// One of a few, each with a sentence about it.
struct Choices: View {
    @Environment(Launcher.self) private var app
    let options: [(id: String, name: String, about: String)], chosen: String
    let pick: (String) -> Void
    var body: some View {
        ForEach(options, id: \.id) { one in
            let on = one.id == chosen
            Button { pick(one.id) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(one.name).font(.outfit(15, bold: true)).foregroundStyle(on ? Color.ink : Color.muted)
                    Text(one.about).font(.outfit(13)).foregroundStyle(Color.muted)
                }
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14).padding(.vertical, 11).contentShape(.rect)
                .glass(10, fill: on ? app.look.accent.opacity(0.2) : .well, edge: on ? app.look.accent.opacity(0.6) : .glassEdge)
            }
            .buttonStyle(Pressed()).accessibilityAddTraits(on ? .isSelected : [])
        }
    }
}

/// Which game a profile is for: those with our mod on top, with its sign. Snapshots stay behind a switch.
struct Versions: View {
    @Environment(Launcher.self) private var app
    let chosen: String
    let pick: (String) -> Void
    @State private var early: Bool

    init(chosen: String, pick: @escaping (String) -> Void) {
        self.chosen = chosen
        self.pick = pick
        _early = State(initialValue: Self.snapshot(chosen))
    }

    nonisolated static func snapshot(_ v: String) -> Bool { !v.allSatisfy { $0.isNumber || $0 == "." } }
    /// The version a snapshot led to: 26.5 for 26.5-snapshot-3, and by Mojang's list for names like 25w14a.
    nonisolated static func like(_ v: String) -> String { number(v) ?? led[v] ?? "0" }
    nonisolated private static func number(_ v: String) -> String? {
        var n = v.prefix { $0.isASCII && $0.isNumber || $0 == "." }
        while n.last == "." { n = n.dropLast() }
        return n.contains(".") ? String(n) : nil
    }
    nonisolated(unsafe) private static var led: [String: String] = [:]
    /// `all`: Mojang's list from the newest, where a snapshot comes after the version it led to.
    nonisolated static func learn(_ all: [String]) {
        var last = all.lazy.compactMap(number).first ?? "0", found: [String: String] = [:]
        for v in all { if !snapshot(v) { last = v } else if number(v) == nil { found[v] = last } }
        led = found
    }
    /// Which came later, by their numbers; over 0 when it is `a`.
    nonisolated static func compare(_ a: String, _ b: String) -> Int {
        let x = like(a).split(separator: ".").map { Int($0) ?? 0 }, y = like(b).split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) { let d = (i < x.count ? x[i] : 0) - (i < y.count ? y[i] : 0); if d != 0 { return d } }
        return 0
    }
    /// A menu shows a picture in its own size, so it gets a small one.
    private static let ours: UIImage? = UIImage(named: "logo").map { logo in
        let size = CGSize(width: 22, height: 22)
        return UIGraphicsImageRenderer(size: size).image { _ in logo.draw(in: CGRect(origin: .zero, size: size)) }.withRenderingMode(.alwaysOriginal)
    }

    var body: some View {
        let snapshots = app.versions.filter(Self.snapshot), releases = app.versions.filter { !Self.snapshot($0) }
        let modded = releases.filter(Install.modded), others = releases.filter { !modded.contains($0) }
        VStack(alignment: .leading, spacing: 12) {
            if early {
                // there are many, so first the version they led to
                let lines = snapshots.map(Self.like).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }, line = Self.like(chosen)
                Pick(label: t("Snapshoty przed wersją", "Snapshots before version"), value: line) {} options: {
                    ForEach(lines, id: \.self) { l in Button(l) { if let first = snapshots.first(where: { Self.like($0) == l }) { pick(first) } } }
                }
                Pick(label: "Snapshot", value: chosen) {} options: { ForEach(snapshots.filter { Self.like($0) == line }, id: \.self) { v in Button(v) { pick(v) } } }
            } else {
                Pick(label: t("Wersja gry", "Game version"), value: chosen) { if modded.contains(chosen) { sign } } options: {
                    ForEach(modded + others, id: \.self) { v in Button { pick(v) } label: { if modded.contains(v) { Label { Text(v) } icon: { sign } } else { Text(v) } } }
                }
            }
            if !snapshots.isEmpty {
                Switch(title: t("Snapshoty (wersje testowe)", "Snapshots (test versions)"), on: Binding(get: { early }, set: { on in
                    early = on
                    if let first = on ? snapshots.first : modded.first { pick(first) }
                }))
            }
            if !note.isEmpty { Note(note) }
        }
    }

    @ViewBuilder private var sign: some View { if let ours = Self.ours { Image(uiImage: ours).accessibilityLabel(t("z modem SlashClient", "with the SlashClient mod")) } }

    private var note: String {
        guard !Install.modded(chosen) else { return "" }
        let first = Self.snapshot(chosen) ? t("Snapshot to wersja testowa: może się nie uruchomić, a świata z niego zwykle nie otworzysz w starszej wersji. ", "A snapshot is a test version: it may not start, and its worlds usually do not open in an older one. ")
            : t("Tej wersji nie sprawdzaliśmy na iPhonie. ", "We have not tried this version on an iPhone. ")
        if Self.compare(chosen, "1.14") < 0 { return first + t("Działa bez modów, więc też bez moda SlashClient.", "It runs without mods, so without the SlashClient mod too.") + (Self.compare(chosen, "1.17") < 0 && Self.compare(chosen, "1.7.10") >= 0 ? t(" Forge do niej na iPhonie nie działa, bo potrzebuje Javy 8.", " Forge for it does not work on an iPhone, as it needs Java 8.") : "") }
        return first + t("Nie ma w niej moda SlashClient: HUD-u, naszego menu i pełnego benchmarku.", "It has no SlashClient mod: no HUD, no menu of ours and no full benchmark.")
    }
}

/// The game's memory in one profile; 0 is as in the settings.
struct MemoryChoice: View {
    let chosen: Int
    let pick: (Int) -> Void
    var body: some View {
        // as in the settings: only what this phone gives an app
        let sizes = Set([1536, 2048, 3072, 4096].filter { $0 <= max(2048, Phone.memory / 2) } + (chosen > 0 ? [chosen] : [])).sorted()
        VStack(alignment: .leading, spacing: 8) {
            Label13(t("Pamięć dla gry", "Memory for the game"))
            Chips(options: [(0, t("Jak w ustawieniach", "As in settings"))] + sizes.map { ($0, $0 % 1024 == 0 ? "\($0 / 1024) GB" : "\($0) MB") }, chosen: chosen, pick: pick)
        }
    }
}

struct Label13: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.outfit(13, bold: true)).foregroundStyle(Color.muted) }
}

// ---- a new profile, step by step

/// A profile before it is made.
@MainActor struct Draft {
    var version = Launcher.newest
    var kind = "", weak = Weak.fitting, name: String?
    var faster = true, hud = true
    var memory = 0
    var plain: Bool { kind == Profile.vanilla }
    var usual: String { "Minecraft \(version)" }
}

struct GameStep: View {
    @Binding var d: Draft
    var body: some View {
        Versions(chosen: d.version) { v in
            d.version = v
            if !GameKind.may(d.kind, v) { d.kind = GameKind.may("", v) ? "" : Profile.vanilla }
        }
        Label13(t("Rodzaj gry", "Kind of game"))
        // where our mod is not out yet, both kinds of Fabric are the same
        Choices(options: GameKind.of(d.version), chosen: d.kind) { d.kind = $0 }
        LoaderNote(kind: d.kind, version: d.version)
        HudChoice(kind: d.kind, version: d.version, on: d.hud) { d.hud = $0 }
    }
}

struct RunStep: View {
    @Binding var d: Draft
    var body: some View {
        if !d.plain {
            Switch(title: t("Mody poprawiające wydajność", "Mods that make the game faster"), on: $d.faster)
            Note(t("Sodium, FerriteCore i podobne. Pobiorą się z Modrinth.", "Sodium, FerriteCore and the like, downloaded from Modrinth."))
        }
        Label13(t("Tryb dla słabszych telefonów", "Mode for slower phones"))
        Choices(options: Weak.modes, chosen: d.weak) { d.weak = $0 }
        MemoryChoice(chosen: d.memory) { d.memory = $0 }
    }
}

struct Steps: View {
    @Environment(Launcher.self) private var app
    let names: [String], now: Int
    let to: (Int) -> Void
    var body: some View {
        HStack(spacing: 6) {
            ForEach(names.indices, id: \.self) { i in
                Button { to(i) } label: { Capsule().fill(i <= now ? app.look.accent : Color.well).frame(height: 5).padding(.vertical, 12).contentShape(.rect) }
                    .disabled(i >= now).buttonStyle(.plain).accessibilityLabel(names[i])
            }
        }
    }
}

/// "New profile" as on a PC: the game, how it runs, its name.
struct NewProfile: View {
    @Environment(Launcher.self) private var app
    // the build on GitHub takes pictures of the steps
    @State private var step = UserDefaults.standard.string(forKey: "part") == "new" ? UserDefaults.standard.integer(forKey: "step") : -1
    @State private var d = Draft()

    var body: some View {
        let names = [t("Gra", "Game"), t("Wydajność", "Performance"), t("Nazwa", "Name")]
        Card {
            Heading(sign: Sign.add, title: step < 0 ? t("Nowy profil", "New profile") : t("Nowy profil: ", "New profile: ") + names[step].lowercased())
            if step < 0 {
                Primary(t("Utwórz profil", "Make a profile")) {
                    d = Draft()
                    step = 0
                }
            } else {
                Steps(names: names, now: step) { step = $0 }
                switch step {
                case 0: GameStep(d: $d)
                case 1: RunStep(d: $d)
                default:
                    Field(name: t("Nazwa profilu", "Name of the profile"), text: Binding(get: { d.name ?? d.usual }, set: { d.name = String($0.prefix(40)) }))
                    Note(about)
                }
                HStack(spacing: 12) {
                    Small(step == 0 ? t("Anuluj", "Cancel") : t("Wstecz", "Back"), .muted) { step -= 1 }
                    Primary(step == 2 ? t("Utwórz", "Create") : t("Dalej", "Next")) {
                        if step < 2 { step += 1 } else {
                            app.make(d)
                            app.screen = .home
                        }
                    }
                }
            }
        }
    }

    private var about: String {
        var lines = ["Minecraft \(d.version)", GameKind.name(d.kind) + (d.hud || d.kind.isEmpty || d.kind == Profile.noHud || d.kind == Profile.vanilla ? "" : t(", bez moda SlashClient", ", without the SlashClient mod"))]
        if !d.plain { lines.append(t("Mody wydajności: ", "Mods for speed: ") + (d.faster ? t("tak", "yes") : t("nie", "no"))) }
        lines.append(t("Tryb dla słabszych telefonów: ", "Mode for slower phones: ") + (Weak.modes.first { $0.id == d.weak }?.name ?? "").lowercased())
        return lines.joined(separator: "\n")
    }
}

extension Launcher {
    /// The newest finished version that has our mod.
    static var newest: String { shared.versions.first { !Versions.snapshot($0) && Install.modded($0) } ?? "26.3" }

    /// Makes the profile (or fills `into`, one nobody played yet) and chooses it; its mods come after that.
    func make(_ d: Draft, into: Profile? = nil) {
        do {
            var p = try into.map { try Profiles.toVersion($0, d.version) } ?? Profiles.create("", d.version)
            let name = (d.name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            p.name = name.isEmpty ? d.usual : name
            (p.loader, p.weak, p.memory, p.bare) = (d.kind, d.weak, d.memory, !d.hud)
            p = try Profiles.save(p)
            Profiles.choose(p)
            profile = p
            guard d.faster, !d.plain else { return }
            let made = p
            talk {
                do { _ = try await Mods.installFaster(made) } catch {
                    throw Problem(t("Profil jest gotowy, ale mody wydajności się nie pobrały. Dodasz je w zakładce Profile, w edycji tego profilu.", "The profile is ready, but the mods that make it faster did not download. You can add them under Profiles, where you change this profile."))
                }
            }
        } catch { message = error.localizedDescription }
    }
}
