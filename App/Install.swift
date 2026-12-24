import CryptoKit
import Foundation

/// Downloads a version of the game. Interrupted, it goes on from the last whole file.
struct Install {
    let profile: Profile
    var version: String { profile.version }

    /// Libraries, sounds and the game itself, which can be downloaded again.
    static let shared = URL.applicationSupportDirectory.appending(path: "game")
    /// The player's own worlds, settings and mods, visible in the Files app.
    var dir: URL { profile.dir }
    /// Stands for `shared` in what is kept: iOS moves the app's folder with every update.
    static let sharedMark = "${slash}"
    static func real(_ text: String) -> String { text.replacingOccurrences(of: sharedMark, with: shared.path) }
    private var marker: URL { Self.shared.appending(path: mark) }
    var mark: String { "versions/\(version)/ready" + (profile.loads.isEmpty ? "" : "-" + profile.loads) }

    /// Written last, so it is there only when everything else is.
    var launch: Launch? { (try? Data(contentsOf: marker)).flatMap { try? JSONDecoder().decode(Launch.self, from: $0) } }
    /// A new profile of a version that is here already still lacks the Fabric API and our mod.
    var ready: Bool {
        guard launch != nil else { return false }
        // profiles from before the note: our mod came together with the Fabric API
        return profile.plain || (try? String(contentsOf: note, encoding: .utf8)) == mark || withHud && FileManager.default.fileExists(atPath: hud.path)
    }
    /// Which version this profile has the Fabric API for.
    var note: URL { dir.appending(path: ".slashclient/installed") }
    /// Whether our mod is there for a version, with Fabric.
    static func modded(_ version: String) -> Bool { OurMod.build(version) != nil }
    /// Our mod for this profile. NeoForge or Forge older than what it was made for starts without it.
    private var ours: (name: String, build: OurMod.Build)? {
        guard profile.hud, let one = OurMod.build(version, profile.loader) else { return nil }
        guard profile.installer else { return one }
        let has = profile.loaderVersion.isEmpty ? launch?.id?.components(separatedBy: "\(profile.loader)-\(version)-").last ?? "" : profile.loaderVersion
        return has.isEmpty || Versions.compare(has, one.build.loader) >= 0 ? one : nil
    }
    var withHud: Bool { ours != nil }
    /// The NeoForge or Forge our mod would need, when this profile's is older.
    var needsLoader: String? { ours == nil && profile.hud && profile.installer ? OurMod.build(version, profile.loader)?.build.loader : nil }
    var hud: URL { dir.appending(path: "mods/slashclient-hud.jar") }
    var options: URL { dir.appending(path: "options.txt") }

    private func place(_ file: GameFile) -> URL { (file.path.hasPrefix("mods/") ? dir : Self.shared).appending(path: file.path) }

    /// A file gets its name only after its hash was checked, so its size is enough to know it is whole.
    private func missing(_ files: [GameFile]) -> [GameFile] {
        files.filter { file in
            guard let size = try? FileManager.default.attributesOfItem(atPath: place(file).path)[.size] as? Int64 else { return true }
            return file.size != nil && file.size != size
        }
    }

    private struct Program: Decodable { let path, url, sha1, number: String }

