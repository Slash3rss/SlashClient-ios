import SwiftUI
import UniformTypeIdentifiers

struct AccountsPage: View {
    @Environment(Launcher.self) private var app
    @Environment(\.openURL) private var openURL
    @State private var leaving: Account?

    var body: some View {
        Page(title: t("Konta", "Accounts")) {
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
                    }
                    HStack {
                        if on { Text(t("✓ W użyciu", "✓ In use")).font(.outfit(14, bold: true)).foregroundStyle(Color.good) } else { Small(t("Użyj", "Use")) { app.choose(account) } }
                        Spacer()
                        Small(t("Usuń", "Remove"), .bad) { leaving = account }
                    }
                }
            }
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
                    Heading(sign: Sign.user, title: t("Konto Microsoft", "Microsoft account"))
                    Note(app.account == nil ? t("Oficjalne logowanie. Potrzebne jest konto, na którym masz Minecrafta.", "The official sign-in. You need the account that owns Minecraft.") : t("Możesz mieć kilka kont i przełączać się między nimi.", "You can have a few accounts and switch between them."))
                    Primary(t("Zaloguj przez Microsoft", "Sign in with Microsoft")) { app.signIn() }
                }
            }
        }
        .alert(t("Usunąć konto z telefonu?", "Remove the account from the phone?"), isPresented: Binding($leaving), presenting: leaving) { a in
            Button(t("Usuń z telefonu", "Remove"), role: .destructive) { app.signOut(a) }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { _ in Text(t("Światy i ustawienia zostają. Żeby znów grać na tym koncie, trzeba się będzie zalogować.", "Worlds and settings stay. To play on this account again you will have to sign in.")) }
    }
}

struct SettingsPage: View {
    @Environment(Launcher.self) private var app
    @AppStorage("look") private var turn = 100.0
    @AppStorage("memory") private var forGame = 2048.0
    @AppStorage("vibration") private var vibration = true
    @AppStorage("heat") private var heat = true

