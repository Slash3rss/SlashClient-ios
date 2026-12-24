import ObjectiveC
import UIKit

/// The quick test of a profile without our mod too: always the same world, view and time, with the player's own mods and
/// resolution. The launcher turns the camera and counts the frames itself.
@MainActor
final class QuickTest: UILabel {
    nonisolated static let world = "SlashClient Quick Benchmark"
    /// Says to Game.play which test this is; the game itself does not read it.
    nonisolated static let java = ["-Dslash.quicktest=true"]
    nonisolated static let results = ".slashclient/quick-benchmarks.json"
    private nonisolated static let mark = "slashclient-benchmark"
    private static let length = 60.0

    /// Older games cannot go straight into a world.
    nonisolated static func plays(_ version: String) -> Bool { Versions.compare(version, "1.20") >= 0 }

    /// The same land for each: 26.1 keeps worlds in other files, no game opens one from a newer version, and since 26.2 it first
    /// asks about a copy of one from before.
    nonisolated static func template(_ version: String) -> String {
        Versions.compare(version, "26.1") < 0 ? "benchmark-old" : Versions.compare(version, "26.2") < 0 ? "benchmark-26.1" : "benchmark"
    }

    /// The world as at its start; its land is made in the first run and stays for the next ones.
    nonisolated static func prepare(_ p: Profile) throws {
        let files = FileManager.default, dir = p.dir.appending(path: "saves/" + world), note = dir.appending(path: mark)
        if files.fileExists(atPath: dir.path) {
            // never somebody's own world of that name
            guard let was = try? String(contentsOf: note, encoding: .utf8) else {
                throw Problem(t("Masz własny świat o nazwie „\(world)”. Zmień jego nazwę i spróbuj jeszcze raz.", "You have a world of your own called “\(world)”. Rename it and try again."))
            }
            // land from a newer game would not open in an older one
            if was != p.version { try files.removeItem(at: dir) }
        }
        try files.createDirectory(at: dir, withIntermediateDirectories: true)
        try p.version.write(to: note, atomically: true, encoding: .utf8)
        // the player stands where the world begins
        for name in ["players", "playerdata"] { try? files.removeItem(at: dir.appending(path: name)) }
        guard let file = Bundle.main.url(forResource: template(p.version), withExtension: "zip"), let zip = Zip(file) else { throw Zip.damaged }
        for name in zip.names where !name.hasSuffix("/") { try zip.extract(name, to: dir.appending(path: name)) }
    }

    nonisolated static func fresh(_ p: Profile) -> Bool {
        !["region", "dimensions/minecraft/overworld/region"].contains { FileManager.default.fileExists(atPath: p.dir.appending(path: "saves/\(world)/\($0)").path) }
    }

    /// The moments of the frames, in seconds, as the numbers the page shows: the average, and the averages of the slowest hundredth
    /// and thousandth, which are felt as stutter.
    nonisolated static func fps(_ at: [Double]) -> Json? {
        let took = zip(at.dropFirst(), at).map { $0 - $1 }.sorted(by: >)
        guard took.count > 10 else { return nil }
        func of(_ n: Int) -> Double { Double(n) / max(took.prefix(n).reduce(0, +), 0.000_001) }
        return ["avg": of(took.count), "low1": of(max(1, took.count / 100)), "low01": of(max(1, took.count / 1000))]
    }

    // ---- the frames

    private nonisolated(unsafe) static var frames: [Double] = []
    private nonisolated(unsafe) static var counting = false
    private nonisolated static let lock = NSLock()

