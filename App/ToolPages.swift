import SwiftUI

/// Pictures that profiles had as their icons, to take one again.
struct IconShelf: View {
    @Environment(Launcher.self) private var app
    let profile: Profile
    let changed: (Profile) -> Void
    @State private var all: [(file: URL, used: Bool)] = []
    @State private var removing = false

    var body: some View {
        Group {
            if !all.isEmpty {
                Card {
                    Heading(sign: Sign.picture, title: t("Twoje obrazki", "Your pictures"))
                    Note(removing ? t("Dotknij obrazka, żeby go usunąć. Tych, które ma jakiś profil, usunąć się nie da.", "Tap a picture to delete it. One that a profile has cannot be deleted.") : t("Dotknij, a będzie obrazkiem tego profilu.", "Tap one to make it the picture of this profile."))
                    Flow {
                        ForEach(all.filter { !removing || !$0.used }, id: \.file) { one in
                            Button {
                                app.talk {
                                    if removing { try FileManager.default.removeItem(at: one.file) } else {
                                        try IconLibrary.use(profile, one.file)
                                        changed(try Profiles.save(profile))
                                    }
                                    look()
                                }
                            } label: {
                                if let picture = UIImage(contentsOfFile: one.file.path) { Image(uiImage: picture).resizable().frame(width: 44, height: 44).clipShape(.rect(cornerRadius: 8)) }
                            }
                            .buttonStyle(Pressed()).accessibilityLabel(removing ? t("Usuń obrazek", "Delete the picture") : t("Użyj obrazka", "Use the picture"))
                        }
                        if removing { Small(t("Gotowe", "Done")) { removing = false } } else if all.contains(where: { !$0.used }) { Small(t("Usuwanie", "Delete some")) { removing = true } }
                    }
                }
            }
        }
        .onAppear(perform: look)
        .onChange(of: profile.iconName) { look() }
    }

    private func look() { all = IconLibrary.list() }
}

/// What runs the game: Fabric with our mod or without, Quilt or nothing, and which version of it: the launcher's own, or one the player needs for a mod.
struct LoaderChoice: View {
    @Environment(Launcher.self) private var app
    @Binding var p: Profile
    @State private var all: [String] = []

    private var usual: String { t("Domyślna", "Default") }

    var body: some View {
        Card {
            Heading(sign: Sign.mods, title: t("Rodzaj gry", "Kind of game"))
            Choices(options: GameKind.of(p.version), chosen: p.plain ? Profile.vanilla : p.loader) { set($0, "") }
            LoaderNote(kind: p.loader, version: p.version)
            if !p.plain { HudChoice(kind: p.loader, version: p.version, on: p.hud) { on in app.talk { p = try Profiles.toHud(p, on) } } }
            if !p.plain {
                Pick(label: t("Wersja", "Version"), value: p.loaderVersion.isEmpty ? usual : p.loaderVersion) {} options: {
                    Button(usual) { set(p.loader, "") }
                    ForEach(all, id: \.self) { v in Button(v) { set(p.loader, v) } }
                }
                if let needs = Install(profile: p).needsLoader {
                    Note(t("Mod SlashClient wymaga \(p.loaderName) \(needs) lub nowszej, więc z tą wersją gra ruszy bez niego.", "The SlashClient mod needs \(p.loaderName) \(needs) or newer, so with this version the game starts without it."), .gold)
                } else if !p.loaderVersion.isEmpty { Note(t("Ze starszą wersją nowsze mody, także mod SlashClient, mogą nie ruszyć.", "With an older version newer mods, the SlashClient mod too, may not start.")) }
            }
            if !p.loads.isEmpty, !Install(profile: p).ready { Note(t("Brakujące pliki pobiorą się przy następnym GRAJ.", "Files that are missing are downloaded at the next PLAY.")) }
        }
        .task(id: p.version + p.loader) {
            all = []
            if !p.plain { all = (try? await Core.shared.call("loaders", p.version, p.loader == "quilt" || p.installer ? p.loader + "-" : "")) ?? [] }
        }
    }

    private func set(_ loader: String, _ version: String) {
        app.talk {
            let (new, off) = try Profiles.toKind(p, loader, version)
            p = new
            if !off.isEmpty { app.message = t("Te mody są dla innego loadera, więc są teraz wyłączone: ", "These mods are for another loader, so they are switched off now: ") + off.joined(separator: ", ") + "." }
        }
    }
}

