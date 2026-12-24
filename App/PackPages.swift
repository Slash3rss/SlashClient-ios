import SwiftUI

/// The modpack a profile is from: what version it has, and newer ones.
struct PackCard: View {
    @Environment(Launcher.self) private var app
    @Binding var p: Profile
    @State private var origin: PackOrigin?
    // nil until the player asks
    @State private var newer: [Build]?
    @State private var guess: [Found]?
    @State private var choosing: Found?
    @State private var asked: Build?
    @State private var progress: Double?
    @State private var busy = false

    var body: some View {
        Group {
            if let origin { known(origin) } else if Mods.list(p, .mods).count >= 10 { unknown }
        }
        .disabled(busy)
        .onAppear { origin = Modpacks.origin(p) }
        .sheet(item: $choosing) { f in Builds(found: f, kind: .modpacks, version: "") { b in choosing = nil; asked = b } }
        .alert(t("Zmienić paczkę na \(asked?.name ?? "")?", "Change the pack to \(asked?.name ?? "")?"), isPresented: Binding($asked), presenting: asked) { b in
            Button(t("Zmień", "Change")) { change(b) }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { b in Text(about(b)) }
    }

    private func known(_ o: PackOrigin) -> some View {
        Card {
            Heading(sign: Sign.modpack, title: o.title.isEmpty ? t("Paczka modów", "Modpack") : o.title)
            Note(o.number.isEmpty ? t("Launcher nie wie, którą wersję masz.", "The launcher does not know which version you have.") : t("Masz wersję \(o.number).", "You have version \(o.number)."))
            if newer?.isEmpty == true { Note(t("To najnowsza wersja.", "This is the newest version."), app.look.light) }
            ForEach(newer ?? []) { b in
                Primary(t("Aktualizuj do ", "Update to ") + b.name + (b.name.contains(game(b)) ? "" : " (Minecraft \(game(b)))")) { asked = b }
            }
            if let progress { ProgressView(value: progress).tint(app.look.accent) }
            if busy { Note(t("Chwila…", "One moment…"), app.look.light) } else {
                Flow {
                    if newer == nil { Small(t("Sprawdź aktualizacje", "Check for updates")) { work { newer = try await Core.shared.call("packUpdates", o.project, o.id, o.at, p.version) } } }
                    Small(t("Wybierz wersję", "Choose a version")) { choosing = Found(project: o.project, title: o.title, text: "", author: "", icon: "", downloads: 0) }
                }
            }
        }
    }

    /// A profile made before the launcher wrote the pack down; one without many mods hardly comes from one.
    @ViewBuilder private var unknown: some View {
        let name = p.name.replacingOccurrences(of: " \\d+$", with: "", options: .regularExpression)
        if let guess {
            Card {
                Heading(sign: Sign.modpack, title: t("Która to paczka?", "Which pack is it?"))
                if guess.isEmpty { Note(t("Nie ma paczki o takiej nazwie. Zmień nazwę profilu na nazwę paczki i spróbuj ponownie.", "There is no pack of that name. Give the profile the pack's name and try again.")) }
                ForEach(guess) { f in
                    Item(sign: Sign.done, title: f.title, note: f.site) {
                        work {
                            let new = PackOrigin(project: f.project, title: f.title, id: "", number: "", at: "", files: [])
                            try Modpacks.remember(p, new)
                            origin = new
                        }
                    }
                }
            }
        } else {
            Item(sign: Sign.modpack, title: t("To paczka modów? Połącz profil z nią", "Is it a modpack? Link the profile to it"), note: t("Launcher poszuka jej po nazwie „\(name)” i będzie ją aktualizować", "The launcher looks for it by the name “\(name)” and will update it")) {
                work {
                    var all: [Found] = []
                    for site in ["", "curse"] {
                        let some: [Found]? = try? await Core.shared.call("search", name, Kind.modpacks.rawValue, "", "0", site)
                        all += some ?? []
                    }
                    let same = all.filter { $0.title.localizedCaseInsensitiveCompare(name) == .orderedSame }
                    guess = same.isEmpty ? Array(all.prefix(3)) : same
                }
            }
        }
    }

    private func game(_ b: Build) -> String { app.versions.first { b.games.contains($0) } ?? b.games.first ?? "" }

    private func about(_ b: Build) -> String {
        let to = game(b), older = (app.versions.firstIndex(of: to) ?? 0) > (app.versions.firstIndex(of: p.version) ?? 0)
        return (to == p.version ? "" : t("Profil przejdzie na Minecraft \(to). ", "The profile moves to Minecraft \(to). "))
            + (older ? t("To starsza wersja niż teraz, a światów z nowszej gry może nie otworzyć albo je uszkodzić. ", "This version is older than the one now, and may not open worlds of a newer game, or may damage them. ") : "")
            + t("Światy, ustawienia gry i mody, które masz spoza paczki, zostają. Ustawienia modów będą takie jak w nowej paczce. Obecny zestaw zapisze się w kopiach modów.", "Worlds, the game's settings and mods you added yourself stay. The mods' own settings will be as in the new pack. The present set is kept under copies of mods.")
    }

    private func change(_ b: Build) {
        guard let o = origin else { return }
        progress = 0
        work {
            UIApplication.shared.isIdleTimerDisabled = true
            defer {
                UIApplication.shared.isIdleTimerDisabled = false
                progress = nil
            }
            let (file, from) = try await Modpacks.download(o.project, o.title, b.id)
            defer { try? FileManager.default.removeItem(at: file) }
            p = try await Modpacks.update(p, file, from) { progress = $0 }
            origin = Modpacks.origin(p)
            newer = nil
            app.message = t("Paczka ma teraz wersję \(b.name). Gdyby coś nie działało, poprzednie mody są w kopiach modów.", "The pack is now in version \(b.name). If something does not work, the mods from before are under copies of mods.") + (Hands.of(p).isEmpty ? "" : Hands.waiting)
        }
    }

    private func work(_ what: @escaping () async throws -> Void) {
        busy = true
        app.talk {
            defer { busy = false }
            try await what()
        }
    }
}

/// Files that the player gets from CurseForge's page and then shows to the launcher.
struct HandsCard: View {
    @Environment(Launcher.self) private var app
    @Environment(\.openURL) private var openURL
    let place: Profile, done: () -> Void
    @State private var hands: [Hand] = []
    @State private var picking = false