    var body: some View {
        @Bindable var app = app
        Page(title: t("Ustawienia", "Settings")) {
            Item(sign: Sign.controls, title: t("Sterowanie", "Controls"), note: t("Położenie, wygląd i działanie przycisków w grze", "Where the buttons in the game are, how they look and what they do")) { ButtonEditor.open() }
            Note(t("Zmiany działają od następnego uruchomienia gry.", "Changes work from the next start of the game."))
            Card {
                Heading(sign: Sign.fps, title: t("Nagrzanie telefonu", "Phone heat"))
                Switch(title: t("Pokazuj w rogu gry", "Show in the game's corner"), on: $heat)
            }
            Card {
                Heading(sign: Sign.memory, title: t("Pamięć dla gry", "Memory for the game"))
                Note(t("Zbyt duża sprawi, że iOS zamknie grę. Ten telefon daje aplikacji \(app.memory) MB.", "Too much makes iOS close the game. This phone gives the app \(app.memory) MB."))
                Chips(options: sizes.map { ($0, $0 % 1024 == 0 ? "\($0 / 1024) GB" : "\($0) MB") }, chosen: Int(forGame)) { forGame = Double($0) }
            }
            Card {
                Heading(sign: Sign.look, title: t("Czułość rozglądania: \(Int(turn))%", "Look sensitivity: \(Int(turn))%"))
                Slider(value: $turn, in: 20...300, step: 10) { Text(t("Czułość rozglądania", "Look sensitivity")) }.tint(app.look.accent)
                Switch(title: t("Wibracje przycisków", "Button vibration"), on: $vibration)
            }
            Card {
                Heading(sign: Sign.palette, title: t("Wygląd", "Look"))
                Switch(title: t("Wygląd sezonowy, np. na święta", "Seasonal look, like at Christmas"), on: $app.seasonal)
                Switch(title: t("Ogranicz animacje", "Fewer animations"), on: $app.calm)
            }
            Item(sign: Sign.licences, title: t("Licencje", "Licences"), note: t("Programy innych autorów w tej aplikacji", "Other authors' programs in this app")) { app.screen = .licences }
        }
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

struct PhonePage: View {
    @Environment(Launcher.self) private var app
    @State private var picking = false

    var body: some View {
        Page(title: t("Telefon i JIT", "Phone and JIT")) {
            Card {
                Heading(sign: Sign.key, title: t("Plik parowania", "Pairing file"))
                Note(t("Bez JIT Java jest dziesiątki razy za wolna. GRAJ włącza go samo, gdy jest plik parowania i włączony VPN. Pliku parowania nikomu nie wysyłaj.", "Without JIT Java is tens of times too slow. PLAY turns it on by itself when there is a pairing file and the VPN is on. Never send the pairing file to anyone."))
                Line(what: t("Plik", "File"), value: app.paired ? t("jest", "ready") : t("brak", "missing"))
                Primary(app.paired ? t("Zmień plik", "Change the file") : t("Wybierz plik", "Pick the file")) { picking = true }
            }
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
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { app.takePairing($0) }
    }
}

struct StatsPage: View {
    @Environment(Launcher.self) private var app
    @State private var sums = PlayTime.sums()
    @State private var days = PlayTime.last(14)

    var body: some View {
        Page(title: t("Statystyki", "Statistics")) {
            Card {
                Heading(sign: Sign.stats, title: t("Czas gry", "Play time"))
                Line(what: t("Dzisiaj", "Today"), value: PlayTime.text(sums.today))
                Line(what: t("Ostatnie 7 dni", "Last 7 days"), value: PlayTime.text(sums.week))
                Line(what: t("Razem na tym telefonie", "In all on this phone"), value: PlayTime.text(sums.all))
                Line(what: t("Dni z rzędu", "Days in a row"), value: "\(sums.streak)")
            }
            Card {
                let most = max(days.map(\.ms).max() ?? 0, 1)
                Text(t("Ostatnie 14 dni", "Last 14 days")).font(.outfit(15, bold: true))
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
        }
    }
}

/// What the game last said.
struct ConsolePage: View {
    @State private var lines: [String] = []
    @State private var query = ""
    private static let file = URL.documentsDirectory.appending(path: "java.log")

    var body: some View {
        let asked = query.trimmingCharacters(in: .whitespaces)
        let shown = asked.isEmpty ? lines : lines.filter { $0.localizedCaseInsensitiveContains(asked) }
        Page(title: t("Konsola", "Console")) {
            HStack(spacing: 4) {
                Field(name: t("Szukaj w logu", "Search the log"), text: $query)
                Tool(sign: Sign.undo, name: t("Wczytaj ponownie", "Load again")) { read() }
                if !lines.isEmpty { ShareLink(item: Self.file) { Icon(sign: Sign.share, color: .muted).frame(width: 44, height: 44) }.accessibilityLabel(t("Udostępnij log", "Share the log")) }
            }
            if shown.isEmpty { Note(lines.isEmpty ? t("Log pojawi się po uruchomieniu gry.", "The log appears after the game was started.") : t("Nic nie pasuje.", "Nothing matches.")) } else {
                Note(t("Najnowsze na górze.", "The newest first."))
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { _, line in
                        Text(line).font(.caption2.monospaced()).foregroundStyle(line.contains("ERROR") || line.contains("Exception") ? Color.bad : Color.muted).textSelection(.enabled)
                    }
                }
            }
        }
        .onAppear { read() }
    }

    /// Only its end, where the trouble is: a mod can write hundreds of thousands of lines.
    private func read() {
        let text = String(decoding: ((try? Data(contentsOf: Self.file, options: .mappedIfSafe)) ?? Data()).suffix(1 << 20), as: UTF8.self)
        lines = text.split(separator: "\n").suffix(5000).reversed().map(String.init)
    }
}