/// More options for Java, for players who were told to use some.
struct JavaOptions: View {
    @Environment(Launcher.self) private var app
    @Binding var p: Profile
    @State private var text = ""
    @State private var wrong: [String] = []

    var body: some View {
        Card {
            Heading(sign: Sign.console, title: t("Dodatkowe argumenty Javy", "More Java arguments"))
            Field(name: t("Zostaw puste, jeśli nie wiesz, co to", "Leave empty if you do not know what this is"), text: $text).textInputAutocapitalization(.never).autocorrectionDisabled()
            if !wrong.isEmpty { Note(t("Z tym gra się nie uruchomi: ", "The game does not start with this: ") + wrong.joined(separator: " "), .bad) } else if clean != p.java {
                Primary(t("Zapisz argumenty", "Save the arguments")) {
                    var new = p
                    new.java = clean
                    app.talk { p = try Profiles.save(new) }
                }
            }
        }
        .onAppear { text = p.java }
        .task(id: text) { wrong = (try? await JavaArgs.of(clean, p))?.wrong ?? [] }
    }

    /// Phones turn two dashes into one long one.
    private var clean: String { String(text.replacingOccurrences(of: "—", with: "--").trimmingCharacters(in: .whitespacesAndNewlines).prefix(2000)) }
}

/// Keys, files of settings and the code of the HUD.
struct GameFiles: View {
    @Environment(Launcher.self) private var app
    let p: Profile

    var body: some View {
        Item(sign: "\u{f11c}", title: t("Konflikty klawiszy", "Key conflicts"), note: t("Dwie czynności na jednym klawiszu, np. po dodaniu moda", "Two actions on one key, such as after adding a mod")) { app.edited = p; app.screen = .keys }
        Item(sign: Sign.configs, title: t("Pliki ustawień modów", "Files of mod settings"), note: t("Edycja folderu config, z kopią poprzedniej wersji", "Edit the config folder, with a copy of the version before")) { app.edited = p; app.screen = .configs }
        if Install(profile: p).withHud { hudCode }
    }

    @ViewBuilder private var hudCode: some View {
        Item(sign: Sign.copy, title: t("Kopiuj kod HUD-u", "Copy the HUD code"), note: t("Dla znajomego, do innego profilu albo na komputer", "For a friend, another profile or a PC")) {
            app.talk(t("Kod ustawień HUD jest w schowku.", "The code of the HUD settings is on the clipboard.")) { UIPasteboard.general.string = try HudCode.copy(p) }
        }
        Item(sign: "\u{f0ea}", title: t("Wklej kod HUD-u", "Paste a HUD code"), note: t("Zastąpi HUD tego profilu, poprzedni zostanie w kopii", "Replaces the HUD of this profile and keeps a copy of the one before")) {
            app.talk(t("HUD z kodu jest gotowy. Poprzedni przywrócisz w „Pliki ustawień modów”, w pliku slashclient-hud.json.", "The HUD from the code is ready. Bring back the one before under “Files of mod settings”, in slashclient-hud.json.")) {
                try HudCode.paste(p, UIPasteboard.general.string ?? "")
            }
        }
    }
}

// ---- files of settings

struct ConfigsPage: View {
    @Environment(Launcher.self) private var app
    private let p = Launcher.shared.edited ?? Launcher.shared.profile
    @State private var all: [(path: String, size: Int)] = []
    @State private var query = ""
    @State private var open: ConfigText?

    var body: some View {
        let words = query.trimmingCharacters(in: .whitespaces), found = all.filter { words.isEmpty || $0.path.localizedCaseInsensitiveContains(words) }
        Page(title: t("Pliki ustawień modów", "Files of mod settings"), back: { app.screen = .profile }) {
            Field(name: t("Szukaj pliku", "Search for a file"), text: $query)
            Note(all.isEmpty ? t("Profil „\(p.name)” nie ma jeszcze plików ustawień. Mody zapisują je przy pierwszym uruchomieniu gry.", "The profile “\(p.name)” has no files of settings yet. Mods write them at the first start of the game.")
                : t("Profil „\(p.name)”, pliki: \(found.count)", "Profile “\(p.name)”, files: \(found.count)"))
            LazyVStack(spacing: 8) {
                ForEach(found, id: \.path) { f in
                    Item(sign: "\u{f15c}", title: f.path, note: f.size < 1024 ? "\(f.size) B" : "\(f.size >> 10) KB") { app.talk { open = try ConfigFiles.read(p, f.path) } }
                }
            }
        }
        .onAppear { all = ConfigFiles.list(p) }
        .fullScreenCover(item: $open, onDismiss: { all = ConfigFiles.list(p) }) { ConfigEditor(p: p, first: $0) }
    }
}

