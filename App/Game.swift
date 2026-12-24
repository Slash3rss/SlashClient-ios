import Foundation
import UIKit

/// Starts Minecraft inside this app. What it prints is in java.log, next to the player's worlds.
enum Game {
    /// `account` nil: the game opens as a player who is not signed in, only for trials in the simulator.
    @MainActor static func play(_ install: Install, _ account: Account?, _ quick: [String] = [], _ java: [String] = []) async throws {
        guard let launch = install.launch else { throw Problem(t("Najpierw pobierz grę.", "Download the game first.")) }
        try install.putHud()
        // what the last benchmark borrowed goes back first
        try await Weak.giveBack(install)
        try await Sync.before(install.profile)
        try await Weak.apply(install)
        let benchmark = !java.isEmpty
        if benchmark { try await Weak.lend(install) }
        UserDefaults.standard.set(benchmark, forKey: "benchmarked")
        try prepareOptions(install, await Core.shared.call("options", (try? String(contentsOf: install.options, encoding: .utf8)) ?? ""))
        let screen = UIScreen.main.bounds.size
        if install.withHud { try await prepareHud(install, screen) }
        #if targetEnvironment(simulator)
        let asks = false
        #else
        let asks = true
        try await Phone.readyForJava()
        #endif
        UIApplication.shared.isIdleTimerDisabled = true
        let own = try await JavaArgs.of(install.profile.java, install.profile).args
        let java = options(install, launch, own) + java + (await Bridge.start(install, account)) + OfflineSkins.java(account), game = arguments(install, launch, account, screen) + quick
        Launcher.shared.playing = true
        // A timer and not a task: the game stays inside this call until it ends, and iOS would keep everything else that waits
        // for the main thread waiting with it if this were one of those things.
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: false) { _ in
            chdir(install.dir.path)
            setenv("HOME", install.dir.path, 1)
            setenv("SLASH_SCALE", String(Settings.resolution), 1)
            setenv("SDL_ORIENTATIONS", "LandscapeLeft LandscapeRight", 1)
            // leaving the game takes two swipes, so a finger near the edge does not end the play
            setenv("SDL_IOS_HIDE_HOME_INDICATOR", "2", 1)
            if let problem = Phone.startJava(asks: asks, java) {
                print("Java did not start:", problem)
                exit(1)
            }
            Phone.testRunning = false
            TouchControls.start(install)
            PlayTime.count(install.profile)
            Sessions.begin(benchmark ? nil : install.profile)
            running = true
            var list = game.map { strdup($0) }
            java_game(natives, "pl/slashclient/boot/Main", &list, Int32(list.count))
        }
    }

    /// Stays on when the game ends, whatever way: then the launcher looks into the log for the reason.
    static var running: Bool {
        get { UserDefaults.standard.bool(forKey: "gameRunning") }
        set { UserDefaults.standard.set(newValue, forKey: "gameRunning") }
    }

    /// Why the last game closed, in words for the player; nil when they closed it themselves. Answers once.
    static func lastEnd() async -> String? {
        guard running else { return nil }
        running = false
        guard let log = try? Data(contentsOf: .documentsDirectory.appending(path: "java.log")) else { return nil }
        // the reason is at the end, and Fabric's words about mods at the start of a short log
        let text = String(decoding: log.suffix(2 << 20), as: UTF8.self)
        let why: String? = try? await Core.shared.call("ended", text, Profiles.current().loads)
        return why?.isEmpty == false ? why : nil
    }

    private static let natives = Bundle.main.bundleURL.appending(path: "natives").path

    private static func prepareOptions(_ install: Install, _ text: String) throws {
        try FileManager.default.createDirectory(at: install.dir, withIntermediateDirectories: true)
        try text.write(to: install.options, atomically: true, encoding: .utf8)
    }

    /// Once, before the first game with buttons: moves the mod's modules from under the camera and the buttons.
    @MainActor private static func prepareHud(_ install: Install, _ screen: CGSize) async throws {
        let folder = install.dir.appending(path: "config"), file = folder.appending(path: "slashclient-hud.json"), done = folder.appending(path: "slashclient-phone-hud")
        guard !FileManager.default.fileExists(atPath: done.path) else { return }
        // the camera is at the top now and on the side in the game
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first
        let camera = window.map { max($0.safeAreaInsets.top, $0.safeAreaInsets.left) } ?? 0, dots = UIScreen.main.scale * Settings.resolution
        let one = TouchControls.guiScale(max(screen.width, screen.height) * dots, min(screen.width, screen.height) * dots, wanted: 0) / dots
        let text: String = try await Core.shared.call("hud", (try? String(contentsOf: file, encoding: .utf8)) ?? "", String(Int((camera / one).rounded(.up))))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try text.write(to: file, atomically: true, encoding: .utf8)
        try Data().write(to: done)
    }

    private static func options(_ install: Install, _ launch: Launch, _ own: [String]) -> [String] {
        let classes = ["\(natives)/boot.jar"] + launch.classpath.map { Install.shared.appending(path: $0).path }
        #if targetEnvironment(simulator)
        let check = ["-Dslash.check=skyup.pl"]
        #else
        let check: [String] = []
        #endif
        // here, so the player's own -Xmx wins over the launcher's and what the launcher needs wins over theirs, as on a PC
        return check + ["-Xmx\(Weak.memory(install.profile, Settings.memory))m"] + own + [
            // boot/pl/slashclient/boot/Main.java runs first and then this
            "-Dslash.main=" + launch.main,
            // our mod: there is no mouse wheel here
            "-Dslashclient.touch=true",
            "-Djava.class.path=" + classes.joined(separator: ":"),
            "-XX:StackShadowPages=32",
            "--enable-native-access=ALL-UNNAMED",
            "--add-exports=java.base/jdk.internal.misc=ALL-UNNAMED",
            "-Djava.io.tmpdir=" + FileManager.default.temporaryDirectory.path,
            "-Duser.home=" + install.dir.path,
            "-Djava.awt.headless=true",
            "-Djava.library.path=" + natives,
            "-Dorg.lwjgl.librarypath=" + natives,
            // the game checks that some OpenGL can be loaded, even when it draws with Vulkan
            "-Dorg.lwjgl.opengl.libname=/System/Library/Frameworks/OpenGLES.framework/OpenGLES",
            // the phone's own allocator, instead of one more library
            "-Dorg.lwjgl.system.allocator=system",
            "-Djna.boot.library.path=" + natives,
            "-Djna.nosys=true",
            "-DFabricMcEmu=net.minecraft.client.main.Main",
            "-Dminecraft.launcher.brand=SlashClient",
        ]
    }

    private static func arguments(_ install: Install, _ launch: Launch, _ account: Account?, _ screen: CGSize) -> [String] {
        [
            // the game is always played with the phone on its side
            "--width", "\(Int(max(screen.width, screen.height)))", "--height", "\(Int(min(screen.width, screen.height)))",
            "--username", account?.name ?? "Proba", "--uuid", (account?.uuid ?? "00000000-0000-4000-8000-000000000000").replacingOccurrences(of: "-", with: ""),
            "--accessToken", account?.token ?? "0",
            "--version", install.version, "--gameDir", install.dir.path,
            "--assetsDir", Install.shared.appending(path: "assets").path, "--assetIndex", launch.assets, "--versionType", Versions.snapshot(install.version) ? "snapshot" : "release",
        ] + (install.profile.packs ? ["--resourcePackDir", SharedPacks.folder.path] : [])
    }
}
