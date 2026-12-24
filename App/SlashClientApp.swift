import SwiftUI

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
    @AppStorage("version") private var version = "26.3"
    @State private var progress: Double?
    @State private var ready = false
    @State private var debugged = Phone.debugged
    @State private var memory = Phone.memory
    @State private var testing = false
    @State private var starting = false
    @AppStorage("testResult") private var testResult = ""
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                accountSection
                gameSection
                phoneSection
            }
            .navigationTitle("SlashClient")
            .alert(t("Nie udało się", "It did not work"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {} message: { Text(problem ?? "") }
        }
        .task {
            if Phone.testRunning {
                Phone.testRunning = false
                testResult = t("nie działa: iOS zamknął aplikację", "does not work: iOS closed the app")
            }
            await attempt { versions = try await Core.shared.call("versions") }
            if !versions.isEmpty, !versions.contains(version) { version = versions[0] }
            #if targetEnvironment(simulator)
            // the build on GitHub has no fingers and no account: `simctl launch … -play YES`
            print("helper:", (try? await Phone.testHelper()) ?? "does not work")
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
        .onChange(of: version, initial: true) { ready = Install(version: version).ready }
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
            Picker(t("Wersja", "Version"), selection: $version) { ForEach(versions, id: \.self) { Text($0) } }.disabled(progress != nil)
            if let progress {
                ProgressView(value: progress) { Text(t("Pobieranie: \(Int(progress * 100))%", "Downloading: \(Int(progress * 100))%")) }
            } else if ready {
                Label(t("Gra i mod są pobrane", "The game and the mod are here"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button(t("Pobierz grę z modem SlashClient", "Download the game with the SlashClient mod")) { Task { await install() } }.disabled(versions.isEmpty)
            }
            Button(t("Graj", "Play")) { Task { await play() } }.disabled(!ready || account == nil || starting || progress != nil)
            if starting { Text(t("Czekam na StikDebug…", "Waiting for StikDebug…")) }
        } header: {
            Text("Minecraft")
        } footer: {
            Text(t("Lewa strona ekranu chodzi, prawa rozgląda się. Krótkie dotknięcie stawia albo używa, przytrzymanie niszczy.", "The left side of the screen walks, the right side looks around. A short tap places or uses, holding breaks."))
        }
    }

    private var phoneSection: some View {
        Section {
            LabeledContent("iOS", value: UIDevice.current.systemVersion)
            LabeledContent("JIT", value: debugged ? t("włączony", "on") : t("wyłączony", "off"))
            Button(t("Sprawdź JIT", "Test JIT")) { Task { await test(Phone.testJIT) } }.disabled(testing)
            Button(t("Sprawdź Javę", "Test Java")) { Task { await test(Phone.testJava) } }.disabled(testing)
            Button(t("Sprawdź pomocnika", "Test the helper")) { Task { await test(Phone.testHelper) } }.disabled(testing)
            if testing { Text(t("Czekam na StikDebug…", "Waiting for StikDebug…")) }
            if !testResult.isEmpty { LabeledContent(t("Wynik", "Result"), value: testResult).textSelection(.enabled) }
            LabeledContent(t("Pamięć dla gry", "Memory for the game"), value: "\(memory) MB")
        } header: {
            Text(t("Ten telefon", "This phone"))
        } footer: {
            Text(t("Bez JIT Java jest dziesiątki razy za wolna. Włącza go przed każdą grą osobna aplikacja StikDebug.", "Without JIT Java is tens of times too slow. A separate app, StikDebug, turns it on before each game."))
        }
    }

    private func test(_ what: () async throws -> String) async {
        testing = true
        testResult = ""
        await attempt { testResult = try await what() }
        testing = false
        debugged = Phone.debugged
    }

    private func play() async {
        starting = true
        await attempt {
            if let saved = account {
                let fresh: Account = try await Core.shared.call("refresh", String(decoding: JSONEncoder().encode(saved), as: UTF8.self))
                try Keychain.save(fresh)
                account = fresh
            }
            try await Game.play(Install(version: version), account)
        }
        starting = false
    }

    private func install() async {
        let installed = Install(version: version)
        progress = 0
        // the screen going dark would stop the download
        UIApplication.shared.isIdleTimerDisabled = true
        await attempt { try await installed.run { progress = $0 } }
        UIApplication.shared.isIdleTimerDisabled = false
        progress = nil
        ready = installed.ready
    }

    private func attempt(_ work: () async throws -> Void) async {
        do { try await work() } catch is CancellationError {} catch { problem = error.localizedDescription }
    }
}