    /// What this profile's game needs. NeoForge and Forge say it in their installer, which is downloaded for that.
    func plan() async throws -> Plan {
        guard profile.installer, !profile.plain else { return try await Core.shared.call("plan", version, profile.loads) }
        let program: Program = try await Core.shared.call("installer", version, profile.loads), to = Self.shared.appending(path: program.path)
        if Zip(to) == nil {
            let part = try await Self.fetch(program.url, program.sha1)
            try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: to)
            try FileManager.default.moveItem(at: part, to: to)
        }
        guard let zip = Zip(to), let steps = zip.read("install_profile.json"), let about = zip.read("version.json") else { throw Problem(t("Uszkodzony plik: ", "Damaged file: ") + to.lastPathComponent) }
        return try await Core.shared.call("plan", version, "\(profile.loader)-\(program.number)", String(decoding: about, as: UTF8.self), String(decoding: steps, as: UTF8.self))
    }

    /// Files that lie in the installer itself. Some it only names: a step makes them.
    private func unpack(_ launch: Launch) throws {
        guard let parts = launch.unpack, let id = launch.id, let zip = Zip(Self.shared.appending(path: "loaders/\(id).jar")) else { return }
        for one in parts where zip.names.contains(one.name) { try zip.extract(one.name, to: Self.shared.appending(path: one.path)) }
        try FileManager.default.createDirectory(at: Self.shared.appending(path: "loaders/\(id)"), withIntermediateDirectories: true)
    }

    /// Before 1.7.3 the game looks for sounds and languages under their names, not hashes; before 1.6 in the profile. The same files get second names, which take no space.
    private func name(_ launch: Launch, _ index: String) throws {
        guard let named = launch.named, !named.isEmpty else { return }
        let files = FileManager.default, to = named == "resources" ? dir.appending(path: "resources") : Self.named
        for (name, about) in Json.of(Data(index.utf8)).object("objects") ?? [:] {
            guard let hash = (about as? Json)?.text("hash"), !hash.isEmpty, !name.split(separator: "/", omittingEmptySubsequences: false).contains(where: { ["", ".", ".."].contains($0) }) else { continue }
            let link = to.appending(path: name)
            if files.fileExists(atPath: link.path) { continue }
            try files.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.linkItem(at: Self.shared.appending(path: "assets/objects/\(hash.prefix(2))/\(hash)"), to: link)
        }
    }
    static let named = shared.appending(path: "named-assets")

    /// `report` gets the part that is done, from 0 to 1.
    func run(report: @MainActor @escaping (Double) -> Void) async throws {
        let plan = try await plan()
        guard let index = plan.files.first(where: { $0.path == plan.index }) else { throw Problem("index") }
        if !missing([index]).isEmpty { try await download(index) }
        let sounds: [GameFile] = try await Core.shared.call("objects", String(contentsOf: place(index), encoding: .utf8))
        let files = plan.files + sounds
        let todo = missing(files)
        let total = files.reduce(0) { $0 + ($1.size ?? 0) }, left = todo.reduce(0) { $0 + ($1.size ?? 0) }
        let need = left + 300 << 20
        if left > 0, let free = Storage.room(), free <= need {
            throw Problem(t("Za mało miejsca: potrzeba \(need >> 20) MB, a wolne jest \(free >> 20) MB.", "Not enough space: \(need >> 20) MB needed, \(free >> 20) MB free."))
        }
        var done = total - left
        try await withThrowingTaskGroup(of: Int64.self) { group in
            var waiting = todo.makeIterator()
            for _ in 0..<8 { if let file = waiting.next() { group.addTask { try await download(file) } } }
            while let bytes = try await group.next() {
                done += bytes
                await report(Double(done) / Double(max(total, 1)))
                if let file = waiting.next() { group.addTask { try await download(file) } }
            }
        }
        try putMods(plan)
        try unpack(plan.launch)
        try name(plan.launch, String(contentsOf: place(index), encoding: .utf8))
        // everything here can be downloaded again, so it has no place in the player's iCloud backup
        var shared = Self.shared, values = URLResourceValues()
        values.isExcludedFromBackup = true
        try shared.setResourceValues(values)
        try JSONEncoder().encode(plan.launch).write(to: marker)
    }

    @discardableResult
    private func download(_ file: GameFile) async throws -> Int64 {
        let part = try await Self.fetch(file.url, file.sha1), to = place(file)
        defer { try? FileManager.default.removeItem(at: part) }
        try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: to)
        try FileManager.default.moveItem(at: part, to: to)
        return file.size ?? 0
    }

    /// A file with this hash, in a temporary place.
    static func fetch(_ address: String, _ hash: String) async throws -> URL {
        guard let url = URL(string: address) else { throw Problem(address) }
        var problem: Error = Problem(address)
        for _ in 0..<3 {
            do {
                let (part, answer) = try await Limit.download(url)
                guard (answer as? HTTPURLResponse)?.statusCode == 200, try sha1(part) == hash else {
                    try? FileManager.default.removeItem(at: part)
                    throw Problem(t("Uszkodzony plik: ", "Damaged file: ") + url.lastPathComponent)
                }
                return part
            } catch {
                try Task.checkCancellation()
                problem = error
            }
        }
        throw problem
    }

    static func sha1(_ file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hash = Insecure.SHA1()
        while let data = try handle.read(upToCount: 1 << 20), !data.isEmpty { hash.update(data: data) }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Our mod comes inside the app. An older Fabric API next to the new one would stop the game; the player's own mods stay.
    private func putMods(_ plan: Plan) throws {
        // without Fabric they stay for the day it is back
        if profile.plain { return }
        let mods = dir.appending(path: "mods"), files = FileManager.default
        try files.createDirectory(at: mods, withIntermediateDirectories: true)
        let ours = plan.files.filter { $0.path.hasPrefix("mods/") }.map { place($0).lastPathComponent }
        for name in try files.contentsOfDirectory(atPath: mods.path) where name.hasPrefix("fabric-api-") && !ours.contains(name) {
            try files.removeItem(at: mods.appending(path: name))
        }
        try putHud()
        try files.createDirectory(at: note.deletingLastPathComponent(), withIntermediateDirectories: true)
        try mark.write(to: note, atomically: true, encoding: .utf8)
    }

    /// Also before each game: a newer app brings a newer mod.
    func putHud() throws {
        if profile.plain { return }
        guard let ours else {
            try? FileManager.default.removeItem(at: hud)
            return
        }
        try OurMod.write(ours, profile.loader, to: hud, note: dir.appending(path: ".slashclient/hud"))
    }
}
