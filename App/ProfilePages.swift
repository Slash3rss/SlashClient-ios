import SwiftUI
import UniformTypeIdentifiers

/// All profiles: choosing, adding, renaming and removing.
struct ProfilesPage: View {
    @Binding var chosen: Profile
    let versions: [String]
    @State private var all = Profiles.all()
    @State private var adding = false
    @State private var name = ""
    @State private var version = "26.3"
    @State private var renamed: Profile?
    @State private var erased: Profile?
    @State private var problem: String?

    var body: some View {
        List {
            Section {
                ForEach(all.filter { !$0.deleted }) { p in
                    Button { choose(p) } label: {
                        LabeledContent {
                            if p == chosen { Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityLabel(t("wybrany", "chosen")) }
                        } label: {
                            Text(p.name).foregroundStyle(.primary)
                            Text("Minecraft \(p.version)")
                        }
                    }
                    .swipeActions {
                        Button(t("Usuń", "Remove"), role: .destructive) { attempt { try Profiles.delete(p) } }
                        Button(t("Nazwa", "Name")) { name = p.name; renamed = p }
                    }
                    .contextMenu {
                        Button(t("Zmień nazwę", "Rename")) { name = p.name; renamed = p }
                        Button(t("Usuń", "Remove"), role: .destructive) { attempt { try Profiles.delete(p) } }
                    }
                }
                Button(t("Nowy profil", "New profile")) { name = ""; adding = true }
            } footer: {
                Text(t("Każdy profil ma własne światy, mody i ustawienia.", "Each profile has its own worlds, mods and settings."))
            }
            let removed = all.filter(\.deleted)
            if !removed.isEmpty {
                Section {
                    ForEach(removed) { p in
                        LabeledContent(p.name) {
                            Button(t("Przywróć", "Restore")) { attempt { try Profiles.delete(p, false) } }.buttonStyle(.borderless)
                            Button(t("Skasuj", "Erase"), role: .destructive) { erased = p }.buttonStyle(.borderless)
                        }
                    }
                } header: {
                    Text(t("Usunięte", "Removed"))
                } footer: {
                    Text(t("Ich światy nadal są w telefonie. Znikną dopiero po „Skasuj”.", "Their worlds are still on the phone. Only “Erase” deletes them."))
                }
            }
        }
        .navigationTitle(t("Profile", "Profiles"))
        .sheet(isPresented: $adding) {
            NavigationStack {
                Form {
                    TextField(t("Nazwa (może być pusta)", "Name (can be empty)"), text: $name)
                    Picker("Minecraft", selection: $version) { ForEach(versions, id: \.self) { Text($0) } }
                }
                .navigationTitle(t("Nowy profil", "New profile"))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button(t("Anuluj", "Cancel")) { adding = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(t("Dodaj", "Add")) {
                            adding = false
                            attempt { choose(try Profiles.create(name, version)) }
                        }
                    }
                }
            }
        }
        .alert(t("Zmień nazwę", "Rename"), isPresented: Binding(get: { renamed != nil }, set: { if !$0 { renamed = nil } }), presenting: renamed) { p in
            TextField(t("Nazwa", "Name"), text: $name)
            Button("OK") { attempt { try Profiles.rename(p, name) } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        }
        .alert(t("Skasować na zawsze?", "Erase for good?"), isPresented: Binding(get: { erased != nil }, set: { if !$0 { erased = nil } }), presenting: erased) { p in
            Button(t("Skasuj", "Erase"), role: .destructive) { attempt { try Profiles.erase(p) } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { p in
            Text(t("„\(p.name)” zniknie razem ze światami, modami i zrzutami ekranu. Tego nie da się cofnąć.", "“\(p.name)” will be gone with its worlds, mods and screenshots. This cannot be undone."))
        }
        .alert(t("Nie udało się", "It did not work"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {} message: { Text(problem ?? "") }
    }

    private func choose(_ p: Profile) {
        Profiles.choose(p)
        chosen = p
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { problem = error.localizedDescription }
        all = Profiles.all()
        // renamed, or gone
        chosen = Profiles.current()
    }
}

/// Mods, resource packs and shaders of a profile.
struct ModsPage: View {
    let profile: Profile
    @State private var kind = Kind.mods
    @State private var list: [Mod] = []
    @State private var fresh: [String: Extra] = [:]
    @State private var busy = false
    @State private var picking = false
    @State private var deleted: Mod?
    @State private var problem: String?

    var body: some View {
        List {
            Picker("", selection: $kind) { ForEach(Kind.allCases, id: \.self) { Text($0.label) } }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            Section {
                NavigationLink(t("Szukaj w Modrinth", "Search Modrinth")) { SearchPage(profile: profile, kind: kind) }
                Button(t("Dodaj z pliku", "Add from a file")) { picking = true }
                if !list.isEmpty { Button(t("Sprawdź aktualizacje", "Check for updates")) { work { try await look() } } }
                if !fresh.isEmpty { Button(t("Aktualizuj wszystkie (\(fresh.count))", "Update all (\(fresh.count))")) { work { for m in list { if let e = fresh[m.id] { try await Mods.install(profile, kind, e.project, update: (m, e)); fresh[m.id] = nil } } } } }
                if busy { ProgressView() }
            }
            .disabled(busy)
            Section {
                ForEach(list) { m in
                    // a pack is switched on in the game itself
                    if kind == .mods {
                        Toggle(isOn: Binding(get: { m.on }, set: { on in attempt { try Mods.turn(m, on) } })) { row(m) }.swipeActions { remove(m) }
                    } else { row(m).swipeActions { remove(m) } }
                }
                if list.isEmpty { Text(t("Nic tu jeszcze nie ma.", "There is nothing here yet.")).foregroundStyle(.secondary) }
            } footer: {
                Text(kind == .mods ? t("Przesuń w lewo, żeby usunąć. Mod SlashClient i Fabric API są w każdym profilu.", "Swipe left to delete. The SlashClient mod and the Fabric API are in every profile.")
                    : kind == .packs ? t("Włączysz je w grze: Opcje, Paczki zasobów.", "Turn them on in the game: Options, Resource Packs.")
                    : t("Potrzebny jest mod Iris. Shadery włączysz w opcjach grafiki w grze. Na telefonie mocno zmniejszają FPS.", "They need the Iris mod. Turn shaders on in the game's video settings. On a phone they cost a lot of FPS."))
            }
            .disabled(busy)
        }
        .navigationTitle(profile.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { reload() }
        .onChange(of: kind) { fresh = [:]; reload() }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.zip, .data]) { result in attempt { try Mods.add(profile, kind, result.get()) } }
        .alert(t("Usunąć z profilu?", "Delete from the profile?"), isPresented: Binding(get: { deleted != nil }, set: { if !$0 { deleted = nil } }), presenting: deleted) { m in
            Button(t("Usuń", "Delete"), role: .destructive) { attempt { try Mods.delete(m) } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { m in Text(m.name) }
        .alert(t("Nie udało się", "It did not work"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {} message: { Text(problem ?? "") }
    }

    private func row(_ m: Mod) -> some View {
        VStack(alignment: .leading) {
            Text(m.name)
            let about = [m.version, fresh[m.id] == nil ? "" : t("jest nowsza wersja", "a newer version is out")].filter { !$0.isEmpty }.joined(separator: " · ")
            if !about.isEmpty { Text(about).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private func remove(_ m: Mod) -> some View { Button(t("Usuń", "Delete")) { deleted = m }.tint(.red) }

    private func look() async throws {
        fresh = Dictionary(try await Mods.updates(profile, kind).map { ($0.old.id, $0.new) }) { a, _ in a }
        if fresh.isEmpty { problem = t("Wszystko jest aktualne.", "Everything is up to date.") }
    }

    private func reload() { list = Mods.list(profile, kind) }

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

struct SearchPage: View {
    let profile: Profile, kind: Kind
    @State private var text = ""
    @State private var found: [Found] = []
    @State private var more = false
    @State private var here: Set<String> = []
    @State private var adding: String?
    @State private var problem: String?

    var body: some View {
        List {
            ForEach(found) { f in
                HStack {
                    AsyncImage(url: URL(string: f.icon)) { $0.resizable() } placeholder: { Color.gray.opacity(0.2) }.frame(width: 44, height: 44).clipShape(.rect(cornerRadius: 8)).accessibilityHidden(true)
                    VStack(alignment: .leading) {
                        Text(f.title)
                        Text(f.text).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer()
                    if adding == f.project { ProgressView() } else if here.contains(f.project) {
                        Image(systemName: "checkmark").foregroundStyle(.green).accessibilityLabel(t("dodane", "added"))
                    } else {
                        Button(t("Dodaj", "Add")) { add(f) }.buttonStyle(.bordered).disabled(adding != nil)
                    }
                }
            }
            if more { Button(t("Pokaż więcej", "Show more")) { Task { await search(from: found.count) } } }
        }
        .navigationTitle(kind.label)
        .searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: t("Szukaj w Modrinth", "Search Modrinth"))
        .task(id: text) {
            here = Mods.projects(profile)
            // waits until the player stops typing
            if !text.isEmpty { try? await Task.sleep(for: .seconds(0.4)) }
            if !Task.isCancelled { await search(from: 0) }
        }
        .alert(t("Nie udało się", "It did not work"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {} message: { Text(problem ?? "") }
    }

    private func search(from: Int) async {
        do {
            let new: [Found] = try await Core.shared.call("search", text, kind.rawValue, profile.version, "\(from)")
            guard !Task.isCancelled else { return }
            let old = from == 0 ? [] : found
            found = old + new.filter { n in !old.contains { $0.id == n.id } }
            more = new.count >= 19
        } catch { problem = error.localizedDescription }
    }

    private func add(_ f: Found) {
        adding = f.project
        Task {
            do { try await Mods.install(profile, kind, f.project) } catch { problem = error.localizedDescription }
            here = Mods.projects(profile)
            adding = nil
        }
    }
}
