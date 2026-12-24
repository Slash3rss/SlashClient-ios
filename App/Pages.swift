import SwiftUI
import UniformTypeIdentifiers

struct AccountsPage: View {
    @Environment(Launcher.self) private var app
    @State private var leaving: Account?

    var body: some View {
        Page(title: t("Konta", "Accounts")) {
            if app.accounts.all.isEmpty { Note(t("Nie dodano jeszcze żadnego konta.", "No account has been added yet.")) }
            ForEach(app.accounts.all, id: \.uuid) { account in
                let on = account.uuid == app.account?.uuid
                Card(edge: on ? app.look.accent.opacity(0.5) : .glassEdge) {
                    HStack(spacing: 12) {
                        Head(account: account, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(account.name).font(.outfit(16, bold: true))
                            Text(account.uuid).font(.outfit(11)).foregroundStyle(Color.muted).lineLimit(1).truncationMode(.middle)
                        }
                        Spacer(minLength: 0)
                        Text(account.offline ? "Offline" : "Microsoft").font(.outfit(12, bold: true)).foregroundStyle(account.offline ? Color.muted : .white).padding(.horizontal, 10).padding(.vertical, 4)
                            .background(LinearGradient(colors: account.offline ? [.well, .well] : app.look.button, startPoint: .topLeading, endPoint: .bottomTrailing), in: .capsule)
                    }
                    HStack {
                        if on { Text(t("✓ W użyciu", "✓ In use")).font(.outfit(14, bold: true)).foregroundStyle(Color.good) } else { Small(t("Użyj", "Use")) { app.choose(account) } }
                        Spacer()
                        Small(t("Usuń", "Remove"), .bad) { leaving = account }
                    }
                }
            }
            SignIn()
            OfflineAccount()
        }
        .alert(t("Usunąć konto \(leaving?.name ?? "") z telefonu?", "Remove \(leaving?.name ?? "") from the phone?"), isPresented: Binding($leaving), presenting: leaving) { a in
            Button(t("Usuń z telefonu", "Remove"), role: .destructive) { app.signOut(a) }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { a in Text(a.offline ? t("Światy i ustawienia zostają. To konto dodasz znów, wpisując ten sam nick.", "Worlds and settings stay. Type the same nick to add this account again.") : t("Światy i ustawienia zostają. Żeby znów grać na tym koncie, trzeba się będzie zalogować.", "Worlds and settings stay. To play on this account again you will have to sign in.")) }
    }
}

/// Someone who plays with only a nick.
struct OfflineAccount: View {
    @Environment(Launcher.self) private var app
    @State private var nick = ""
    var body: some View {
        Card {
            Heading(sign: Sign.offline, title: t("Konto offline", "Offline account"))
            Note(t("Tylko nick. Działa w trybie jednego gracza i na serwerach offline.", "Only a nick. Works in singleplayer and on offline servers."))
            Field(name: "Nick", text: $nick)
            Primary(t("Dodaj", "Add")) {
                app.talk(t("Dodano konto offline.", "The offline account was added.")) {
                    try app.addOffline(nick)
                    nick = ""
                }
            }
        }
    }
}

/// Signing in with Microsoft, or the code to type on its page.
struct SignIn: View {
    @Environment(Launcher.self) private var app
    @Environment(\.openURL) private var openURL
    var body: some View {
        if let code = app.code {
            Card {
                Heading(sign: Sign.key, title: t("Zaloguj się", "Sign in"))
                Text(code.user).font(.outfit(32, bold: true)).foregroundStyle(Color.gold).textSelection(.enabled)
                Note(t("Skopiujemy kod i otworzymy stronę Microsoftu. Wklej kod, zaloguj się i wróć tutaj.", "We will copy the code and open Microsoft's page. Paste the code, sign in and come back here."))
                Primary(t("Skopiuj i otwórz", "Copy and open")) {
                    UIPasteboard.general.string = code.user
                    if let page = URL(string: code.page) { openURL(page) }
                }
                Small(t("Anuluj", "Cancel"), .muted) { app.cancelSignIn() }
            }
        } else {
            Card {
                Heading(sign: Sign.microsoft, title: t("Konto Microsoft", "Microsoft account"))
                Note(app.account == nil ? t("Oficjalne logowanie. Potrzebne jest konto, na którym masz Minecrafta.", "The official sign-in. You need the account that owns Minecraft.") : t("Możesz mieć kilka kont i przełączać się między nimi.", "You can have a few accounts and switch between them."))
                Primary(t("Zaloguj przez Microsoft", "Sign in with Microsoft")) { app.signIn() }
            }
        }
    }
}

struct TextSizeChoice: View {
    @AppStorage("textSize") private var text = ""
    var body: some View {
        Card {
            Heading(sign: Sign.search, title: t("Wielkość interfejsu", "Interface size"))
            Note(t("Napisy i przyciski w launcherze. Gry nie zmienia.", "Text and buttons in the launcher. The game stays as it is."))
            Chips(options: [("", t("Jak w telefonie", "As on the phone")), ("small", t("Mała", "Small")), ("large", t("Duża", "Large")), ("larger", t("Bardzo duża", "Very large"))], chosen: text) { text = $0 }
        }
    }
}

struct SettingsPage: View {
    @Environment(Launcher.self) private var app
    @AppStorage("look") private var turn = 100.0
    @AppStorage("memory") private var forGame = 2048.0
    @AppStorage("vibration") private var vibration = true
    @AppStorage("heat") private var heat = true
    @AppStorage("resolution") private var resolution = 1.0
    @AppStorage(Limit.key) private var downloads = 0.0
    @AppStorage(Notices.Kind.chat.rawValue) private var notes = true
    @State private var fps = 60

