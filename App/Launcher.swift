import SwiftUI

/// What the pages show and what their buttons do.
@MainActor @Observable
final class Launcher {
    static let shared = Launcher()
    enum Screen: String { case home, profiles, profile, stats, mods, worlds, gallery, servers, friends, chat, social, skin, accounts, settings, phone, console, licences, storage, cosmetics, rewards, clan, codes, communities, community, news, wiki, wizard, benchmark, keys, configs, bugs }

    var screen = Screen.home { didSet { if screen != .rewards { friend = nil } } }
    /// Whose achievements and profile are shown; nil for the player's own.
    var friend: Person?
    private(set) var accounts = Keychain.load()
    var account: Account? { accounts.chosen }
    /// Who plays the chosen profile: it can have an account of its own.
    var player: Account? { accounts.all.first { $0.uuid == profile.account } ?? account }
    /// The part a page opens on, when something else than its usual one was asked for.
    var shelf: String?
    /// The profile on the page `profile`.
    var edited: Profile?
    /// Grows when a skin changes, so the heads on the screen are drawn again.
    var skinChanges = 0
    /// The conversation on the page `chat`.
    private(set) var chat: (id: String, group: Bool)?
    private(set) var room: (community: String, channel: String)?
    /// What was typed and not sent, by conversation.
    var drafts: [String: String] = [:]
    private(set) var code: DeviceCode?
    /// Every game that runs here, from the newest; the list from the last time until Mojang answers.
    private(set) var versions = (UserDefaults.standard.string(forKey: "versions")?.data(using: .utf8)).flatMap { try? JSONDecoder().decode([String].self, from: $0) } ?? ["26.4.1", "26.4", "26.3"] { didSet { Versions.learn(versions) } }
    var profile = Profiles.current() { didSet { ready = Install(profile: profile).ready } }
    private(set) var ready = false
    private(set) var progress: Double?
    private(set) var starting = false
    /// What NeoForge or Forge does before its first game.
    var preparing = ""
    /// The game is on the screen, over the launcher.
    var playing = false
    private(set) var debugged = Phone.debugged
    private(set) var memory = Phone.memory
    private(set) var testing = false
    private(set) var testResult = UserDefaults.standard.string(forKey: "testResult") ?? "" { didSet { UserDefaults.standard.set(testResult, forKey: "testResult") } }
    private(set) var paired = Pairing.saved != nil
    var message: String?
    var ended: String?
    /// The same, for the console after the window is closed.
    private(set) var cause: String?
    /// How a game went, until the player closes it.
    var summary: Session?
    var jitProblem: String?
    var asksDownload = false
    private var again: (() async -> Void)?
    private var quick: [String] = []
    /// More for Java in this game only.
    private var java: [String] = []
    private var signingIn: Task<Void, Never>?

    var seasonal = UserDefaults.standard.object(forKey: "seasonal") == nil || UserDefaults.standard.bool(forKey: "seasonal") { didSet { UserDefaults.standard.set(seasonal, forKey: "seasonal"); dress() } }
    /// The launcher's own look (Themes); `season` is a holiday's look put on by hand, or empty.
    private(set) var theme = UserDefaults.standard.string(forKey: "theme") ?? Themes.usual { didSet { UserDefaults.standard.set(theme, forKey: "theme"); dress() } }
    var themeAccent = UserDefaults.standard.string(forKey: "themeAccent") ?? Themes.accent { didSet { UserDefaults.standard.set(themeAccent, forKey: "themeAccent"); dress() } }
    var season = UserDefaults.standard.string(forKey: "season") ?? "" { didSet { UserDefaults.standard.set(season, forKey: "season"); dress() } }
    /// Whether the admin allows seasonal looks, and putting them on by hand.
    var seasons = (on: true, picks: true) { didSet { dress() } }
    /// Nothing in the launcher moves by itself.
    var calm = UserDefaults.standard.bool(forKey: "calm") { didSet { UserDefaults.standard.set(calm, forKey: "calm") } }
    private(set) var look = Season.usual

