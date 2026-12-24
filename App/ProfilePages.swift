import SwiftUI
import UniformTypeIdentifiers

/// All profiles: choosing, adding, renaming and removing.
struct ProfilesPage: View {
    @Environment(Launcher.self) private var app
    @State private var all = Profiles.all()
    @State private var adding = false
    @State private var name = ""
    @State private var version = ""
    @State private var renamed: Profile?
    @State private var erased: Profile?
    @State private var problem: String?
    @State private var copied: Profile?
    @State private var pictured: Profile?
    @State private var saved: Profile?
    @State private var file: URL?
    @State private var packing = false
    @State private var picking = false

    var body: some View {
        Page(title: t("Profile", "Profiles")) {
            Note(t("Każdy profil ma osobne światy, mody i ustawienia.", "Every profile has its own worlds, mods and settings."))
            Card {
                Heading(sign: Sign.add, title: t("Nowy profil", "New profile"))
                if adding {
                    Field(name: t("Nazwa (może być pusta)", "Name (can be empty)"), text: $name)
                    Pick(label: t("Wersja gry", "Game version"), value: version) {} options: { ForEach(app.versions, id: \.self) { v in Button(v) { version = v } } }
                    Primary(t("Utwórz profil", "Make a profile")) {
                        adding = false
                        attempt { Profiles.choose(try Profiles.create(name, version)) }
                    }
                    Small(t("Anuluj", "Cancel"), .muted) { adding = false }
                } else {
                    Primary(t("Utwórz profil", "Make a profile")) {
                        name = ""
                        version = app.versions.first { $0 == app.profile.version } ?? app.versions.first ?? ""
                        adding = true
                    }
                    .disabled(app.versions.isEmpty)
                }
            }
            Item(sign: Sign.key, title: t("Konto i kody", "Account and codes"), note: t("Kopia profilu na koncie i wymiana ze znajomymi", "A copy on your account, and sharing with friends")) { app.screen = .codes }
            if packing { Note(t("Pakuję profil…", "Packing the profile…"), app.look.light) }
            if let file {
                ShareLink(item: file) {
                    HStack(spacing: 12) {
                        Icon(sign: Sign.share, color: app.look.light)
                        Text(t("Zapisz lub wyślij: \(file.lastPathComponent)", "Save or send: \(file.lastPathComponent)"))
                        Spacer(minLength: 0)
                    }
                    .padding(16).frame(minHeight: 48).glass()
                }
                Note(t("Plik otworzysz w SlashClient na komputerze, Androidzie i iPhonie (Mody → Modpacki). Są w nim ustawienia modów, więc nie wysyłaj go obcym, jeśli jakiś mod trzyma w nich hasło.", "The file opens in SlashClient on a PC, Android and iPhone (Mods → Modpacks). It holds the mods' settings, so do not send it to strangers if some mod keeps a password there."))
            }
            ForEach(all.filter { !$0.deleted }) { p in
                let on = p == app.profile
                Card {
                    HStack(spacing: 4) {
                        Button { attempt { Profiles.choose(p) } } label: {
                            HStack(spacing: 12) {
                                ProfilePicture(profile: p, size: 40)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.name).font(.outfit(16, bold: true)).foregroundStyle(on ? app.look.light : Color.ink)
                                    Text("Minecraft \(p.version)" + (on ? t(" · wybrany", " · chosen") : "")).font(.outfit(13)).foregroundStyle(Color.muted)
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(Pressed())
                        Menu {
                            Button(t("Konto, wersja gry i kopie modów", "Account, game version and copies of mods")) { app.edited = p; app.screen = .profile }
                            Button(t("Zmień nazwę", "Rename")) { name = p.name; renamed = p }
                            Button(t("Zmień obrazek", "Change the picture")) { pictured = p; picking = true }
                            if FileManager.default.fileExists(atPath: p.icon.path) { Button(t("Usuń obrazek", "Remove the picture")) { attempt { try Profiles.setIcon(p, nil) } } }
                            Button(t("Zrób kopię profilu", "Make a copy of the profile")) { copied = p }
                            Button(t("Zapisz do pliku", "Save to a file")) { saved = p }.disabled(packing)
                            Button(t("Usuń", "Remove"), role: .destructive) { attempt { try Profiles.delete(p) } }
                        } label: { Icon(sign: Sign.more, color: .muted).frame(width: 44, height: 44).contentShape(.rect) }
                        .accessibilityLabel(t("Opcje: \(p.name)", "Options: \(p.name)"))
                    }
                }
            }
            let removed = all.filter(\.deleted)
            if !removed.isEmpty {
                Card {
                    Heading(sign: Sign.delete, title: t("Usunięte", "Removed"))
                    Note(t("Ich światy nadal są w telefonie. Znikną dopiero po usunięciu na zawsze.", "Their worlds are still on the phone. Only erasing for good deletes them."))
                    ForEach(removed) { p in
                        HStack(spacing: 4) {
                            Text("\(p.name) (\(p.version))").foregroundStyle(Color.muted)
                            Spacer(minLength: 0)
                            Tool(sign: Sign.undo, name: t("Przywróć: \(p.name)", "Bring back: \(p.name)"), color: app.look.light) { attempt { try Profiles.delete(p, false) } }
                            Tool(sign: Sign.delete, name: t("Usuń na zawsze: \(p.name)", "Erase for good: \(p.name)"), color: .bad) { erased = p }
                        }
                    }
                }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.image]) { result in
            guard let p = pictured else { return }
            attempt {
                let file = try result.get(), open = file.startAccessingSecurityScopedResource()
                defer { if open { file.stopAccessingSecurityScopedResource() } }
                try Profiles.setIcon(p, Data(contentsOf: file))
            }
        }
        .alert(t("Zrób kopię profilu", "Make a copy of the profile"), isPresented: Binding($copied), presenting: copied) { p in
            Button(t("Ze światami", "With worlds")) { attempt { _ = try Profiles.duplicate(p, worlds: true) } }
            Button(t("Bez światów", "Without worlds")) { attempt { _ = try Profiles.duplicate(p, worlds: false) } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { _ in Text(t("Nowy profil z tymi samymi modami i ustawieniami.", "A new profile with the same mods and settings.")) }
        .alert(t("Zapisz profil do pliku", "Save the profile to a file"), isPresented: Binding($saved), presenting: saved) { p in
            Button(t("Ze światami", "With worlds")) { pack(p, true) }
            Button(t("Bez światów", "Without worlds")) { pack(p, false) }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { _ in Text(t("Mody, paczki i ustawienia w jednym pliku .mrpack. Kont w nim nie ma.", "Mods, packs and settings in one .mrpack file. Accounts are not in it.")) }
        // not under a download or a game that is starting
        .disabled(app.progress != nil || app.starting)
        .alert(t("Zmień nazwę", "Rename"), isPresented: Binding($renamed), presenting: renamed) { p in
            TextField(t("Nazwa", "Name"), text: $name)
            Button("OK") { attempt { try Profiles.rename(p, name) } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        }
        .alert(t("Usunąć na zawsze?", "Erase for good?"), isPresented: Binding($erased), presenting: erased) { p in
            Button(t("Usuń na zawsze", "Erase"), role: .destructive) { attempt { try Profiles.erase(p) } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { p in
            Text(t("Światy, mody i ustawienia profilu „\(p.name)” znikną z telefonu. Tego nie da się cofnąć.", "The worlds, mods and settings of “\(p.name)” will be gone from the phone. This cannot be undone."))
        }
        .alert(t("Nie udało się", "It did not work"), isPresented: Binding($problem)) {} message: { Text(problem ?? "") }
    }

    private func pack(_ p: Profile, _ worlds: Bool) {
        packing = true
        file = nil
        Task {
            do { file = try await Task.detached { try await Modpacks.save(p, worlds: worlds) }.value } catch { problem = error.localizedDescription }
            packing = false
        }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { problem = error.localizedDescription }
        all = Profiles.all()
        // another one, renamed, or gone
        app.profile = Profiles.current()
    }
}

/// Mods, resource packs and shaders of the chosen profile.
struct ModsPage: View {
    @Environment(Launcher.self) private var app
    @State private var kind = Kind.mods
    @State private var own = false
    @State private var list: [Mod] = []
    @State private var here: Set<String> = []
    // nil until the player asks
    @State private var fresh: [String: Extra]?
    @State private var busy = false
    @State private var picking = false
    @State private var deleted: [Mod]?
    @State private var leaving: Leaving?
    // nil while the player is not picking a few at once
    @State private var marked: Set<String>?
    @State private var curse = false
    @State private var problem: String?
    @State private var text = ""
    @State private var found: [Found]?
    @State private var more = false
    @State private var trouble: String?
    @State private var worlds: [URL] = []
    @State private var picked: URL?
    @State private var choosing: Found?
    @State private var popular: [Popular] = []
    /// The same as the sites show them: our server knows only their numbers.
    @State private var named: [Found] = []
    // grows when the list of files to get by hand may have changed
    @State private var hands = 0
    // nil until the player asks, and again after a change of the mods
    @State private var troubles: [Mods.Trouble]?

    /// Mods about to be switched off or deleted that others do not start without: the player says what to do with those.
    private struct Leaving { let mods: [Mod], delete: Bool, broken: [Mod] }

    private var profile: Profile { app.profile }
    private var world: URL? { worlds.first { $0 == picked } ?? worlds.first }
    /// Where files of this kind go; nil for a datapack without a world to go to.
    private var place: Profile? { kind == .datapacks ? world.map { Mods.within(profile, $0) } : kind == .packs ? SharedPacks.of(profile) : profile }
    private var about: String {
        switch kind {
        case .mods: t("Mody z profilu „\(profile.name)” (Minecraft \(profile.version), \(profile.loaderName)). Mody pisane tylko pod komputer mogą nie ruszyć na telefonie.", "Mods of the profile “\(profile.name)” (Minecraft \(profile.version), \(profile.loaderName)). Mods written only for computers may not start on a phone.")
        case .packs: t("Paczki zasobów z profilu „\(profile.name)”. Włączysz je w grze: Opcje, Paczki zasobów.", "Resource packs of the profile “\(profile.name)”. Turn them on in the game: Options, Resource Packs.")
        case .shaders: t("Shadery wymagają moda Iris z zakładki „Mody” i mocnego telefonu; nie każdy zadziała. Włączysz je w opcjach grafiki w grze.", "Shaders need the Iris mod from the “Mods” tab and a strong phone; not every one will work. Turn them on in the game's video settings.")
        case .datapacks: world == nil ? t("Datapack instaluje się do wybranego świata, a w tym profilu nie ma jeszcze żadnego. Najpierw stwórz świat w grze.", "A datapack is installed into a chosen world, and this profile has none yet. Create a world in the game first.")
            : t("Datapack instaluje się do wybranego świata i zadziała, gdy znowu go otworzysz.", "A datapack is installed into a chosen world and works when you open it again.")
        case .modpacks: t("Każda paczka modów to nowy profil; twoje światy i mody zostają, jakie są. Działają paczki dla Fabrica i Quilta. Duże paczki pisane pod komputer mogą nie ruszyć na telefonie.", "Every modpack is a new profile; your worlds and mods stay as they are. Packs for Fabric and Quilt work. Big packs written for computers may not start on a phone.")
        }
    }

    var body: some View {
        Page(title: t("Mody", "Mods")) {
            Chips(options: Kind.allCases.map { ($0, $0.label) }, chosen: kind, signs: Dictionary(uniqueKeysWithValues: Kind.allCases.map { ($0, $0.sign) })) { kind = $0 }.disabled(busy)
            // a modpack becomes a profile, so there is nothing of it to list here
            if kind != .modpacks { Chips(options: [(false, t("Przeglądaj", "Browse")), (true, t("Zainstalowane", "Installed") + (list.isEmpty ? "" : " (\(list.count))"))], chosen: own) { own = $0 } }
            Note(about)
            if kind == .datapacks, worlds.count > 1, let world {
                Pick(label: t("Świat", "World"), value: world.lastPathComponent) { Icon(sign: Sign.worlds, color: app.look.light) } options: {
                    ForEach(worlds, id: \.path) { w in Button(w.lastPathComponent) { picked = w; reload() } }
                }
                .disabled(busy)
            }
            if kind == .modpacks {
                if let progress = app.progress { ProgressView(value: progress).tint(app.look.accent) }
                fromFile(t("Wczytaj paczkę z pliku", "Open a modpack file"))
            }
            if let place, kind != .modpacks { HandsCard(place: place, done: reload).id(hands) }
            if own && kind != .modpacks { if place != nil { installed } } else {
                if text.isEmpty {
                    PopularCard(list: liked.compactMap { p in named.first { $0.project == p.key } }) { f in
                        result(f, who: popular.first { $0.key == f.project }?.who ?? "")
                    }
                }
                search
            }
        }
        .onAppear { worlds = Worlds.list(profile); reload() }
        .onChange(of: list) { troubles = nil }
        .onChange(of: kind) { fresh = nil; found = nil; marked = nil; reload() }
        .onChange(of: curse) { found = nil }
        .task { popular = Popular.content(await Popular.ask()) }
        .task(id: liked.map(\.key)) {
            let keys = liked.map(\.key)
            if !keys.isEmpty, let new = try? await Mods.named(keys) { named = new }
        }
        // the kind and the site too: another one is another search
        .task(id: text + kind.rawValue + (curse ? "+" : "")) {
            // waits until the player stops typing
            if !text.isEmpty { try? await Task.sleep(for: .seconds(0.4)) }
            if !Task.isCancelled { await look(from: 0) }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.zip, .data]) { result in
            if kind == .modpacks { unpackFile(result) } else if let place { attempt { try Mods.add(place, kind, result.get()) } }
        }
        .sheet(item: $choosing) { f in
            Builds(found: f, kind: kind, version: profile.version) { b in
                choosing = nil
                add(f, b.id)
            }
        }
        .alert(t("Usunąć z profilu?", "Delete from the profile?"), isPresented: Binding($deleted), presenting: deleted) { m in
            Button(t("Usuń", "Delete"), role: .destructive) { away(m, delete: true) }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { m in Text(names(m)) }
        .alert(leaving?.delete == true ? t("Usunąć mimo to?", "Delete anyway?") : t("Wyłączyć mimo to?", "Switch off anyway?"), isPresented: Binding($leaving), presenting: leaving) { l in
            Button(l.delete ? t("Usuń, a zależne wyłącz (\(l.broken.count))", "Delete, and switch those off (\(l.broken.count))") : t("Wyłącz razem z zależnymi (\(l.broken.count))", "Switch those off too (\(l.broken.count))")) { away(l.mods, delete: l.delete, others: l.broken) }
            Button(l.delete ? t("Usuń tylko to", "Delete only this") : t("Wyłącz tylko to", "Switch off only this"), role: .destructive) { away(l.mods, delete: l.delete) }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { l in
            Text(t("Bez tego gra się nie uruchomi, bo potrzebują tego: ", "The game will not start without it, because these need it: ") + l.broken.prefix(12).map(\.name).joined(separator: ", ") + (l.broken.count > 12 ? "…" : "."))
        }
        .alert(t("Nie udało się", "It did not work"), isPresented: Binding($problem)) {} message: { Text(problem ?? "") }
    }

    // ---- what is in the profile

    @ViewBuilder private var installed: some View {
        if list.isEmpty { Note(t("Nic tu jeszcze nie ma. Znajdziesz coś w „Przeglądaj” albo dodasz z pliku.", "Nothing here yet. Find something under “Browse” or add a file.")) } else {
            Card {
                Heading(sign: kind.sign, title: t("Zainstalowane", "Installed"))
                if list.count > 1 { marking }
                ForEach(list) { m in if marked == nil { row(m) } else { markRow(m) } }
                if let fresh, fresh.isEmpty { Note(t("Wszystko, co launcher zna, masz w najnowszej wersji.", "Everything the launcher knows is up to date.")) } else if let fresh {
                    Primary(t("Aktualizuj wszystkie (\(fresh.count))", "Update all (\(fresh.count))")) { work { for m in list { try await update(m) } } }
                } else {
                    Item(sign: Sign.update, title: t("Sprawdź aktualizacje", "Check for updates"), note: t("Także plików dodanych ręcznie, jeśli są na Modrinth", "Also of files added by hand, if they are on Modrinth")) {
                        work { fresh = Dictionary(try await Mods.updates(place ?? profile, kind).map { ($0.old.id, $0.new) }) { a, _ in a } }
                    }
                }
                if busy { Note(t("Chwila…", "One moment…"), app.look.light) }
            }
            .disabled(busy)
        }
        if kind == .mods, !list.isEmpty { check }
        if kind == .mods, !Mods.missingFaster(profile).isEmpty {
            Item(sign: Sign.fps, title: t("Dodaj mody wydajności", "Add mods that make it faster"), note: t("Sodium, FerriteCore i podobne, jeśli są dla tej wersji", "Sodium, FerriteCore and the like, if they are out for this version")) {
                work {
                    try Snapshots.make(profile, t("Przed modami wydajności", "Before the faster mods"))
                    if try await Mods.installFaster(profile) == 0 { throw Problem(t("Dla tej wersji gry nie ma jeszcze żadnego z nich.", "None of them is out for this version of the game yet.")) }
                }
            }
            .disabled(busy)
        }
        fromFile(t("Dodaj z pliku", "Add from a file"))
    }

    /// Whether the mods fit each other, with a tap that adds those missing.
    @ViewBuilder private var check: some View {
        if let trouble = troubles {
            let missing = trouble.map(\.missing).filter { !$0.isEmpty }
            Card {
                Heading(sign: trouble.isEmpty ? Sign.done : Sign.search, title: trouble.isEmpty ? t("Mody do siebie pasują", "The mods fit each other") : t("Z tym gra może nie ruszyć", "The game may not start with these"))
                ForEach(trouble) { Note("• " + $0.text, $0.stops ? .bad : .ink) }
                if !missing.isEmpty {
                    Primary(t("Dodaj i włącz brakujące (\(missing.count))", "Add and switch on what is missing (\(missing.count))")) {
                        work {
                            let left = try await Mods.addMissing(profile, missing)
                            troubles = try await Mods.check(profile)
                            if !left.isEmpty { throw Problem(t("Nie ma ich dla tej wersji gry: ", "These are not out for this version of the game: ") + left.joined(separator: ", ") + ".") }
                        }
                    }
                }
            }
            .disabled(busy)
        } else {
            Item(sign: Sign.search, title: t("Sprawdź, czy mody do siebie pasują", "Check whether the mods fit each other"), note: t("Brakujące, podwójne i dla innej wersji gry", "Missing ones, doubles and those for another version of the game")) {
                work { troubles = try await Mods.check(profile) }
            }
            .disabled(busy)
        }
    }

    private func fromFile(_ title: String) -> some View {
        Item(sign: Sign.take, title: title, note: kind == .modpacks ? t("Plik .mrpack albo .zip z CurseForge", "An .mrpack file, or a .zip from CurseForge") : t("Plik \(kind.end) z telefonu", "A \(kind.end) file on the phone")) { picking = true }.disabled(busy || app.progress != nil)
    }

    private func row(_ m: Mod) -> some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(m.name).font(.outfit(15, bold: true)).foregroundStyle(m.on ? Color.ink : Color.muted).lineLimit(1)
                if fresh?[m.id] != nil { Text(t("Jest nowsza wersja", "A newer version is out")).font(.outfit(13)).foregroundStyle(app.look.light) } else if !m.version.isEmpty {
                    Text(m.version).font(.outfit(13)).foregroundStyle(Color.muted).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if fresh?[m.id] != nil { Tool(sign: Sign.update, name: t("Aktualizuj: \(m.name)", "Update: \(m.name)"), color: app.look.light) { work { try await update(m) } } }
            Tool(sign: Sign.delete, name: t("Usuń: \(m.name)", "Delete: \(m.name)")) { leave([m], delete: true) }
            // a pack is switched on in the game itself
            if kind == .mods { Toggle(m.name, isOn: Binding(get: { m.on }, set: { on in if on { attempt { try Mods.turn(m, true) } } else { leave([m], delete: false) } })).labelsHidden().tint(app.look.accent) }
        }
    }

    /// Picking a few at once, and what to do with them.
    @ViewBuilder private var marking: some View {
        if let marked {
            let these = list.filter { marked.contains($0.id) }, all = these.count == list.count
            Note(t("Zaznaczone: \(these.count)", "Picked: \(these.count)"))
            Flow {
                Small(all ? t("Odznacz wszystkie", "Unpick all") : t("Zaznacz wszystkie", "Pick all")) { self.marked = all ? [] : Set(list.map(\.id)) }
                if !these.isEmpty {
                    if kind == .mods {
                        Small(t("Włącz", "Switch on")) { attempt { for m in these { try Mods.turn(m, true) } }; self.marked = nil }
                        Small(t("Wyłącz", "Switch off")) { leave(these.filter(\.on), delete: false) }
                    }
                    Small(t("Usuń", "Delete"), .bad) { leave(these, delete: true) }
                }
                Small(t("Gotowe", "Done")) { self.marked = nil }
            }
        } else { Small(t("Zaznacz kilka", "Pick a few")) { marked = [] } }
    }

    private func markRow(_ m: Mod) -> some View {
        let on = marked?.contains(m.id) == true
        return Button { if on { marked?.remove(m.id) } else { marked?.insert(m.id) } } label: {
            HStack(spacing: 12) {
                Icon(sign: on ? "\u{f14a}" : "\u{f0c8}", color: on ? app.look.light : .muted).frame(width: 24)
                Text(m.name).foregroundStyle(m.on ? Color.ink : Color.muted).lineLimit(1)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(Pressed()).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func names(_ list: [Mod]) -> String { list.prefix(12).map(\.name).joined(separator: "\n") + (list.count > 12 ? t("\n…i jeszcze \(list.count - 12)", "\n…and \(list.count - 12) more") : "") }

    /// Switches off or deletes; first asks when others need these, and before a delete always.
    private func leave(_ these: [Mod], delete: Bool) {
        guard !these.isEmpty else { return }
        let broken = kind == .mods ? Mods.dependent(list, these.filter(\.on)) : []
        if !broken.isEmpty { leaving = Leaving(mods: these, delete: delete, broken: broken) } else if delete { deleted = these } else { away(these, delete: false) }
    }

    private func away(_ these: [Mod], delete: Bool, others: [Mod] = []) {
        attempt {
            for m in others { try Mods.turn(m, false) }
            for m in these { if delete { try Mods.delete(m) } else { try Mods.turn(m, false) } }
        }
        marked = nil
    }

    private func update(_ m: Mod) async throws {
        guard let new = fresh?[m.id], let place else { return }
        try await Mods.install(place, kind, new.project, update: (m, new))
        fresh?[m.id] = nil
    }

    // ---- Modrinth and CurseForge

    private var search: some View {
        Card {
            Heading(sign: Sign.search, title: t("Szukaj", "Search"))
            Chips(options: [(false, "Modrinth"), (true, "CurseForge")], chosen: curse) { curse = $0 }
            Field(name: t("Nazwa", "Name"), text: $text)
            if let trouble { Note(trouble, .bad) } else if found == nil {
                Note(t("Szukam…", "Searching…"))
            } else if found?.isEmpty == true { Note(kind == .modpacks ? t("Nic nie znaleziono dla wersji gry, które działają na iPhonie.", "Nothing found for the versions of the game that run on an iPhone.") : t("Nic nie znaleziono dla Minecrafta \(profile.version).", "Nothing found for Minecraft \(profile.version).")) }
            if busy { Note(t("Pobieranie…", "Downloading…"), app.look.light) }
            ForEach(found ?? []) { result($0) }
            if more { Item(sign: Sign.down, title: t("Pokaż więcej", "Show more"), note: "") { Task { await look(from: found?.count ?? 0) } } }
        }
    }

    /// `who` of the friends uses it.
    private func result(_ f: Found, who: String = "") -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: f.icon)) { $0.resizable() } placeholder: { Color.well }.frame(width: 44, height: 44).clipShape(.rect(cornerRadius: 8)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(f.title).font(.outfit(15, bold: true)).lineLimit(1)
                Text(f.text).font(.outfit(13)).foregroundStyle(Color.muted).lineLimit(2)
                if !who.isEmpty { Text(t("Używają: ", "Used by: ") + who).font(.outfit(13)).foregroundStyle(app.look.light).lineLimit(1) }
            }
            Spacer(minLength: 0)
            if place != nil {
                HStack(spacing: 0) {
                    Tool(sign: Sign.list, name: t("Wybierz wersję: \(f.title)", "Choose a version: \(f.title)")) { choosing = f }
                    if here.contains(f.project) { Icon(sign: Sign.done, color: app.look.light).frame(width: 44, height: 44) } else {
                        Tool(sign: Sign.add, name: t("Dodaj: \(f.title)", "Add: \(f.title)"), color: app.look.light) { add(f) }
                    }
                }
                .disabled(busy || app.progress != nil)
            }
        }
    }

    /// What friends use of this kind and the profile has not.
    private var liked: [Popular] {
        let type = kind == .mods ? "mod" : kind == .packs ? "resourcepack" : kind == .shaders ? "shader" : ""
        return popular.filter { $0.type == type && !here.contains($0.key) }
    }

    /// Without a version chosen by the player it is the newest one that fits.
    private func add(_ f: Found, _ chosen: String = "") {
        if kind == .modpacks {
            Task {
                await app.unpackFrom(icon: f.icon) {
                    let (file, from) = try await Modpacks.download(f.project, f.title, chosen)
                    return (file, from)
                }
            }
        } else { add(project: f.project, chosen) }
    }

    private func add(project: String, _ chosen: String = "") {
        if let place {
            work {
                let left = try await Mods.install(place, kind, project, chosen: chosen)
                hands += 1
                if !left.isEmpty { app.message = t("Autor pozwala pobrać to tylko ze strony CurseForge: ", "The author lets you download this only from CurseForge's page: ") + left.map(\.title).joined(separator: ", ") + t(". Zrobisz to na górze tej zakładki.", ". You can do it at the top of this tab.") }
            }
        }
    }

    private func unpackFile(_ result: Result<URL, Error>) {
        Task {
            await app.unpack {
                let picked = try result.get(), open = picked.startAccessingSecurityScopedResource()
                defer { if open { picked.stopAccessingSecurityScopedResource() } }
                let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
                try FileManager.default.copyItem(at: picked, to: file)
                return file
            }
        }
    }

    private func look(from: Int) async {
        trouble = nil
        do {
            let new: [Found] = try await Core.shared.call("search", text, kind.rawValue, profile.version, "\(from)", curse ? "curse" : "")
            guard !Task.isCancelled else { return }
            let old = from == 0 ? [] : found ?? []
            found = old + new.filter { n in !old.contains { $0.id == n.id } }
            more = new.count >= 19
        } catch let e { if !Task.isCancelled { trouble = e is Problem ? e.localizedDescription : t("Nie udało się połączyć. Sprawdź internet i szukaj jeszcze raz.", "No connection. Check your internet and search again.") } }
    }

    private func reload() {
        list = place.map { Mods.list($0, kind) } ?? []
        here = place.map(Mods.projects) ?? []
    }

    private func attempt(_ what: () throws -> Void) {
        do { try what() } catch { problem = error.localizedDescription }
        reload()
    }

    private func work(_ what: @escaping () async throws -> Void) {
        busy = true
        Task {
            do { try await what() } catch { problem = error.localizedDescription }
            busy = false
            reload()
        }
    }
}

/// Every version of a project that works with the player's game.
struct Builds: View {
    @Environment(Launcher.self) private var app
    let found: Found, kind: Kind, version: String
    let pick: (Build) -> Void
    @State private var all: [Build]?
    @State private var trouble = false
    @State private var asked = ""

    var body: some View {
        let words = asked.lowercased().split(separator: " ")
        let shown = (all ?? []).filter { b in words.allSatisfy { w in b.name.lowercased().contains(w) || b.type.contains(w) || b.games.contains { $0.contains(w) } } }
        ZStack {
            Color.panel.ignoresSafeArea()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    Text(t("Wersje: \(found.title)", "Versions: \(found.title)")).font(.outfit(18, bold: true)).accessibilityAddTraits(.isHeader)
                    if trouble { Note(t("Nie udało się połączyć. Sprawdź internet.", "No connection. Check your internet."), .bad) } else if all == nil { Note(t("Wczytuję…", "Loading…")) } else {
                        Field(name: t("Szukaj numeru wersji", "Search a version number"), text: $asked)
                        if shown.isEmpty { Note(t("Nic nie pasuje.", "Nothing matches.")) }
                        ForEach(shown) { b in
                            Button { pick(b) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(b.name + (b.type == "release" ? "" : " \(b.type)")).font(.outfit(15, bold: true))
                                    Text("Minecraft \(b.games.joined(separator: ", ")) · \(b.date)").font(.outfit(13)).foregroundStyle(Color.muted)
                                }
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
                            }
                            .buttonStyle(Pressed())
                        }
                    }
                }
                .padding(20)
            }
        }
        .font(.outfit(15)).foregroundStyle(Color.ink).preferredColorScheme(.dark).presentationDetents([.medium, .large])
        .task { do { all = try await Core.shared.call("versionsOf", found.project, kind.rawValue, version) } catch { trouble = true } }
    }
}