    var body: some View {
        Page(title: t("Ustawienia", "Settings")) {
            Item(sign: Sign.controls, title: t("Sterowanie", "Controls"), note: t("Położenie, wygląd i działanie przycisków w grze", "Where the buttons in the game are, how they look and what they do")) { ButtonEditor.open() }
            Item(sign: Sign.phone, title: t("Telefon i JIT", "Phone and JIT"), note: t("Plik parowania i sprawdzenie JIT", "The pairing file and a test of JIT")) { app.screen = .phone }
            Note(t("Zmiany działają od następnego uruchomienia gry.", "Changes work from the next start of the game."))
            Card {
                Heading(sign: Sign.fps, title: t("Limit FPS", "FPS limit"))
                Note(t("Niższy limit to chłodniejszy telefon i dłuższa bateria.", "A lower limit keeps the phone cooler and the battery longer."))
                Chips(options: limits, chosen: fps) { n in
                    app.talk {
                        try Settings.setFps(n, Install(profile: app.profile).options)
                        fps = n
                    }
                }
            }
            if Settings.resolutions.count > 1 {
                Card {
                    Heading(sign: Sign.resolution, title: t("Rozdzielczość gry", "Game resolution"))
                    Note(t("Mniejsza daje więcej FPS na słabszym telefonie.", "A lower one gives more FPS on a slower phone."))
                    Chips(options: Settings.resolutions.map { ($0, "\(Int(($0 * 100).rounded()))%") }, chosen: resolution) { resolution = $0 }
                }
            }
            Card {
                Heading(sign: Sign.heat, title: t("Temperatura w grze", "Temperature in the game"))
                Switch(title: t("Pokazuj w rogu ekranu", "Show in the corner of the screen"), on: $heat)
                // iOS says no degrees
                TimelineView(.periodic(from: .now, by: 5)) { _ in Note(t("Teraz: ", "Now: ") + ProcessInfo.processInfo.thermalState.label.text) }
            }
            Item(sign: Sign.benchmark, title: "Benchmark", note: t("Ile FPS wyciąga ten telefon", "How many FPS this phone reaches")) { app.screen = .benchmark }
            Card {
                Heading(sign: Sign.memory, title: t("Pamięć dla gry", "Memory for the game"))
                Note(t("Zbyt duża sprawi, że iOS zamknie grę. Ten telefon daje aplikacji \(app.memory) MB.", "Too much makes iOS close the game. This phone gives the app \(app.memory) MB."))
                Chips(options: sizes.map { ($0, $0 % 1024 == 0 ? "\($0 / 1024) GB" : "\($0) MB") }, chosen: Int(forGame)) { forGame = Double($0) }
            }
            Card {
                Heading(sign: Sign.look, title: t("Czułość rozglądania: \(Int(turn))%", "Look sensitivity: \(Int(turn))%"))
                Slider(value: $turn, in: 30...250, step: 5) { Text(t("Czułość rozglądania", "Look sensitivity")) }.tint(app.look.accent)
                Switch(title: t("Wibracja przycisków", "Button vibration"), on: $vibration)
            }
            LookCard()
            Card {
                Heading(sign: Sign.language, title: t("Język launchera", "Launcher language"))
                Note(t("Język gry zmienisz w opcjach Minecrafta.", "The game's language is in Minecraft's own options."))
                Chips(options: [("", t("Jak w telefonie", "As on the phone")), ("pl", "Polski"), ("en", "English")], chosen: app.language) { app.language = $0 }
            }
            TextSizeChoice()
            Card {
                Switch(title: t("Powiadomienia o wiadomościach i zaproszeniach", "Notifications about messages and invitations"), on: $notes)
                Note(t("Przychodzą, gdy launcher albo gra jest włączona: iPhone usypia aplikację w tle.", "They come while the launcher or the game is open: the iPhone puts an app in the background to sleep."))
            }
            if Social.shared.bugs == "site" { Item(sign: Sign.bug, title: t("Zgłoś błąd", "Report a bug"), note: t("Opisz, co nie działa, i zobacz odpowiedzi", "Say what does not work and see the answers")) { app.screen = .bugs } } else { BugReport() }
            Card {
                Heading(sign: Sign.download, title: t("Limit prędkości pobierania", "Download speed limit"))
                Note(t("Żeby pobieranie gry i modów nie zajmowało całego internetu w domu. Działa od następnego pliku.", "So that downloading the game and mods does not take all the internet at home. Works from the next file."))
                Chips(options: Limit.options.map { ($0, $0 == 0 ? t("Bez limitu", "No limit") : $0.formatted() + " MB/s") }, chosen: downloads) { downloads = $0 }
            }
            Item(sign: Sign.storage, title: t("Miejsce w telefonie", "Space on the phone"), note: t("Ile zajmują gra, światy i mody", "What the game, worlds and mods take")) { app.screen = .storage }
            Item(sign: Sign.guide, title: t("Kreator", "Guide"), note: t("Język, konto, profil i wygoda krok po kroku", "Language, account, profile and comfort step by step")) { app.screen = .wizard }
            Item(sign: Sign.licences, title: t("Licencje", "Licences"), note: t("Otwarte oprogramowanie, z którego korzystamy", "Open source software we use")) { app.screen = .licences }
        }
        .onAppear { fps = Settings.fps(Install(profile: app.profile).options) }
        // before the session starts nobody asked the server for this yet
        .task { try? await Social.shared.loadFeatures() }
    }