private struct ConfigEditor: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Launcher.self) private var app
    let p: Profile, first: ConfigText
    @State private var file: ConfigText?
    @State private var text = ""
    @State private var status = ""
    @State private var problem: String?
    @State private var trouble: String?
    @State private var changed = false
    @State private var leaving = false
    @State private var defaults = false

    private var now: ConfigText { file ?? first }
    private var dirty: Bool { file != nil && text != now.text }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                Tool(sign: Sign.back, name: t("Wróć", "Back"), color: .ink) { if dirty { leaving = true } else { dismiss() } }
                Text(first.path.split(separator: "/").last ?? "").font(.outfit(16, bold: true)).lineLimit(1)
                Spacer(minLength: 0)
                if !dirty, FileManager.default.fileExists(atPath: ConfigFiles.previous(p, first.path).path) {
                    Tool(sign: Sign.undo, name: t("Przywróć poprzednią wersję", "Bring back the version before"), color: app.look.light) {
                        attempt {
                            try ConfigFiles.back(p, first.path)
                            show(try ConfigFiles.read(p, first.path))
                            status = t("Wróciła poprzednia wersja. Dotknij jeszcze raz, żeby cofnąć.", "The version before is back. Tap again to undo.")
                        }
                    }
                }
                Tool(sign: Sign.delete, name: t("Przywróć domyślne", "Back to defaults")) { defaults = true }
            }
            Note(status.isEmpty ? t("Przed zapisem launcher sprawdza pliki JSON i TOML.", "Before saving, the launcher checks JSON and TOML files.") : status)
            Code(text: $text).clipShape(.rect(cornerRadius: 10)).glass(10)
            Primary(t("Zapisz", "Save")) { Task { await save(anyway: false) } }.disabled(!dirty)
        }
        .padding(.horizontal, 12).padding(.bottom, 8).background(Color.back).font(.outfit(15)).foregroundStyle(Color.ink).preferredColorScheme(Dress.shared.scheme)
        .onAppear { if file == nil { show(first) } }
        .alert(t("Błąd w pliku", "An error in the file"), isPresented: Binding($trouble)) {
            Button(t("Zapisz mimo to", "Save anyway"), role: .destructive) { Task { await save(anyway: true) } }
            Button(t("Popraw", "Correct it"), role: .cancel) {}
        } message: { Text((trouble ?? "") + "\n\n" + t("Z takim plikiem mod może zacząć od ustawień domyślnych albo zatrzymać grę.", "With such a file the mod may go back to its defaults or stop the game.")) }
        .alert(t("Plik się zmienił", "The file has changed"), isPresented: $changed) {
            Button(t("Zapisz", "Save"), role: .destructive) { Task { await save(anyway: true, force: true) } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { Text(t("Gra albo mod zapisały go po otwarciu. Zapis zastąpi tamte zmiany, a one zostaną w kopii.", "The game or a mod wrote it after it was opened. Saving replaces those changes and keeps them as a copy.")) }
        .alert(t("Wyjść bez zapisywania?", "Leave without saving?"), isPresented: $leaving) {
            Button(t("Wyjdź", "Leave"), role: .destructive) { dismiss() }
            Button(t("Zostań", "Stay"), role: .cancel) {}
        } message: { Text(t("Zmiany w tym pliku przepadną.", "The changes in this file will be lost.")) }
        .alert(t("Przywrócić domyślne?", "Back to defaults?"), isPresented: $defaults) {
            Button(t("Przywróć", "Do it"), role: .destructive) { attempt { try ConfigFiles.defaults(p, first.path); dismiss() } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { Text(t("Plik dostanie końcówkę .bak, a mod przy następnym uruchomieniu gry zapisze nowy.", "The file gets the ending .bak, and the mod writes a new one at the next start of the game.")) }
        .alert(t("Nie udało się", "It did not work"), isPresented: Binding($problem)) {} message: { Text(problem ?? "") }
    }

    private struct Check: Decodable { let checked: Bool, problem: String }

    private func show(_ new: ConfigText) {
        file = new
        text = new.text
    }

    private func save(anyway: Bool, force: Bool = false) async {
        let wanted = text
        if !anyway, let c: Check = try? await Core.shared.call("configProblem", first.path, wanted), !c.problem.isEmpty { return trouble = c.problem }
        do {
            file = try ConfigFiles.write(p, now, wanted, force: force)
            status = t("Zapisane. Poprzednia wersja została w kopii.", "Saved. The version before is kept as a copy.")
        } catch is ConfigFiles.Changed { changed = true } catch let e { problem = e.localizedDescription }
    }

    private func attempt(_ what: () throws -> Void) { do { try what() } catch let e { problem = e.localizedDescription } }

    /// UIKit's own field: SwiftUI's turns straight quotes into curly ones, which no mod can read.
    private struct Code: UIViewRepresentable {
        @Binding var text: String

        func makeCoordinator() -> Listener { Listener(self) }

        func makeUIView(context: Context) -> UITextView {
            let v = UITextView()
            v.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
            v.textColor = UIColor(Color.ink)
            v.backgroundColor = UIColor(Color.well)
            v.autocorrectionType = .no
            v.autocapitalizationType = .none
            v.spellCheckingType = .no
            v.smartQuotesType = .no
            v.smartDashesType = .no
            v.smartInsertDeleteType = .no
            v.keyboardDismissMode = .interactive
            v.delegate = context.coordinator
            return v
        }

        func updateUIView(_ v: UITextView, context: Context) {
            context.coordinator.view = self
            if v.text != text { v.text = text }
        }

        final class Listener: NSObject, UITextViewDelegate {
            var view: Code
            init(_ view: Code) { self.view = view }
            func textViewDidChange(_ v: UITextView) { view.text = v.text }
        }
    }
}

// ---- keys

struct KeysPage: View {
    private struct Answer: Decodable {
        struct Clash: Decodable { let key: String, actions: [Action] }
        struct Action: Decodable { let action, name: String, mod: Bool, to, toName: String }
        let count: Int, clashes: [Clash], fixes: [String: String]
    }

    @Environment(Launcher.self) private var app
    private let p = Launcher.shared.edited ?? Launcher.shared.profile
    @State private var read: Answer?
    @State private var names: [String: String] = [:]

    private var options: URL { p.dir.appending(path: "options.txt") }

    var body: some View {
        Page(title: t("Konflikty klawiszy", "Key conflicts"), back: { app.screen = .profile }) {
            if let read {
                Note(read.count == 0 ? t("Profil „\(p.name)” nie ma jeszcze zapisanych klawiszy. Pojawią się po pierwszym uruchomieniu gry.", "The profile “\(p.name)” has no saved keys yet. They will be here after the first start of the game.")
                    : read.clashes.isEmpty ? t("Żadne dwie czynności nie mają tego samego klawisza.", "No two actions have the same key.") : about)
                if read.clashes.count > 1 { Primary(t("Napraw wszystkie (\(read.clashes.count))", "Fix all (\(read.clashes.count))")) { fix(read.fixes) } }
                ForEach(read.clashes, id: \.key) { c in
                    Card {
                        Heading(sign: "\u{f11c}", title: c.key)
                        ForEach(c.actions, id: \.action) { a in Line(what: names[a.action] ?? a.name, value: a.toName.isEmpty ? "" : "→ " + a.toName) }
                        Primary(t("Napraw", "Fix")) { fix(Dictionary(c.actions.filter { !$0.to.isEmpty }.map { ($0.action, $0.to) }) { a, _ in a }) }
                    }
                }
            }
        }
        .task { await look() }
    }

    private var about: String {
        t("Czynności ze strzałką dostaną wolne klawisze, pozostałe zostaną na swoich. Naciśniesz je na klawiaturze podłączonej do telefonu; przyciski na ekranie działają jak dotąd.", "Actions with an arrow get free keys, the others keep theirs. Press them on a keyboard connected to the phone; the buttons on the screen work as before.")
            + (p.shared ? t(" Ten profil ma wspólne ustawienia gry, więc zmiana obejmie też inne.", " This profile has common game settings, so others change too.") : "")
    }

    private func look() async {
        guard let new: Answer = try? await Core.shared.call("keys", (try? String(contentsOf: options, encoding: .utf8)) ?? "") else { return }
        let wanted = Set(new.clashes.flatMap(\.actions).filter(\.mod).map(\.action)), profile = p
        names = await Task.detached { Mods.keyNames(profile, wanted) }.value
        read = new
    }

    private func fix(_ to: [String: String]) {
        app.talk {
            guard !to.isEmpty else { throw Problem(t("Nie ma już wolnych klawiszy.", "There are no free keys left.")) }
            let text: String = try await Core.shared.call("moveKeys", String(contentsOf: options, encoding: .utf8), String(decoding: (to as Json).data, as: UTF8.self))
            try text.write(to: options, atomically: true, encoding: .utf8)
            await look()
        }
    }
}

// ---- how games went

/// The last games, each with its summary one tap away.
struct LastSessions: View {
    @Environment(Launcher.self) private var app
    @State private var on = Sessions.shown
    @State private var all = Sessions.all()

    var body: some View {
        Card {
            Heading(sign: Sign.list, title: t("Ostatnie gry", "Last games"))
            Switch(title: t("Pokazuj podsumowanie po grze", "Show a summary after a game"), on: Binding(get: { on }, set: { on = $0; Sessions.shown = $0 }))
            ForEach(all.prefix(10)) { s in
                Button { app.summary = s } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.name).font(.outfit(15, bold: true)).lineLimit(1)
                            Text(([s.day] + s.places.prefix(1).map(\.name)).joined(separator: " · ")).font(.outfit(13)).foregroundStyle(Color.muted).lineLimit(1)
                        }
                        Spacer(minLength: 0)
                        Text(PlayTime.text(s.ms)).font(.outfit(15, bold: true))
                    }
                    .frame(minHeight: 44).contentShape(.rect)
                }
                .buttonStyle(Pressed())
            }
        }
    }
}

