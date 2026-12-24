import Foundation

/// Our mod, for every game and loader it was built for. The builds share most of their files, so tools/hud.mjs puts each file once in
/// hud.zip, and hud.json says which of them make a build.
enum OurMod {
    /// `game`: the versions it says it runs in, as in fabric.mod.json; `loader`: the oldest loader it starts with; `parts`: which of `files` it is made of.
    struct Build: Decodable { let game, loader: String; let parts: [Int] }
    /// `files`: "name in hud.zip, its path in the mod".
    private struct Made: Decodable { let files: [String]; let builds: [String: [String: Build]] }

    private static let made: Made? = Bundle.main.url(forResource: "hud", withExtension: "json").flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode(Made.self, from: $0) }
    static var all: [String: [String: Build]] { made?.builds ?? [:] }

    /// The build for this game, by the version it is for: its own, else the newest that says it runs there. Quilt takes Fabric's.
    static func build(_ version: String, _ loader: String = "") -> (name: String, build: Build)? {
        let builds = all[["neoforge", "forge"].contains(loader) ? loader : "fabric"] ?? [:]
        if let own = builds[version], within(version, own.game) { return (version, own) }
        return builds.sorted { Versions.compare($0.key, $1.key) > 0 }.first { within(version, $0.value.game) }.map { ($0.key, $0.value) }
    }

    /// Whether a mod that asks for `range` ("~1.21.4", ">=1.21.6 <1.21.9") runs in a finished `version`.
    static func within(_ version: String, _ range: String) -> Bool {
        if range.isEmpty || Versions.snapshot(version) { return false }
        return range.split(separator: " ").allSatisfy { r in
            func of(_ sign: String) -> Int { Versions.compare(version, String(r.dropFirst(sign.count))) }
            if r.hasPrefix("~") { return version == r.dropFirst() || version.hasPrefix(r.dropFirst() + ".") }
            if r.hasPrefix(">=") { return of(">=") >= 0 }
            if r.hasPrefix("<=") { return of("<=") <= 0 }
            return r.hasPrefix("<") && of("<") < 0
        }
    }

    /// Puts the mod together, once for each version of the app.
    static func write(_ one: (name: String, build: Build), _ loader: String, to jar: URL, note: URL) throws {
        let files = FileManager.default, app = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "", mark = "\(app) \(loader) \(one.name)"
        if files.fileExists(atPath: jar.path), (try? String(contentsOf: note, encoding: .utf8)) == mark { return }
        guard let from = Bundle.main.url(forResource: "hud", withExtension: "zip").flatMap(Zip.init) else { throw Problem("hud.zip") }
        for folder in [jar, note].map({ $0.deletingLastPathComponent() }) { try files.createDirectory(at: folder, withIntermediateDirectories: true) }
        let part = note.appendingPathExtension("part")
        let to = try ZipWriter(part)
        for part in one.build.parts {
            let line = made?.files[part] ?? "", words = line.split(separator: " ", maxSplits: 1).map(String.init)
            guard words.count == 2, let data = from.read(words[0]) else { throw Problem("hud.zip: \(line)") }
            try to.put(words[1], data)
        }
        try to.close()
        try? files.removeItem(at: jar)
        try files.moveItem(at: part, to: jar)
        try mark.write(to: note, atomically: true, encoding: .utf8)
    }
}

/// The last steps of NeoForge and Forge: they make a game of their own out of Mojang's, with programs from their installer, which the game's
/// Java runs in this app before the game itself.
enum LoaderSteps {
    private static func done(_ launch: Launch) -> URL { Install.shared.appending(path: "loaders/\(launch.id ?? "")/done") }

    /// What is left to do before this game starts.
    static func left(_ launch: Launch) -> [[String]] {
        guard let steps = launch.steps, !steps.isEmpty, !FileManager.default.fileExists(atPath: done(launch).path) else { return [] }
        return steps.map { $0.map(Install.real) }
    }

    /// The files the steps read and make, for the one who frees space.
    static func files(_ launch: Launch) -> [String] {
        (launch.steps ?? []).flatMap { $0 }.flatMap { $0.components(separatedBy: ":") }.filter { $0.hasPrefix(Install.sharedMark) }.map { String($0.dropFirst(Install.sharedMark.count + 1)) }
    }

    /// Java belongs to the main thread, which must stay free here for the screen, so the steps get one of their own, with enough stack for a compiler.
    static func run(_ step: [String]) async -> Bool {
        await withCheckedContinuation { waiting in
            let thread = Thread {
                var list = step.map { strdup($0) }
                let fine = java_step(&list, Int32(list.count))
                list.forEach { free($0) }
                waiting.resume(returning: fine)
            }
            thread.stackSize = 16 << 20
            thread.start()
        }
    }

    static func finish(_ launch: Launch) throws { try Data().write(to: done(launch)) }

    /// Switches off the loader's own window with a progress bar: it draws from a second thread, and there is only one window here.
    static func calm(_ p: Profile) throws {
        guard p.installer else { return }
        let file = p.dir.appending(path: "config/fml.toml"), now = (try? String(contentsOf: file, encoding: .utf8)) ?? "", new = calmed(now)
        guard new != now else { return }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try new.write(to: file, atomically: true, encoding: .utf8)
    }

    static func calmed(_ toml: String) -> String {
        let line = "(?m)^[ \\t]*earlyWindowControl[ \\t]*=.*$"
        if toml.range(of: line, options: .regularExpression) == nil { return "earlyWindowControl = false\n" + toml }
        return toml.replacingOccurrences(of: line, with: "earlyWindowControl = false", options: .regularExpression)
    }
}
