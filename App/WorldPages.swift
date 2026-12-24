import SwiftUI

private func day(_ at: Date) -> String { at.formatted(date: .abbreviated, time: .shortened) }

/// iOS's own sheet for a file, which can also save it to Files or Photos.
private struct Share: UIViewControllerRepresentable {
    let file: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [file], applicationActivities: nil) }
    func updateUIViewController(_ sheet: UIActivityViewController, context: Context) {}
}

private struct Packed: Identifiable { let file: URL; var id: String { file.path } }

/// Worlds of the chosen profile, and their copies.
struct WorldsPage: View {
    @Environment(Launcher.self) private var app
    @State private var worlds: [URL] = []
    @State private var backups: [Backup] = []
    @State private var busy = false
    @State private var picking = false
    @State private var shared: Packed?
    @State private var opened: Backup?
    @State private var removed: Backup?
    @State private var said: String?

    var body: some View {
        // the test is a part of our mod
        let p = app.profile, able = Install(profile: p).withHud
        Page(title: t("Światy", "Worlds")) {
            Note(t("Światy z profilu „\(p.name)”. Każdy profil ma osobne.", "Worlds of the profile “\(p.name)”. Every profile has its own."))
            Item(sign: Sign.take, title: t("Wczytaj świat z pliku ZIP", "Add a world from a ZIP file"), note: t("Nie nadpisze światów, które już masz", "Never writes over the worlds you have")) { picking = true }
            if busy { Note(t("Chwila…", "One moment…"), app.look.light) }
            if worlds.isEmpty { Note(t("Nie masz jeszcze żadnego świata.", "You have no worlds yet.")) } else {
                Card {
                    ForEach(worlds, id: \.path) { w in
                        let name = w.lastPathComponent
                        HStack(spacing: 4) {
                            Text(name).font(.outfit(15, bold: true)).lineLimit(2)
                            Spacer(minLength: 0)
                            Tool(sign: Sign.play, name: t("Graj w tym świecie: \(name)", "Play this world: \(name)"), color: app.look.light) {
                                app.screen = .home // it shows the download and the start
                                app.play(["--quickPlaySingleplayer", name])
                            }
                            if able { Tool(sign: Sign.benchmark, name: t("Benchmark w tym świecie: \(name)", "Benchmark in this world: \(name)")) { app.benchmark(name) } }
                            Tool(sign: Sign.backup, name: t("Zrób kopię w telefonie: \(name)", "Make a copy on the phone: \(name)"), color: app.look.light) {
                                work {
                                    try Worlds.backup(p, w)
                                    return t("Kopia świata „\(name)” jest gotowa.", "The copy of “\(name)” is ready.")
                                }
                            }
                            Tool(sign: Sign.export, name: t("Zapisz do pliku: \(name)", "Save to a file: \(name)")) {
                                work {
                                    let file = try Worlds.export(w)
                                    await MainActor.run { shared = Packed(file: file) }
                                    return nil
                                }
                            }
                        }
                    }
                }
            }
            if !backups.isEmpty {
                Card {
                    Heading(sign: Sign.backup, title: t("Kopie w telefonie", "Copies on the phone"))
                    Note(t("Znikną razem z aplikacją. Ważny świat zapisz też do pliku.", "They go away with the app. Save an important world to a file too."))
                    ForEach(backups) { row($0) }
                }
            }
        }
        .disabled(busy || app.starting || app.progress != nil)
        .onAppear { reload() }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.zip]) { result in
            work {
                let name = try Worlds.add(p, result.get())
                return t("Świat „\(name)” jest dodany.", "The world “\(name)” is added.")
            }
        }
        .sheet(item: $shared) { Share(file: $0.file).presentationDetents([.medium, .large]) }
        .alert(t("Usunąć kopię?", "Delete the copy?"), isPresented: Binding($removed), presenting: removed) { b in
            Button(t("Usuń", "Delete"), role: .destructive) { work { try FileManager.default.removeItem(at: b.file); return nil } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { b in Text(t("\(b.world), \(day(b.at)). Tego nie da się cofnąć.", "\(b.world), \(day(b.at)). This cannot be undone.")) }
        .alert(t("Światy", "Worlds"), isPresented: Binding($said)) {} message: { Text(said ?? "") }
    }

    @ViewBuilder private func row(_ b: Backup) -> some View {
        HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(b.world).font(.outfit(15, bold: true)).lineLimit(1)
                Text("\(day(b.at)) · \(Int64(b.size).formatted(.byteCount(style: .file)))").font(.outfit(13)).foregroundStyle(Color.muted)
            }
            Spacer(minLength: 0)
            Tool(sign: Sign.undo, name: t("Przywróć: \(b.world), \(day(b.at))", "Bring back: \(b.world), \(day(b.at))"), color: app.look.light) { opened = opened == b ? nil : b }
            Tool(sign: Sign.delete, name: t("Usuń kopię: \(b.world), \(day(b.at))", "Delete the copy: \(b.world), \(day(b.at))")) { removed = b }
        }
        if opened == b {
            Item(sign: Sign.add, title: t("Jako osobny świat", "As one more world"), note: t("Obecny zostaje bez zmian", "The present one stays as it is")) { restore(b, false) }
            if worlds.contains(where: { $0.lastPathComponent == b.world }) {
                Item(sign: Sign.undo, title: t("W miejsce obecnego", "In place of the present one"), note: t("Obecny zostanie na liście z dopiskiem „sprzed przywrócenia”", "The present one stays in the list, marked “before restoring”")) { restore(b, true) }
            }
        }
    }

    private func restore(_ b: Backup, _ instead: Bool) {
        opened = nil
        let p = app.profile
        work {
            let name = try Worlds.restore(p, b, instead: instead)
            return t("Świat „\(name)” jest przywrócony.", "The world “\(name)” is back.")
        }
    }

    private func reload() {
        worlds = Worlds.list(app.profile)
        backups = Worlds.backups(app.profile)
    }

    /// Off the main thread, for a world can be gigabytes; what it returns is said to the player.
    private func work(_ what: @escaping @Sendable () async throws -> String?) {
        busy = true
        UIApplication.shared.isIdleTimerDisabled = true
        Task {
            do { said = try await Task.detached(operation: what).value } catch { said = error.localizedDescription }
            UIApplication.shared.isIdleTimerDisabled = false
            busy = false
            reload()
        }
    }
}

