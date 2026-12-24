import SwiftUI
import UniformTypeIdentifiers

@main
struct SlashClientApp: App {
    var body: some Scene {
        WindowGroup { Home().preferredColorScheme(.dark).tint(Color(red: 0.23, green: 0.51, blue: 0.96)) }
    }
}

struct Home: View {
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var account = Keychain.load()
    @State private var code: DeviceCode?
    @State private var versions: [String] = []
    @State private var profile = Profiles.current()
    @State private var progress: Double?
    @State private var ready = false
    @State private var debugged = Phone.debugged
    @State private var memory = Phone.memory
    @State private var testing = false
    @State private var starting = false
    @AppStorage("testResult") private var testResult = ""
    @State private var problem: String?
    @State private var jitProblem: String?
    @State private var again: (() async -> Void)?
    @State private var paired = Pairing.saved != nil
    @State private var picking = false
    @State private var ended: String?
    @State private var played = PlayTime.sums()
    @AppStorage("look") private var look = 100.0
    @AppStorage("memory") private var forGame = 2048.0
    @AppStorage("vibration") private var vibration = true
    @AppStorage("heat") private var heat = true

    var body: some View {
        NavigationStack {
            Form {
                accountSection
                gameSection
                controlsSection
                timeSection
                phoneSection
            }
            .navigationTitle("SlashClient")
            .alert(t("Nie udało się", "It did not work"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {} message: { Text(problem ?? "") }
            .alert(t("Dlaczego gra się zamknęła", "Why the game closed"), isPresented: Binding(get: { ended != nil }, set: { if !$0 { ended = nil } })) {} message: { Text(ended ?? "") }
            .alert(t("JIT się nie włączył", "JIT did not turn on"), isPresented: Binding(get: { jitProblem != nil }, set: { if !$0 { jitProblem = nil } })) {
                Button(t("Użyj StikDebug", "Use StikDebug")) {
                    Phone.useStikDebug = true
                    let what = again
                    Task { await what?() }
                }
                Button("OK", role: .cancel) {}
            } message: { Text(jitProblem ?? "") }
        }
        .task {
            if Phone.testRunning {
                Phone.testRunning = false
                testResult = t("nie działa: iOS zamknął aplikację", "does not work: iOS closed the app")
            }
            ended = await Game.lastEnd()
            await attempt { versions = try await Core.shared.call("versions") }
            #if targetEnvironment(simulator)
            // the build on GitHub has no fingers and no account: `simctl launch … -play YES`
            if UserDefaults.standard.bool(forKey: "play") { await play() }
            #endif
        }
        // ends by itself when the player cancels, or when the account is here
        .task(id: code?.device) {
            guard let code else { return }
            await attempt {
                while true {
                    try await Task.sleep(for: .seconds(code.interval))
                    let answer: Poll = try await Core.shared.call("poll", code.device)
                    try Task.checkCancellation()
                    if let found = answer.account {
                        try Keychain.save(found)
                        account = found
                        break
                    }
                }
            }
            if !Task.isCancelled { self.code = nil }
        }
        .onChange(of: profile, initial: true) { ready = Install(profile: profile).ready }
        .onChange(of: phase) { debugged = Phone.debugged; memory = Phone.memory }
    }

    private var accountSection: some View {
        Section(t("Konto Minecraft", "Minecraft account")) {
            if let account {
                LabeledContent(account.name) {
                    Button(t("Wyloguj", "Sign out"), role: .destructive) { Keychain.remove(); self.account = nil }
                }
            } else if let code {
                LabeledContent(t("Kod", "Code")) { Text(code.user).font(.title2.monospaced()).textSelection(.enabled) }
                Button(t("Skopiuj kod i otwórz stronę Microsoft", "Copy the code and open Microsoft's page")) {
                    UIPasteboard.general.string = code.user
                    if let page = URL(string: code.page) { openURL(page) }
                }
                Button(t("Anuluj", "Cancel"), role: .cancel) { self.code = nil }
            } else {
                Button(t("Zaloguj przez Microsoft", "Sign in with Microsoft")) { Task { await attempt { code = try await Core.shared.call("startCode") } } }
            }
        }
    }

    private var gameSection: some View {
        Section {
            NavigationLink { ProfilesPage(chosen: $profile, versions: versions) } label: {
                LabeledContent(t("Profil", "Profile")) { Text(profile.name == "Minecraft \(profile.version)" ? profile.name : "\(profile.name) (\(profile.version))") }
            }
            .disabled(progress != nil || versions.isEmpty)
            NavigationLink(t("Mody, paczki i shadery", "Mods, packs and shaders")) { ModsPage(profile: profile) }.disabled(progress != nil || !ready)
            if let progress {
                ProgressView(value: progress) { Text(t("Pobieranie: \(Int(progress * 100))%", "Downloading: \(Int(progress * 100))%")) }
            } else if ready {
                Label(t("Gra i mod są pobrane", "The game and the mod are here"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button(t("Pobierz grę z modem SlashClient", "Download the game with the SlashClient mod")) { Task { await install() } }.disabled(versions.isEmpty)
            }
            Button(t("Graj", "Play")) { Task { await play() } }.disabled(!ready || account == nil || starting || progress != nil)
            if starting { Text(t("Włączam JIT…", "Turning JIT on…")) }
        } header: {
            Text("Minecraft")
        } footer: {
            Text(t("Lewa strona ekranu chodzi, prawa rozgląda się. Krótkie dotknięcie stawia albo używa, przytrzymanie niszczy.", "The left side of the screen walks, the right side looks around. A short tap places or uses, holding breaks."))
        }
    }

    private var controlsSection: some View {
        Section {
            Button(t("Układ i wygląd przycisków", "Button layout and look")) { ButtonEditor.open() }
            VStack(alignment: .leading) {
                Text(t("Czułość rozglądania: \(Int(look))%", "Look sensitivity: \(Int(look))%"))
                Slider(value: $look, in: 20...300, step: 10) { Text(t("Czułość rozglądania", "Look sensitivity")) }
            }
            // more than half of what iOS allows would leave too little for the picture and for Java itself
            Stepper(t("Pamięć dla gry: \(Int(forGame)) MB", "Memory for the game: \(Int(forGame)) MB"), value: $forGame, in: 1024...max(2048, Double(memory / 2 / 512 * 512)), step: 512)
            Toggle(t("Wibracje przycisków", "Button vibration"), isOn: $vibration)
            Toggle(t("Nagrzanie telefonu w rogu gry", "Phone heat in the game's corner"), isOn: $heat)
        } header: {
            Text(t("Sterowanie i gra", "Controls and game"))
        }
    }

    private var timeSection: some View {
        Section(t("Czas gry", "Play time")) {
            LabeledContent(t("Dzisiaj", "Today"), value: PlayTime.text(played.today))
            LabeledContent(t("Ostatnie 7 dni", "Last 7 days"), value: PlayTime.text(played.week))
            LabeledContent(t("Razem na tym telefonie", "In all on this phone"), value: PlayTime.text(played.all))
            LabeledContent(t("Dni z rzędu", "Days in a row"), value: "\(played.streak)")
        }
    }

    private var phoneSection: some View {
        Section {
            LabeledContent("iOS", value: UIDevice.current.systemVersion)
            LabeledContent(t("Plik parowania", "Pairing file"), value: paired ? t("jest", "ready") : t("brak", "missing"))
            Button(paired ? t("Zmień plik parowania", "Change the pairing file") : t("Wybierz plik parowania", "Pick the pairing file")) { picking = true }
                .fileImporter(isPresented: $picking, allowedContentTypes: [.data]) { result in
                    do { try Pairing.take(result.get()) } catch { problem = error.localizedDescription }
                    paired = Pairing.saved != nil
                    Phone.useStikDebug = false
                }
            LabeledContent("JIT", value: debugged ? t("włączony", "on") : t("wyłączony", "off"))
            Button(t("Sprawdź JIT", "Test JIT")) { Task { await test(Phone.testJIT) } }.disabled(testing)
            Button(t("Sprawdź Javę", "Test Java")) { Task { await test(Phone.testJava) } }.disabled(testing)
            if testing { Text(t("Włączam JIT…", "Turning JIT on…")) }
            if !testResult.isEmpty { LabeledContent(t("Wynik", "Result"), value: testResult).textSelection(.enabled) }
            LabeledContent(t("Pamięć, którą daje iOS", "Memory iOS allows"), value: "\(memory) MB")
        } header: {
            Text(t("Ten telefon", "This phone"))
        } footer: {
            Text(t("Bez JIT Java jest dziesiątki razy za wolna. „Graj” włącza go samo, gdy jest plik parowania i włączony VPN. Pliku parowania nikomu nie wysyłaj.", "Without JIT Java is tens of times too slow. “Play” turns it on by itself when there is a pairing file and the VPN is on. Never send the pairing file to anyone."))
        }
    }

    private func test(_ what: @escaping () async throws -> String) async {
        testing = true
        testResult = ""
        again = { await test(what) }
        await attempt { testResult = try await what() }
        testing = false
        debugged = Phone.debugged
    }

    private func play() async {
        starting = true
        again = { await play() }
        await attempt {
            if let saved = account {
                let fresh: Account = try await Core.shared.call("refresh", String(decoding: JSONEncoder().encode(saved), as: UTF8.self))
                try Keychain.save(fresh)
                account = fresh
            }
            try await Game.play(Install(profile: profile), account)
        }
        starting = false
    }

    private func install() async {
        let installed = Install(profile: profile)
        progress = 0
        // the screen going dark would stop the download
        UIApplication.shared.isIdleTimerDisabled = true
        await attempt { try await installed.run { progress = $0 } }
        UIApplication.shared.isIdleTimerDisabled = false
        progress = nil
        ready = installed.ready
    }

    private func attempt(_ work: () async throws -> Void) async {
        do { try await work() } catch is CancellationError {} catch let e as JITProblem { jitProblem = e.localizedDescription } catch { problem = error.localizedDescription }
    }
}