// ---- clips

/// Cuts a part out of a clip into a new one. `done` after it is saved.
struct TrimClip: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Launcher.self) private var app
    let shot: Shot, done: () -> Void
    @State private var clip: Clip?
    @State private var picture: UIImage?
    @State private var from = 0.0
    @State private var to = 1.0
    @State private var at = 0
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        let last = Double(max(1, (clip?.frames.count ?? 0) - 1))
        VStack(spacing: 10) {
            HStack(spacing: 4) {
                Tool(sign: Sign.back, name: t("Wróć", "Back"), color: .ink) { dismiss() }
                Text(t("Przytnij klip", "Trim the clip")).font(.outfit(16, bold: true))
                Spacer(minLength: 0)
            }
            ZStack {
                Color.back
                if let picture { Image(uiImage: picture).resizable().scaledToFit() }
            }
            if let clip, clip.frames.count > 1 {
                Note(t("Od \(time(from)) do \(time(to)), razem \(time(to - from + 1)). Powstanie nowy klip, ten zostanie.", "From \(time(from)) to \(time(to)), \(time(to - from + 1)) in all. This makes a new clip and keeps this one."))
                slider(t("Początek", "Start"), Binding(get: { from }, set: { from = min($0.rounded(), to - 1); at = Int(from) }), last)
                slider(t("Koniec", "End"), Binding(get: { to }, set: { to = max($0.rounded(), from + 1); at = Int(to) }), last)
                Primary(busy ? t("Chwila…", "One moment…") : t("Zapisz jako nowy klip", "Save as a new clip")) { save() }.disabled(busy)
            } else { Note(clip == nil ? t("Wczytuję…", "Loading…") : t("Tego klipu nie da się przyciąć.", "This clip cannot be trimmed.")) }
        }
        .padding(12).background(Color.back).font(.outfit(15)).foregroundStyle(Color.ink).preferredColorScheme(Dress.shared.scheme)
        .task {
            let file = shot.file
            clip = await Task.detached { Clip(file) }.value
            to = Double(max(1, (clip?.frames.count ?? 0) - 1))
        }
        .task(id: "\(at) \(clip == nil)") {
            guard let clip, at < clip.frames.count else { return }
            let i = at
            if let new = await Task.detached(operation: { Gallery.small(clip.frame(i), 1280) }).value, !Task.isCancelled { picture = new }
        }
        .alert(t("Nie udało się", "It did not work"), isPresented: Binding($problem)) {} message: { Text(problem ?? "") }
    }

    private func slider(_ name: String, _ value: Binding<Double>, _ last: Double) -> some View {
        HStack(spacing: 12) {
            Text(name).font(.outfit(13)).foregroundStyle(Color.muted).frame(width: 70, alignment: .leading)
            Slider(value: value, in: 0...last).tint(app.look.accent).accessibilityLabel(name)
        }
    }

    private func time(_ frames: Double) -> String { String(format: "%.1f s", frames * (clip?.time ?? 0)) }

    private func save() {
        guard let clip else { return }
        busy = true
        let file = shot.file, part = Int(from)...Int(to)
        Task {
            do {
                try await Task.detached { _ = try clip.trimmed(file, part) }.value
                done()
                dismiss()
            } catch { problem = error.localizedDescription }
            busy = false
        }
    }
}