/// Screenshots and clips of the profile. Only those on the screen are read, for there can be hundreds.
struct GalleryPage: View {
    @Environment(Launcher.self) private var app
    @State private var shots: [Shot] = []
    @State private var open: Shot?
    @State private var links = false

    var body: some View {
        let name = app.profile.name
        Page(title: t("Galeria", "Gallery")) {
            Note(shots.isEmpty ? t("Profil „\(name)” nie ma jeszcze zrzutów ani klipów. Zrzut zrobisz w grze przyciskiem „Zrzut ekranu” z panelu „Więcej”.", "The profile “\(name)” has no screenshots or clips yet. Make a screenshot in the game with “Screenshot” in the “More” panel.")
                : t("Zrzuty ekranu i klipy z profilu „\(name)”.", "Screenshots and clips of the profile “\(name)”."))
            if Social.shared.signedIn, Social.shared.mediaLinks { Item(sign: Sign.link, title: t("Moje linki", "My links"), note: t("Zrzuty i klipy, które udostępniasz na stronie", "Screenshots and clips you share on the website")) { links = true } }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                ForEach(shots) { s in
                    Button { open = s } label: { Thumb(shot: s) }.buttonStyle(Pressed())
                        .accessibilityLabel((s.clip ? t("Klip, ", "Clip, ") : t("Zrzut ekranu, ", "Screenshot, ")) + day(s.at))
                }
            }
        }
        .onAppear { shots = Gallery.list(app.profile) }
        .fullScreenCover(item: $open, onDismiss: { shots = Gallery.list(app.profile) }) { ShotPage(shot: $0).id($0.id) }
        .sheet(isPresented: $links) { MyLinks() }
    }

    private struct Thumb: View {
        let shot: Shot
        @State private var picture: UIImage?
        var body: some View {
            Color.well.aspectRatio(16 / 9, contentMode: .fit)
                .overlay { if let picture { Image(uiImage: picture).resizable().scaledToFill() } }
                .overlay { if shot.clip { Icon(sign: Sign.play, color: .white, size: 22) } }
                .clipShape(.rect(cornerRadius: 10)).glass(10)
                .task {
                    let shot = shot
                    picture = await Task.detached { Gallery.picture(shot, 500) }.value
                }
        }
    }
}

/// One picture as big as the screen, or a clip going round and round.
/// Which friend or group gets the picture.
private struct SendTo: View {
    @Environment(Launcher.self) private var app
    @Environment(\.dismiss) private var dismiss
    let shot: Shot, done: () -> Void
    @State private var busy = false
    @State private var problem: String?