    var body: some View {
        Group {
            if !hands.isEmpty {
                Card {
                    Heading(sign: Sign.take, title: t("Do pobrania ręcznie (\(hands.count))", "To download by hand (\(hands.count))"))
                    Note(t("Autorzy tych plików pozwalają je pobrać tylko ze strony CurseForge. Pobierz je przyciskiem obok, a potem wskaż launcherowi.", "The authors of these files let you download them only from CurseForge's page. Get them with the button beside, then show them to the launcher."))
                    ForEach(hands) { h in
                        HStack(spacing: 4) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(h.title.isEmpty ? h.name : h.title).font(.outfit(15, bold: true)).lineLimit(1)
                                Text(h.name).font(.outfit(13)).foregroundStyle(Color.muted).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Tool(sign: Sign.web, name: t("Otwórz stronę: \(h.title)", "Open the page: \(h.title)"), color: app.look.light) { if let page = URL(string: h.page) { openURL(page) } }
                            Tool(sign: Sign.close, name: t("Nie chcę: \(h.title)", "I do not want it: \(h.title)")) { app.talk { try Hands.save(place, hands.filter { $0 != h }); look() } }
                        }
                    }
                    Primary(t("Wskaż pobrane pliki", "Show the downloaded files")) { picking = true }
                }
            }
        }
        .onAppear(perform: look)
        .onChange(of: place.dir) { look() }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.zip, .data], allowsMultipleSelection: true) { result in
            app.talk {
                let n = try Mods.byHand(place, result.get())
                app.message = n == 0 ? t("To nie są pliki z tej listy albo mają inną wersję.", "These are not the files on the list, or they are of another version.") : t("Dodane pliki: \(n).", "Files added: \(n).")
                look()
                done()
            }
        }
    }

    private func look() { hands = Hands.of(place) }
}
