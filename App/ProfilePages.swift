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
            ForEach(all.filter { !$0.deleted }) { p in
                let on = p == app.profile
                Card {
                    HStack(spacing: 4) {
                        Button { attempt { Profiles.choose(p) } } label: {
                            HStack(spacing: 12) {
                                Image("grass").resizable().frame(width: 40, height: 40).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.name).font(.outfit(16, bold: true)).foregroundStyle(on ? app.look.light : Color.ink)
                                    Text("Minecraft \(p.version)" + (on ? t(" · wybrany", " · chosen") : "")).font(.outfit(13)).foregroundStyle(Color.muted)
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(Pressed())
                        Tool(sign: Sign.edit, name: t("Zmień nazwę: \(p.name)", "Rename: \(p.name)")) { name = p.name; renamed = p }
                        Tool(sign: Sign.delete, name: t("Usuń: \(p.name)", "Remove: \(p.name)")) { attempt { try Profiles.delete(p) } }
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
    @State private var deleted: Mod?
    @State private var problem: String?
    @State private var text = ""
    @State private var found: [Found]?
    @State private var more = false
    @State private var trouble = false

    private var profile: Profile { app.profile }
    private var about: String {
        switch kind {
        case .mods: t("Mody z profilu „\(profile.name)” (Minecraft \(profile.version), Fabric). Mody pisane tylko pod komputer mogą nie ruszyć na telefonie.", "Mods of the profile “\(profile.name)” (Minecraft \(profile.version), Fabric). Mods written only for computers may not start on a phone.")
        case .packs: t("Paczki zasobów z profilu „\(profile.name)”. Włączysz je w grze: Opcje, Paczki zasobów.", "Resource packs of the profile “\(profile.name)”. Turn them on in the game: Options, Resource Packs.")
        case .shaders: t("Shadery wymagają moda Iris z zakładki „Mody” i mocnego telefonu; nie każdy zadziała. Włączysz je w opcjach grafiki w grze.", "Shaders need the Iris mod from the “Mods” tab and a strong phone; not every one will work. Turn them on in the game's video settings.")
        }
    }

    var body: some View {
        Page(title: t("Mody", "Mods")) {
            Chips(options: Kind.allCases.map { ($0, $0.label) }, chosen: kind) { kind = $0 }.disabled(busy)
            Chips(options: [(false, t("Przeglądaj", "Browse")), (true, t("Zainstalowane", "Installed") + (list.isEmpty ? "" : " (\(list.count))"))], chosen: own) { own = $0 }
            Note(about)
            if own { installed } else { search }
        }
        .onAppear { reload() }
        .onChange(of: kind) { fresh = nil; found = nil; reload() }
        // the kind too: another one is another search
        .task(id: text + kind.rawValue) {
            // waits until the player stops typing
            if !text.isEmpty { try? await Task.sleep(for: .seconds(0.4)) }
            if !Task.isCancelled { await look(from: 0) }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.zip, .data]) { result in attempt { try Mods.add(profile, kind, result.get()) } }
        .alert(t("Usunąć z profilu?", "Delete from the profile?"), isPresented: Binding($deleted), presenting: deleted) { m in
            Button(t("Usuń", "Delete"), role: .destructive) { attempt { try Mods.delete(m) } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { m in Text(m.name) }
        .alert(t("Nie udało się", "It did not work"), isPresented: Binding($problem)) {} message: { Text(problem ?? "") }
    }

    // ---- what is in the profile

    @ViewBuilder private var installed: some View {
        if list.isEmpty { Note(t("Nic tu jeszcze nie ma. Znajdziesz coś w „Przeglądaj” albo dodasz z pliku.", "Nothing here yet. Find something under “Browse” or add a file.")) } else {
            Card {
                Heading(sign: kind == .mods ? Sign.mods : kind == .packs ? Sign.palette : Sign.shader, title: t("Zainstalowane", "Installed"))
                ForEach(list) { row($0) }
                if let fresh, fresh.isEmpty { Note(t("Wszystko, co jest na Modrinth, masz w najnowszej wersji.", "Everything that is on Modrinth is up to date.")) } else if let fresh {
                    Primary(t("Aktualizuj wszystkie (\(fresh.count))", "Update all (\(fresh.count))")) { work { for m in list { try await update(m) } } }
                } else {
                    Item(sign: Sign.update, title: t("Sprawdź aktualizacje", "Check for updates"), note: t("Także plików dodanych ręcznie, jeśli są na Modrinth", "Also of files added by hand, if they are on Modrinth")) {
                        work { fresh = Dictionary(try await Mods.updates(profile, kind).map { ($0.old.id, $0.new) }) { a, _ in a } }
                    }
                }
                if busy { Note(t("Chwila…", "One moment…"), app.look.light) }
            }
            .disabled(busy)
        }
        Item(sign: Sign.take, title: t("Dodaj z pliku", "Add from a file"), note: t("Plik \(kind.end) z telefonu", "A \(kind.end) file on the phone")) { picking = true }.disabled(busy)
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
            Tool(sign: Sign.delete, name: t("Usuń: \(m.name)", "Delete: \(m.name)")) { deleted = m }
            // a pack is switched on in the game itself
            if kind == .mods { Toggle(m.name, isOn: Binding(get: { m.on }, set: { on in attempt { try Mods.turn(m, on) } })).labelsHidden().tint(app.look.accent) }
        }
    }

    private func update(_ m: Mod) async throws {
        guard let new = fresh?[m.id] else { return }
        try await Mods.install(profile, kind, new.project, update: (m, new))
        fresh?[m.id] = nil
    }

    // ---- Modrinth

    private var search: some View {
        Card {
            Heading(sign: Sign.search, title: t("Szukaj na Modrinth", "Search on Modrinth"))
            Field(name: t("Nazwa", "Name"), text: $text)
            if trouble { Note(t("Nie udało się połączyć z Modrinth. Sprawdź internet i szukaj jeszcze raz.", "Modrinth could not be reached. Check your connection and search again."), .bad) } else if found == nil {
                Note(t("Szukam…", "Searching…"))
            } else if found?.isEmpty == true { Note(t("Nic nie znaleziono dla Minecrafta \(profile.version).", "Nothing found for Minecraft \(profile.version).")) }
            if busy { Note(t("Pobieranie…", "Downloading…"), app.look.light) }
            ForEach(found ?? []) { result($0) }
            if more { Item(sign: Sign.down, title: t("Pokaż więcej", "Show more"), note: "") { Task { await look(from: found?.count ?? 0) } } }
        }
    }

    private func result(_ f: Found) -> some View {
        HStack(spacing: 12) {
            AsyncImage(url: URL(string: f.icon)) { $0.resizable() } placeholder: { Color.well }.frame(width: 44, height: 44).clipShape(.rect(cornerRadius: 8)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(f.title).font(.outfit(15, bold: true)).lineLimit(1)
                Text(f.text).font(.outfit(13)).foregroundStyle(Color.muted).lineLimit(2)
            }
            Spacer(minLength: 0)
            if here.contains(f.project) { Icon(sign: Sign.done, color: app.look.light).frame(width: 44, height: 44) } else {
                Tool(sign: Sign.add, name: t("Dodaj: \(f.title)", "Add: \(f.title)"), color: app.look.light) { work { try await Mods.install(profile, kind, f.project) } }.disabled(busy)
            }
        }
    }

    private func look(from: Int) async {
        trouble = false
        do {
            let new: [Found] = try await Core.shared.call("search", text, kind.rawValue, profile.version, "\(from)")
            guard !Task.isCancelled else { return }
            let old = from == 0 ? [] : found ?? []
            found = old + new.filter { n in !old.contains { $0.id == n.id } }
            more = new.count >= 19
        } catch { if !Task.isCancelled { trouble = true } }
    }

    private func reload() {
        list = Mods.list(profile, kind)
        here = Mods.projects(profile)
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