    var body: some View {
        let social = Social.shared
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Title(text: t("Wyślij na czacie", "Send in a chat"), size: 22)
                if busy { Note(t("Wysyłam…", "Sending…"), app.look.light) }
                if let problem { Note(problem, .bad) }
                if social.friends.isEmpty, social.groups.isEmpty { Note(t("Nie masz jeszcze znajomych.", "You have no friends yet.")) }
                ForEach(social.friends.sorted { $0.lastAt > $1.lastAt }) { f in Item(sign: Sign.user, title: f.name, note: f.line) { send(f.id, false, f.name) } }
                ForEach(social.groups) { g in Item(sign: Sign.group, title: g.name, note: "") { send(g.id, true, g.name) } }
            }
            .padding(20)
        }
        .background(Color.back).font(.outfit(15)).foregroundStyle(Color.ink).preferredColorScheme(Dress.shared.scheme).disabled(busy)
    }

    private func send(_ id: String, _ group: Bool, _ name: String) {
        busy = true
        problem = nil
        Task {
            defer { busy = false }
            do {
                try await Social.shared.sendPicture(id, group, Data(contentsOf: shot.file))
                app.message = t("Zrzut wysłany: \(name).", "The screenshot is sent: \(name).")
                dismiss()
                done()
            } catch { problem = error.localizedDescription }
        }
    }
}

private struct ShotPage: View {
    @Environment(\.dismiss) private var dismiss
    let shot: Shot
    @State private var picture: UIImage?
    @State private var broken = false
    @State private var deletes = false
    @State private var cuts = false
    @State private var shares = false
    @State private var sends = false
    @State private var problem: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                Tool(sign: Sign.back, name: t("Wróć", "Back"), color: .ink) { dismiss() }
                Text(day(shot.at)).font(.outfit(13)).foregroundStyle(Color.muted)
                Spacer(minLength: 0)
                if !shot.clip, Social.shared.signedIn, Social.shared.pictures { Tool(sign: Sign.send, name: t("Wyślij na czacie", "Send in a chat"), color: .ink) { sends = true } }
                if shot.clip { Tool(sign: "\u{f0c4}", name: t("Przytnij", "Trim"), color: .ink) { cuts = true } }
                // shortcut: a clip goes out as the .avi the mod wrote, which iPhones do not play; turn it into .mp4 when players ask
                ShareLink(item: shot.file) { Icon(sign: Sign.share, color: .ink).frame(width: 44, height: 44) }.accessibilityLabel(t("Udostępnij", "Share"))
                if Social.shared.signedIn, Social.shared.mediaLinks { Tool(sign: Sign.link, name: t("Udostępnij linkiem", "Share by link"), color: .ink) { shares = true } }
                Tool(sign: Sign.delete, name: t("Usuń", "Delete"), color: .ink) { deletes = true }
            }
            ZStack {
                Color.back
                if let picture { Image(uiImage: picture).resizable().scaledToFit() }
                if broken { Note(t("Tego pliku nie da się pokazać.", "This file cannot be shown.")).fixedSize() }
            }
        }
        .padding(.horizontal, 8).background(Color.back).font(.outfit(15)).foregroundStyle(Color.ink).preferredColorScheme(Dress.shared.scheme)
        .task { await show() }
        .sheet(isPresented: $shares) { ShareByLink(shot: shot) }
        .sheet(isPresented: $sends) { SendTo(shot: shot) { dismiss() } }
        .fullScreenCover(isPresented: $cuts) { TrimClip(shot: shot) { dismiss() } }
        .alert(t("Usunąć na zawsze?", "Delete for good?"), isPresented: $deletes) {
            Button(t("Usuń", "Delete"), role: .destructive) { do { try FileManager.default.removeItem(at: shot.file); dismiss() } catch { problem = error.localizedDescription } }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { Text(shot.file.lastPathComponent) }
        .alert(t("Nie udało się", "It did not work"), isPresented: Binding($problem)) {} message: { Text(problem ?? "") }
    }

    private func show() async {
        let shot = shot
        picture = await Task.detached { Gallery.picture(shot, 2600) }.value
        broken = picture == nil
        guard shot.clip, !broken, let clip = Clip(shot.file), clip.frames.count > 1 else { return }
        while !Task.isCancelled {
            let start = Date.now
            var i = 0
            while i < clip.frames.count, !Task.isCancelled {
                let at = i
                if let next = await Task.detached(operation: { Gallery.small(clip.frame(at), 1600) }).value { picture = next }
                // a phone too slow for every frame leaves some out, so the clip keeps its speed
                i = max(i + 1, Int(-start.timeIntervalSinceNow / clip.time))
                try? await Task.sleep(for: .seconds(max(0.001, Double(i) * clip.time + start.timeIntervalSinceNow)))
            }
        }
    }
}