    private var limits: [(Int, String)] {
        let screen = UIScreen.main.maximumFramesPerSecond
        return [30, 60, 90, 120].filter { $0 <= max(60, screen) }.map { ($0, "\($0)") } + [(260, t("Bez limitu", "No limit"))]
    }

    // more than half of what iOS allows would leave too little for the picture and for Java itself
    private var sizes: [Int] { Set([1024, 1536, 2048, 3072, 4096].filter { $0 <= max(2048, app.memory / 2) } + [Int(forGame)]).sorted() }
}

struct Line: View {
    let what: String, value: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(what).foregroundStyle(Color.muted)
            Spacer(minLength: 0)
            Text(value).font(.outfit(15, bold: true)).multilineTextAlignment(.trailing).textSelection(.enabled)
        }
        .accessibilityElement(children: .combine)
    }
}

struct PairingCard: View {
    @Environment(Launcher.self) private var app
    @State private var picking = false
    var body: some View {
        Card {
            Heading(sign: Sign.key, title: t("Plik parowania", "Pairing file"))
            Note(t("Bez JIT Java jest dziesiątki razy za wolna. GRAJ włącza go samo, gdy jest plik parowania i włączony VPN. Pliku parowania nikomu nie wysyłaj.", "Without JIT Java is tens of times too slow. PLAY turns it on by itself when there is a pairing file and the VPN is on. Never send the pairing file to anyone."))
            Line(what: t("Plik", "File"), value: app.paired ? t("jest", "ready") : t("brak", "missing"))
            Primary(app.paired ? t("Zmień plik", "Change the file") : t("Wybierz plik", "Pick the file")) { picking = true }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { app.takePairing($0) }
    }
}

struct PhonePage: View {
    @Environment(Launcher.self) private var app

