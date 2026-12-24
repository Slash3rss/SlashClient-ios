import SwiftUI

struct SkinPage: View {
    @Environment(Launcher.self) private var app
    // another account has another skin and other capes
    var body: some View { SkinOf(who: app.account).id(app.account?.uuid) }
}

private struct SkinOf: View {
    @Environment(Launcher.self) private var app
    let who: Account?
    @State private var picked: Skin?
    @State private var pickedName: String?
    @State private var worn: Skin?
    @State private var note = t("Wczytuję…", "Loading…")
    @State private var capes: [Cape] = []
    @State private var tried: Cape?
    @State private var kept = Skins.kept()
    @State private var busy = false
    @State private var picking = false
    @State private var renamed: Kept?
    @State private var name = ""
    @State private var forgotten: Kept?
    @State private var said: String?
    @State private var drawing = false
    /// The offline account has a skin of its own, not the one of the premium player with this nick.
    @State private var ownOffline = false
    /// The skin of an offline account is kept by the SlashClient account.
    private var signed: Bool { Social.shared.signedIn && Social.shared.offlineSkins }

    private var bare: Cape { Cape(id: "", name: t("Bez peleryny", "No cape"), worn: !capes.contains(where: \.worn), picture: nil) }

    var body: some View {
        Page(title: "Skin") {
            Card {
                if let who { Text(who.name).font(.outfit(17, bold: true)) }
                if let shown = picked ?? worn {
                    SkinView(skin: shown, cape: (tried ?? capes.first(where: \.worn))?.picture, back: tried != nil).frame(height: 320).id(tried != nil)
                    Note(picked != nil || tried != nil ? t("Podgląd. Obróć palcem.", "Preview. Turn it with a finger.") : ownOffline ? t("Skin tego konta offline. Na tym samym serwerze widzą go gracze z modem SlashClient.", "The skin of this offline account. On the same server players with the SlashClient mod see it.") : who?.offline == true ? t("Konto offline: to skin gracza premium o tym samym nicku. Na serwerach offline inni zobaczą domyślny skin.", "An offline account: this is the skin of the premium player with the same nick. On offline servers others will see the default skin.") : t("Twój skin. Obróć palcem.", "Your skin. Turn it with a finger."))
                } else { Note(note) }
            }
            if let picked {
                Card {
                    Heading(sign: Sign.skin, title: t("Ręce", "Arms"))
                    Note(t("Wybierz te, pod które skin był rysowany.", "Pick the ones the skin was drawn for."))
                    Chips(options: [(false, t("Zwykłe", "Classic")), (true, t("Cienkie", "Slim"))], chosen: picked.slim) { self.picked?.slim = $0 }
                }
                Primary(busy ? t("Zapisuję…", "Saving…") : t("Ustaw ten skin", "Wear this skin")) { wear(picked) }
            }
            if ownOffline, let who {
                Item(sign: Sign.delete, title: t("Usuń skin tego konta", "Remove this account's skin"), note: t("Wróci skin gracza premium o tym samym nicku", "The skin of the premium player with the same nick comes back")) { remove(who) }
            }
            Item(sign: Sign.edit, title: t("Edytor skina", "Skin editor"), note: picked ?? worn == nil ? t("Narysuj własny skin", "Draw a skin of your own") : t("Przerób ten skin po swojemu", "Change this skin your way")) { drawing = true }
            Item(sign: Sign.take, title: t("Wybierz plik ze skinem", "Pick a skin file"), note: t("PNG 64×64 albo 64×32", "PNG of 64×64 or 64×32")) { picking = true }
            if !capes.isEmpty { cloaks }
            if !kept.isEmpty { own }
        }
        .disabled(busy)
        .task(id: signed) { await load() }
        .fullScreenCover(isPresented: $drawing) {
            SkinEditor(from: picked ?? worn, name: pickedName ?? who?.name ?? "") { skin, name in
                change { try Skins.keep(skin, name) }
                picked = skin
                pickedName = name
                if said == nil { said = t("Skin jest w „Twoje skiny”. Dotknij „Ustaw ten skin”, żeby go nosić.", "The skin is in “Your skins”. Tap “Wear this skin” to put it on.") }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.png]) { result in
            do {
                let file = try result.get(), open = file.startAccessingSecurityScopedResource()
                defer { if open { file.stopAccessingSecurityScopedResource() } }
                guard try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0 <= Skin.most else { throw Skins.tooBig }
                picked = try Skin(Data(contentsOf: file))
                pickedName = String(file.deletingPathExtension().lastPathComponent.prefix(40))
            } catch { said = error.localizedDescription }
        }
        .alert(t("Zmień nazwę", "Rename"), isPresented: Binding($renamed), presenting: renamed) { k in
            TextField(t("Nazwa", "Name"), text: $name)
            Button("OK") { change { try Skins.rename(k.id, String(name.prefix(40))) } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        }
        .alert(t("Usunąć ten skin?", "Delete this skin?"), isPresented: Binding($forgotten), presenting: forgotten) { k in
            Button(t("Usuń", "Delete"), role: .destructive) { change { try Skins.forget(k) } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { k in Text(t("„\(k.name)” zniknie z telefonu. Konto, które go nosi, dalej go ma.", "“\(k.name)” will be gone from the phone. An account that wears it still has it.")) }
        .alert("Skin", isPresented: Binding($said)) {} message: { Text(said ?? "") }
    }

    private var cloaks: some View {
        Card {
            Heading(sign: Sign.cape, title: t("Peleryny", "Capes"))
            let now = tried ?? capes.first(where: \.worn) ?? bare
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach([bare] + capes) { c in
                        let on = c.id == now.id
                        Button { tried = c } label: {
                            VStack(spacing: 8) {
                                Group {
                                    // the outer side of the cape in its picture
                                    if let part = c.picture?.cropping(to: CGRect(x: 1, y: 1, width: 10, height: 16)) { Image(decorative: part, scale: 1).interpolation(.none).resizable() } else { Color.clear }
                                }
                                .frame(width: 40, height: 64)
                                Text(c.name).font(.outfit(13)).foregroundStyle(c.worn ? app.look.light : Color.ink).lineLimit(1)
                            }
                            .padding(10).frame(width: 96).glass(10, fill: on ? app.look.accent.opacity(0.25) : .well, edge: on ? app.look.accent.opacity(0.6) : .glassEdge)
                        }
                        .buttonStyle(Pressed()).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
            if let c = tried, !c.worn {
                Primary(busy ? t("Zapisuję…", "Saving…") : c.id.isEmpty ? t("Zdejmij pelerynę", "Take the cape off") : t("Załóż tę pelerynę", "Wear this cape")) {
                    save(c.id.isEmpty ? t("Peleryna zdjęta.", "The cape is off.") : t("Peleryna założona. W grze zobaczysz ją po ponownym wejściu.", "The cape is on. You will see it in the game when you join again.")) { account in
                        try await Skins.wear(account, c.id.isEmpty ? nil : c.id)
                        for i in capes.indices { capes[i].worn = capes[i].id == c.id }
                        tried = nil
                    }
                }
            }
        }
    }

    private var own: some View {
        Card {
            Heading(sign: Sign.skin, title: t("Twoje skiny", "Your skins"))
            ForEach(kept) { k in
                HStack(spacing: 4) {
                    Button { picked = k.skin; pickedName = nil } label: {
                        HStack(spacing: 14) {
                            SkinView(skin: k.skin, turning: false).frame(width: 48, height: 80).allowsHitTesting(false)
                            Text(k.name).font(.outfit(15, bold: true))
                            Spacer(minLength: 0)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(Pressed()).accessibilityLabel(t("Pokaż: \(k.name)", "Show: \(k.name)"))
                    Tool(sign: Sign.edit, name: t("Zmień nazwę: \(k.name)", "Rename: \(k.name)")) { name = k.name; renamed = k }
                    Tool(sign: Sign.delete, name: t("Usuń: \(k.name)", "Delete: \(k.name)")) { forgotten = k }
                }
            }
        }
    }

    private func load() async {
        guard let who else { note = t("Zaloguj się, żeby zobaczyć swój skin.", "Sign in to see your skin."); return }
        do {
            worn = try await Skins.current(who)
            ownOffline = who.offline && signed && OfflineSkins.of(OfflineSkins.known(), who.name) != nil
            note = t("To konto ma domyślny skin.", "This account has the default skin.")
        } catch { note = t("Nie udało się wczytać skina. Sprawdź internet.", "Your skin could not be loaded. Check your connection.") }
        // without them the page still works, so a failure here only leaves the capes out
        if !who.offline, let account = try? await app.signed(who), let all = try? await Skins.capes(account) { capes = all }
    }

    private func wear(_ skin: Skin) {
        if let who, who.offline {
            guard signed else { return said = t("Skin konta offline zapisuje się na koncie SlashClient. Najpierw zaloguj się w zakładce „Znajomi”.", "The skin of an offline account is kept on your SlashClient account. First sign in under “Friends”.") }
            return work(t("Skin ustawiony. Zobaczysz go od następnego uruchomienia gry, a z Tobą gracze z modem SlashClient.", "Skin set. You will see it from the next start of the game, and so will players with the SlashClient mod.")) {
                // the one worn so far may be from a PC: it stays on the phone, to go back to
                if ownOffline, let worn { try Skins.keep(worn, nil) }
                try await OfflineSkins.set(who.name, skin, pickedName)
                worn = skin
                picked = nil
                ownOffline = true
                app.skinChanges += 1
            }
        }
        save(t("Skin ustawiony. W grze zobaczysz go po ponownym wejściu.", "Skin set. You will see it in the game when you join again.")) { account in
            try await Skins.upload(account, skin, pickedName)
            worn = skin
            picked = nil
            app.skinChanges += 1
        }
    }

    private func save(_ done: String, _ work: @escaping (Account) async throws -> Void) {
        guard let who else { return app.signIn() }
        self.work(done) { try await work(app.signed(who)) }
    }

    /// The file of the skin goes to the player's own first, for the server forgets it.
    private func remove(_ who: Account) {
        work(t("Skin usunięty z konta. Plik zostaje w „Twoje skiny”.", "The skin is removed from the account. The file stays in “Your skins”.")) {
            guard let mine = try await OfflineSkins.skin(who.name) else { return ownOffline = false }
            try Skins.keep(mine, nil)
            try await OfflineSkins.remove(who.name)
            ownOffline = false
            app.skinChanges += 1
            worn = try await Skins.current(who)
        }
    }

    private func work(_ done: String, _ what: @escaping () async throws -> Void) {
        busy = true
        Task {
            do {
                try await what()
                said = done
            } catch { said = error.localizedDescription }
            busy = false
            kept = Skins.kept()
        }
    }

    private func change(_ work: () throws -> Void) {
        do { try work() } catch { said = error.localizedDescription }
        kept = Skins.kept()
    }
}
