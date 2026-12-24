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
    @AppStorage("version") private var version = "26.3"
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

    var body: some View {
        NavigationStack {
            Form {
                accountSection
                gameSection
                phoneSection
            }
            .navigationTitle("SlashClient")
            .alert(t("Nie udało się", "It did not work"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {} message: { Text(problem ?? "") }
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
            await attempt { versions = try await Core.shared.call("versions") }
            if !versions.isEmpty, !versions.contains(version) { version = versions[0] }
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
            if starting { Text(t("Włączam JIT…", "Turning JIT on…")) }
        } header: {
            Text("Minecraft")
        } footer: {
            Text(t("Lewa strona ekranu chodzi, prawa rozgląda się. Krótkie dotknięcie stawia albo używa, przytrzymanie niszczy.", "The left side of the screen walks, the right side looks around. A short tap places or uses, holding breaks."))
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
            LabeledContent(t("Pamięć dla gry", "Memory for the game"), value: "\(memory) MB")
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
        do { try await work() } catch is CancellationError {} catch let e as JITProblem { jitProblem = e.localizedDescription } catch { problem = error.localizedDescription }
    }
}