    private init() {
        ready = Install(profile: profile).ready
        dress()
    }

    private func dress() {
        look = Themes.worn(.now, theme, themeAccent, seasonal: seasonal, picked: season, on: seasons.on, picks: seasons.picks)
        Dress.shared.wear(look.paper)
    }

    /// A seasonal look put on by hand covers the theme, so picking a theme takes it off.
    func wear(theme id: String) {
        season = ""
        theme = id
    }

    var status: String {
        if let progress { return t("Pobieranie: \(Int(progress * 100))%", "Downloading: \(Int(progress * 100))%") }
        if !preparing.isEmpty { return preparing }
        if starting { return t("Włączam JIT i grę…", "Turning on JIT and the game…") }
        if account == nil { return t("Zaloguj się kontem Microsoft, na którym masz Minecrafta.", "Sign in with the Microsoft account that owns Minecraft.") }
        if !ready { return t("Dotknij GRAJ, a pobierzemy to, czego brakuje.", "Tap PLAY and we will download what is missing.") }
        if !paired && !debugged { return t("Brakuje pliku parowania: wybierz go w „Ustawienia” → „Telefon i JIT”.", "The pairing file is missing: pick it under “Settings” → “Phone and JIT”.") }
        return t("Gotowe do gry", "Ready to play")
    }

    /// Once, when the app opens.
    func begin() async {
        if Phone.testRunning {
            Phone.testRunning = false
            testResult = t("nie działa: iOS zamknął aplikację", "does not work: iOS closed the app")
        }
        Social.shared.start()
        // the page does not wait for it: without a connection that takes a while
        Task {
            guard let all: [String] = try? await Core.shared.call("versions", UserDefaults.standard.string(forKey: "versions") ?? ""), let saved = try? JSONEncoder().encode(all) else { return }
            versions = all
            UserDefaults.standard.set(String(decoding: saved, as: UTF8.self), forKey: "versions")
        }
        ended = await Game.lastEnd()
        cause = ended
        if let last = await Sessions.finish(), Sessions.shown, ended == nil { summary = last }
        if accounts.all.isEmpty, !UserDefaults.standard.bool(forKey: "wizardDone") { screen = .wizard }
        if UserDefaults.standard.bool(forKey: "benchmarked") {
            UserDefaults.standard.set(false, forKey: "benchmarked")
            screen = .benchmark
        }
        #if targetEnvironment(simulator)
        if UserDefaults.standard.string(forKey: "nick") != nil, screen == .wizard { screen = .home }
        // the build on GitHub has no fingers and no account: `simctl launch … -play YES -screen mods -nick Notch`
        let trial = UserDefaults.standard
        if let nick = trial.string(forKey: "nick") { accounts = Accounts([Account(name: nick, uuid: "069a79f444e94726a5befca90e38aaf5", token: "0", refresh: "0", expiresAt: 4e12)]) }
        #if DEBUG
        // the server of the tests knows this player (tools/social.mjs), and only a server on this machine signs in by the nick
        if let nick = trial.string(forKey: "nick"), Social.shared.server.hasPrefix("http://localhost"), !Social.shared.signedIn { try? await Social.shared.signInTest(nick) }
        #endif
        if let friend = trial.string(forKey: "chat") {
            for _ in 0..<50 where Social.shared.friends.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
            if let f = Social.shared.friends.first(where: { $0.name == friend }) { openChat(f.id, false) }
        }
        if let name = trial.string(forKey: "community") {
            for _ in 0..<50 where Social.shared.communities.list.isEmpty { try? await Task.sleep(for: .milliseconds(100)) }
            if let c = Social.shared.communities.list.first(where: { $0.name == name }) { openCommunity(c.id) }
        }
        if let page = trial.string(forKey: "screen").flatMap(Screen.init) { screen = page }
        if trial.bool(forKey: "quicktest") {
            try? QuickTest.prepare(profile)
            (quick, java) = (["--quickPlaySingleplayer", QuickTest.world], QuickTest.java)
        }
        if trial.bool(forKey: "play") { if ready { await start() } else { await download() } }
        #endif
    }