    /// Every frame of the game, drawn by Vulkan or by OpenGL over it, asks its layer for one picture to draw in.
    private static let listen: Void = {
        guard let method = class_getInstanceMethod(CAMetalLayer.self, #selector(CAMetalLayer.nextDrawable)) else { return }
        typealias Next = @convention(c) (CAMetalLayer, Selector) -> Unmanaged<AnyObject>?
        let was = unsafeBitCast(method_getImplementation(method), to: Next.self)
        let ours: @convention(block) (CAMetalLayer) -> Unmanaged<AnyObject>? = { layer in
            let next = was(layer, #selector(CAMetalLayer.nextDrawable)), now = CACurrentMediaTime()
            lock.withLock { if counting { frames.append(now) } }
            return next
        }
        method_setImplementation(method, imp_implementationWithBlock(ours))
    }()

    private static func count(_ on: Bool) -> [Double] {
        lock.withLock {
            defer { frames = []; counting = on }
            return frames
        }
    }

    // ---- the test

    private enum Step { case wait, warm, measure, end }
    private let install: Install, warming: Double
    private var step = Step.wait, since = CACurrentMediaTime(), turned = 0.0

    static func start(_ install: Install) {
        _ = listen
        let test = QuickTest(install)
        RunLoop.main.add(Timer(timeInterval: 0.008, repeats: true) { timer in
            MainActor.assumeIsolated { test.round() }
        }, forMode: .common)
    }

    private init(_ install: Install) {
        self.install = install
        warming = Self.fresh(install.profile) ? 60 : 30
        super.init(frame: .zero)
        font = .systemFont(ofSize: 13)
        textColor = .white
        backgroundColor = UIColor.black.withAlphaComponent(0.6)
        textAlignment = .center
    }

    required init?(coder: NSCoder) { fatalError() }

    private func say(_ s: String) {
        if text != s { text = s }
        guard let window = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap(\.windows).first(where: { $0.rootViewController.map { NSStringFromClass(type(of: $0)) } == "SDL_uikitviewcontroller" }) else { return }
        if superview !== window { window.addSubview(self) }
        let size = sizeThatFits(window.bounds.size)
        frame = CGRect(x: (window.bounds.width - size.width) / 2 - 10, y: 8, width: size.width + 20, height: size.height + 10)
    }

    private func next(_ to: Step) { (step, since, turned) = (to, CACurrentMediaTime(), CACurrentMediaTime()) }

    private func round() {
        let now = CACurrentMediaTime(), passed = now - since, world = input_world()
        switch step {
        case .wait:
            say(t("Benchmark: wczytuję świat…", "Benchmark: loading the world…"))
            if world { next(.warm) } else if passed > 300 { stop(t("Świat się nie wczytał. Spróbuj jeszcze raz.", "The world did not load. Try again.")) }
        case .warm, .measure:
            // a menu or another app in the way would spoil the result
            guard world else { return step == .warm ? next(.wait) : stop(t("Benchmark przerwany: gra straciła ekran.", "Benchmark stopped: the game lost the screen.")) }
            // one full turn takes twelve seconds: 2400 steps of the mouse at the middle sensitivity
            let steps = ((now - turned) * 200).rounded(.down)
            if steps > 0 {
                turned += steps / 200
                input_move(Float(steps), 0, true)
            }
            if step == .warm {
                say(t("Benchmark: rozgrzewka, \(Int(warming - passed)) s", "Benchmark: warming up, \(Int(warming - passed)) s"))
                if passed >= warming {
                    next(.measure)
                    _ = Self.count(true)
                }
            } else {
                // the text changes once a second, so drawing it costs nothing worth measuring
                say(t("Benchmark: jeszcze \(Int(Self.length - passed)) s", "Benchmark: \(Int(Self.length - passed)) s left"))
                if passed >= Self.length { finish() }
            }
        case .end: break
        }
    }

    private func finish() {
        guard let fps = Self.fps(Self.count(false)) else { return stop(t("Nie udało się policzyć klatek.", "The frames could not be counted.")) }
        let screen = UIScreen.main.bounds.size, dots = UIScreen.main.scale * Settings.resolution
        let one: Json = [
            "at": Int(Date.now.timeIntervalSince1970 * 1000), "version": install.version, "quick": true, "fps": fps,
            "settings": ["width": Int(max(screen.width, screen.height) * dots), "height": Int(min(screen.width, screen.height) * dots), "renderDistance": 8, "mods": Mods.list(install.profile, .mods).filter(\.on).count] as Json,
        ]
        let file = install.dir.appending(path: Self.results), old = (try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [Json] } ?? []
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: Array((old + [one]).suffix(20))).write(to: file, options: .atomic)
            let average = Benchmark.whole(fps, "avg"), low = Benchmark.whole(fps, "low1")
            print("quick test: \(average) FPS, 1% low \(low)")
            stop("\(average) FPS · 1% low: \(low) FPS")
        } catch { stop(error.localizedDescription) }
    }

    /// The game closes as if the player left it: it saves and ends by itself.
    private func stop(_ why: String) {
        step = .end
        say(why)
        print("quick test ends:", why)
        RunLoop.main.add(Timer(timeInterval: 3, repeats: false) { _ in input_quit() }, forMode: .common)
    }
}