    var body: some View {
        Page(title: t("Telefon i JIT", "Phone and JIT")) {
            PairingCard()
            Card {
                Heading(sign: Sign.phone, title: t("Ten telefon", "This phone"))
                Line(what: "iOS", value: UIDevice.current.systemVersion)
                Line(what: "JIT", value: app.debugged ? t("włączony", "on") : t("wyłączony", "off"))
                Line(what: t("Pamięć, którą daje iOS", "Memory iOS allows"), value: "\(app.memory) MB")
                HStack(spacing: 8) {
                    Small(t("Sprawdź JIT", "Test JIT")) { Task { await app.test(Phone.testJIT) } }
                    Small(t("Sprawdź Javę", "Test Java")) { Task { await app.test(Phone.testJava) } }
                }
                .disabled(app.testing || app.starting)
                if app.testing { Note(t("Włączam JIT…", "Turning JIT on…"), app.look.light) }
                if !app.testResult.isEmpty { Line(what: t("Wynik", "Result"), value: app.testResult) }
            }
        }
    }
}

struct StatsPage: View {
    @Environment(Launcher.self) private var app
    @State private var sums = PlayTime.sums()
    @State private var days = PlayTime.last(14)
    @State private var profiles = PlayTime.byProfile()

    var body: some View {
        Page(title: t("Statystyki", "Statistics")) {
            if profiles.isEmpty { Note(t("Jeszcze nic tu nie ma. Czas gry liczy się sam, bez konta SlashClient, i zostaje w telefonie.", "Nothing here yet. Play time is counted by itself, without a SlashClient account, and stays on the phone.")) } else { times }
        }
    }

    @ViewBuilder private var times: some View {
            let names = Dictionary(Profiles.all().map { ($0.key, $0.name) }) { a, _ in a }
            Card {
                Heading(sign: Sign.stats, title: t("Czas gry", "Play time"))
                Line(what: t("Dzisiaj", "Today"), value: PlayTime.text(sums.today))
                Line(what: t("Ostatnie 7 dni", "Last 7 days"), value: PlayTime.text(sums.week))
                Line(what: t("Razem na tym telefonie", "In all on this phone"), value: PlayTime.text(sums.all))
                Line(what: t("Dni z rzędu", "Days in a row"), value: "\(sums.streak)")
            }
            Card {
                let most = max(days.map(\.ms).max() ?? 0, 1)
                let longest = PlayTime.text(days.map(\.ms).max() ?? 0)
                Text(t("Ostatnie 14 dni", "Last 14 days")).font(.outfit(15, bold: true))
                Note(t("Najdłuższy dzień: \(longest)", "Longest day: \(longest)"))
                HStack(alignment: .bottom, spacing: 4) {
                    ForEach(days, id: \.day) { d in
                        VStack(spacing: 6) {
                            UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill(d.ms == 0 ? Color.glassEdge : app.look.accent).frame(height: max(2, 110 * Double(d.ms) / Double(most)))
                            Text(d.day.suffix(2)).font(.outfit(11)).foregroundStyle(Color.muted)
                        }
                        .frame(maxWidth: .infinity).accessibilityElement().accessibilityLabel("\(d.day): \(PlayTime.text(d.ms))")
                    }
                }
                .frame(height: 135, alignment: .bottom)
            }
            Card {
                Heading(sign: Sign.profiles, title: t("Profile", "Profiles"))
                ForEach(profiles, id: \.key) { one in Line(what: names[one.key] ?? one.played.name, value: PlayTime.text(one.played.ms) + t(" · gier: \(one.played.games)", " · games: \(one.played.games)")) }
            }
            LastSessions()
    }
}

/// A report of what went wrong: written on the website, with the game's log and the phone's details added here.
enum Bugs {
    /// The last game's words without session tokens, which must not leave the phone with a shared log.
    static func log() -> String {
        clean(String(decoding: ((try? Data(contentsOf: .documentsDirectory.appending(path: "java.log"), options: .mappedIfSafe)) ?? Data()).suffix(900_000), as: UTF8.self))
    }