    func refresh() {
        // the day may have changed since
        dress()
        debugged = Phone.debugged
        memory = Phone.memory
        // a tool on a computer may have put the file there
        paired = Pairing.saved != nil
    }

    func back() {
        switch screen {
        case .keys, .configs: screen = .profile
        case .profile: screen = .profiles
        case .community: screen = .communities
        case .bugs, .licences, .storage, .benchmark, .phone: screen = .settings
        case .chat, .social, .clan, .communities: screen = .friends
        default: screen = .home
        }
    }

    // ---- the account

    func signIn() {
        if screen != .wizard { screen = .accounts }
        signingIn?.cancel()
        signingIn = Task {
            await attempt {
                let asked: DeviceCode = try await Core.shared.call("startCode")
                try Task.checkCancellation()
                code = asked
                while true {
                    try await Task.sleep(for: .seconds(asked.interval))
                    let answer: Poll = try await Core.shared.call("poll", asked.device)
                    try Task.checkCancellation()
                    if let found = answer.account {
                        try change { $0.put(found); $0.uuid = found.uuid }
                        break
                    }
                }
            }
            // a cancelled one may already have another in its place
            if !Task.isCancelled { code = nil }
        }
    }

    func cancelSignIn() {
        signingIn?.cancel()
        code = nil
    }

    func choose(_ a: Account) { do { try change { $0.uuid = a.uuid } } catch { message = error.localizedDescription } }

    /// Picked next to PLAY: for a profile with an account of its own it is that one that changes.
    func play(as a: Account) {
        guard !profile.account.isEmpty else { return choose(a) }
        var new = profile
        new.account = a.uuid
        do { profile = try Profiles.save(new) } catch { message = error.localizedDescription }
    }

    /// Someone who plays with only a nick.
    func addOffline(_ nick: String) throws {
        let a = try Account.offline(nick.trimmingCharacters(in: .whitespaces))
        try change { $0.put(a); $0.uuid = a.uuid }
    }

    func signOut(_ a: Account) { do { try change { $0.all.removeAll { $0.uuid == a.uuid } } } catch { message = error.localizedDescription } }

    private func change(_ how: (inout Accounts) -> Void) throws {
        var new = accounts
        how(&new)
        guard new != accounts else { return }
        try Keychain.save(new)
        accounts = new
    }

    // ---- friends

    func openChat(_ id: String, _ group: Bool) {
        chat = (id, group)
        screen = .chat
    }

    /// A community, at the given channel or its first one.
    func openCommunity(_ id: String, _ channel: String? = nil) {
        guard let c = Social.shared.communities.community(id), let to = channel ?? c.channels.first?.id else { return }
        room = (id, to)
        screen = .community
    }

    /// Straight to a server, with the profile chosen now.
    func join(_ server: String) {
        screen = .home // it shows the download and the start
        play(["--quickPlayMultiplayer", server])
    }

    /// Work with the friends server; what went wrong is said to the player.
    func talk(_ done: String? = nil, _ work: @escaping () async throws -> Void) {
        Task {
            do {
                try await work()
                if let done { message = done }
            } catch { message = error.localizedDescription }
        }
    }

    /// The same account with a session that still works.
    func fresh(_ a: Account) async throws -> Account {
        if a.offline { return a }
        let new: Account = try await Core.shared.call("refresh", String(decoding: JSONEncoder().encode(a), as: UTF8.self))
        // not one the player removed in the meantime
        if new != a, accounts.all.contains(where: { $0.uuid == new.uuid }) { try change { $0.put(new) } }
        return new
    }

    /// The same, for what only a Microsoft account can do.
    func signed(_ a: Account) async throws -> Account {
        guard !a.offline else { throw Problem(t("Do tego potrzebne jest konto Microsoft. Wybierz je albo dodaj w „Konta”.", "This needs a Microsoft account. Choose or add one under “Accounts”.")) }
        return try await fresh(a)
    }

    /// "pl", "en", or empty for the phone's.
    var language = Language.chosen {
        didSet {
            Language.chosen = language
            Core.shared.speak()
        }
    }

