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
    /// Our mod for a version, if this app has one.
    static func mod(_ version: String) -> URL? { Bundle.main.url(forResource: "slashclient-hud-\(version)", withExtension: "jar") }
    var withHud: Bool { !profile.plain && profile.loader != Profile.noHud && Self.mod(version) != nil }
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

    /// `report` gets the part that is done, from 0 to 1.
    func run(report: @MainActor @escaping (Double) -> Void) async throws {
        let plan: Plan = try await Core.shared.call("plan", version, profile.loads)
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
                let (part, answer) = try await URLSession.shared.download(from: url)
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
        try? FileManager.default.removeItem(at: hud)
        guard withHud, let ours = Self.mod(version) else { return }
        try FileManager.default.copyItem(at: ours, to: hud)
    }
}