    static func clean(_ log: String) -> String {
        log.replacingOccurrences(of: #"eyJ[\w-]+\.[\w.-]+"#, with: "[token]", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)(accessToken["'=:, ]+)[^\s,"']+"#, with: "$1[token]", options: .regularExpression)
            .replacingOccurrences(of: #"(slashclient\.bridgeKey=)[^\s,"']+"#, with: "$1[token]", options: .regularExpression)
    }

    /// Leaves the log and the details on the server and gives the website's address, where the player writes the rest.
    @MainActor static func start(_ p: Profile) async throws -> URL {
        let s = Social.shared, log = log(), version = "iOS " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
        let id = log.isEmpty ? "" : try await s.sendLog(log)
        let screen = UIScreen.main.nativeBounds.size
        let mods = Mods.list(p, .mods).filter(\.on).prefix(400).map { "\($0.name) \($0.version)".trimmingCharacters(in: .whitespaces) }
        let details: Json = [
            "launcher": version, "game": p.version, "loader": p.loaderName, "java": "25", "memory": "\(Weak.memory(p, Settings.memory)) MB", "os": "iOS \(UIDevice.current.systemVersion), \(model)", "cpu": "Apple", "gpu": "Apple",
            "ram": "\(Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded(.up))) GB", "screen": "\(Int(screen.height))×\(Int(screen.width))", "mods": Array(mods),
        ]
        // an older server, or one taking no reports: the page opens with the log alone
        let draft = (try? await s.call("POST", "/v1/bugs/drafts", ["logId": id, "details": details], auth: false))?.text("id") ?? ""
        var page = URLComponents(string: s.server + "/zgloszenia")!
        page.queryItems = [("nowe", "1"), ("wersja", version), ("log", id), ("szkic", draft)].filter { !$0.1.isEmpty }.map { URLQueryItem(name: $0.0, value: $0.1) }
        return page.url!
    }

    /// Like "iPhone18,3".
    static var model: String {
        var about = utsname()
        uname(&about)
        return withUnsafeBytes(of: about.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}

struct BugReport: View {
    @Environment(Launcher.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var asking = false
    @State private var busy = false
    var body: some View {
        Item(sign: Sign.bug, title: busy ? t("Przygotowuję…", "Preparing…") : t("Zgłoś błąd", "Report a bug"), note: t("Z logiem gry, na stronie SlashClient", "With the game's log, on SlashClient's website")) { asking = true }.disabled(busy)
            .alert(t("Zgłosić błąd?", "Report a bug?"), isPresented: $asking) {
                Button(t("Dalej na stronie", "Go on to the website")) {
                    busy = true
                    Task {
                        do { openURL(try await Bugs.start(app.profile)) } catch { app.message = error.localizedDescription }
                        busy = false
                    }
                }
                Button(t("Anuluj", "Cancel"), role: .cancel) {}
            } message: { Text(t("Na serwer SlashClient trafi log ostatniej gry (są w nim nick, adresy serwerów i czat), lista modów oraz model telefonu. Potem otworzy się strona, na której opiszesz problem.", "The last game's log (it holds the nick, servers' addresses and the chat), the list of mods and the phone's model go to SlashClient's server. Then a website opens, where you describe the problem.")) }
    }
}

/// The log of the last game, without sign-in data.
struct ConsolePage: View {
    @Environment(Launcher.self) private var app
    @State private var lines: [String]?
    @State private var query = ""

    var body: some View {
        let asked = query.trimmingCharacters(in: .whitespaces), all = lines ?? []
        let shown = asked.isEmpty ? all : all.filter { $0.localizedCaseInsensitiveContains(asked) }
        VStack(alignment: .leading, spacing: 12) {
            PageHead(title: t("Konsola", "Console"))
            if let cause = app.cause {
                Card {
                    Text(t("Dlaczego gra się zamknęła", "Why the game closed")).font(.outfit(15, bold: true))
                    Note(cause)
                }
            }
            HStack(spacing: 4) {
                Field(name: t("Szukaj w logu", "Search the log"), text: $query)
                Tool(sign: Sign.refresh, name: t("Wczytaj ponownie", "Load again")) { Task { await read() } }
                if !all.isEmpty { ShareLink(item: Bugs.log(), preview: SharePreview("java.log")) { Icon(sign: Sign.share, color: app.look.light).frame(width: 44, height: 44) }.accessibilityLabel(t("Udostępnij log", "Share the log")) }
            }
            Note(lines == nil ? t("Wczytuję…", "Loading…") : all.isEmpty ? t("Log pojawi się po pierwszym uruchomieniu gry.", "The log will be here after the first start of the game.")
                : asked.isEmpty ? t("Linie: \(shown.count). Bez danych logowania.", "Lines: \(shown.count). Without sign-in data.") : t("Znalezione linie: \(shown.count)", "Lines found: \(shown.count)"))
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.caption2.monospaced()).foregroundStyle(line.contains("ERROR") || line.contains("Exception") ? Color.bad : Color.muted).textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // the newest lines are at the end; a new search starts there too
            .defaultScrollAnchor(.bottom).id("\(asked) \(all.count)").scrollDismissesKeyboard(.immediately)
        }
        .frame(maxWidth: 720).padding(.horizontal, 16).padding(.top, 24).frame(maxWidth: .infinity)
        .task { await read() }
    }

    /// Only its end, where the trouble is: a mod can write hundreds of thousands of lines.
    private func read() async {
        lines = await Task.detached { Bugs.log().split(separator: "\n").suffix(5000).map(String.init) }.value
    }
}