    // ---- the game

    /// `quick`: the game's own arguments that lead straight to a server or a world.
    func play(_ quick: [String] = [], java: [String] = []) {
        guard !starting, progress == nil else { return }
        self.quick = quick
        self.java = java
        if account == nil { signIn() } else if !ready { asksDownload = true } else { Task { await start() } }
    }

    func download() async {
        let installed = Install(profile: profile)
        progress = 0
        // the screen going dark would stop the download
        UIApplication.shared.isIdleTimerDisabled = true
        await attempt { try await installed.run { self.progress = $0 } }
        UIApplication.shared.isIdleTimerDisabled = false
        progress = nil
        ready = installed.ready
        if ready { await start() }
    }

    /// A modpack becomes a new profile, which is then the chosen one.
    func unpack(icon: String = "", _ get: @escaping () async throws -> URL) async { await unpackFrom(icon: icon) { (try await get(), nil) } }

    /// A file the player picked.
    func unpackFile(_ result: Result<URL, Error>) {
        Task {
            await unpack {
                let picked = try result.get(), open = picked.startAccessingSecurityScopedResource()
                defer { if open { picked.stopAccessingSecurityScopedResource() } }
                let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
                try FileManager.default.copyItem(at: picked, to: file)
                return file
            }
        }
    }

    /// The same with what the site says about the pack, so it can be updated later.
    func unpackFrom(icon: String = "", _ get: @escaping () async throws -> (URL, PackOrigin?)) async {
        guard progress == nil, !starting else { return }
        progress = 0
        UIApplication.shared.isIdleTimerDisabled = true
        await attempt {
            let (file, from) = try await get()
            defer { try? FileManager.default.removeItem(at: file) }
            let made = try await Modpacks.install(file, from) { self.progress = $0 }
            // the pack works without its picture
            if let url = URL(string: icon), let (picture, _) = try? await URLSession.shared.data(from: url) { try? Profiles.setIcon(made, picture) }
            Profiles.choose(made)
            profile = made
            screen = .home
            message = t("Paczka jest w nowym profilu „\(made.name)”. Dotknij GRAJ.", "The modpack is in a new profile, “\(made.name)”. Tap PLAY.") + (Hands.of(made).isEmpty ? "" : Hands.waiting)
        }
        UIApplication.shared.isIdleTimerDisabled = false
        progress = nil
    }

    /// The mod's test: its own scene, or a turn in one of the player's worlds. The game closes after it, and then the results wait here.
    func benchmark(_ world: String?) {
        screen = .home // it shows the download and the start
        play(world.map { ["--quickPlaySingleplayer", $0] } ?? [], java: Benchmark.java(scene: world == nil))
    }

    /// The quick one needs none of our mod.
    func quickTest() {
        let p = profile
        talk {
            try await Task.detached { try QuickTest.prepare(p) }.value
            self.screen = .home
            self.play(["--quickPlaySingleplayer", QuickTest.world], java: QuickTest.java)
        }
    }

    private func start() async {
        starting = true
        again = { await self.start() }
        await attempt {
            var who = player
            if let saved = who { who = try await fresh(saved) }
            try await Game.play(Install(profile: profile), who, quick, java)
        }
        starting = false
    }

    // ---- the phone

    func test(_ what: @escaping () async throws -> String) async {
        testing = true
        testResult = ""
        again = { await self.test(what) }
        await attempt { testResult = try await what() }
        testing = false
        debugged = Phone.debugged
    }

    func useStikDebug() {
        Phone.useStikDebug = true
        let what = again
        Task { await what?() }
    }

    func takePairing(_ picked: Result<URL, Error>) {
        do { try Pairing.take(picked.get()) } catch { message = error.localizedDescription }
        paired = Pairing.saved != nil
        Phone.useStikDebug = false
    }

    private func attempt(_ work: () async throws -> Void) async {
        do { try await work() } catch is CancellationError {} catch let e as JITProblem { jitProblem = e.localizedDescription } catch { message = error.localizedDescription }
    }
}
