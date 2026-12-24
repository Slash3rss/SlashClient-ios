import Foundation

/// What a modpack is made of, as core.js read it.
private struct Pack: Decodable { struct File: Decodable, Sendable { let path, url, sha1, project: String; let size: Int64 }; let version, name: String; let files: [File] }

/// Modpacks from Modrinth (.mrpack). Each one becomes a new profile, so nothing the player has can break.
enum Modpacks {
    /// Makes a profile out of the pack. Everything is gathered in a folder of its own, which becomes a profile only when whole.
    /// `report` gets the part that is done, from 0 to 1.
    static func install(_ file: URL, report: @MainActor @escaping (Double) -> Void) async throws -> Profile {
        let files = FileManager.default, stage = Profiles.stage
        try? files.removeItem(at: stage)
        defer { try? files.removeItem(at: stage) }
        guard let zip = Zip(file), let index = zip.read("modrinth.index.json") else {
            throw Problem(t("To nie jest paczka modów z Modrinth (.mrpack).", "This is not a modpack from Modrinth (.mrpack)."))
        }
        let pack: Pack = try await Core.shared.call("pack", String(decoding: index, as: UTF8.self))
        try files.createDirectory(at: stage, withIntermediateDirectories: true)
        let total = pack.files.reduce(0) { $0 + $1.size }, need = total + zip.names.reduce(100 << 20) { $0 + Int64(zip.size($1)) }
        let room = try stage.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? 0
        guard room > need else { throw Problem(t("Za mało miejsca: potrzeba \(need >> 20) MB, a wolne jest \(room >> 20) MB.", "Not enough space: \(need >> 20) MB needed, \(room >> 20) MB free.")) }

        var done: Int64 = 0
        try await withThrowingTaskGroup(of: Int64.self) { group in
            var waiting = pack.files.makeIterator()
            func next() {
                guard let one = waiting.next() else { return }
                group.addTask {
                    let part = try await Install.fetch(one.url, one.sha1), to = stage.appending(path: one.path)
                    defer { try? FileManager.default.removeItem(at: part) }
                    try FileManager.default.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try FileManager.default.moveItem(at: part, to: to)
                    return one.size
                }
            }
            for _ in 0..<6 { next() }
            while let bytes = try await group.next() {
                done += bytes
                await report(Double(done) / Double(max(total, 1)))
                next()
            }
        }
        // the pack's files for the player's side win over those for both sides
        for part in ["overrides/", "client-overrides/"] {
            for name in zip.names where name.hasPrefix(part) && !name.hasSuffix("/") {
                let path = String(name.dropFirst(part.count))
                guard !path.split(separator: "/", omittingEmptySubsequences: false).contains(where: { ["..", ".", ""].contains($0) }) else { throw Zip.damaged }
                // what the launcher itself keeps there; a pack has no say in it
                if !["profile.json", "modrinth.json"].contains(path) { try zip.extract(name, to: stage.appending(path: path)) }
            }
        }
        try Mods.settle(Profile(dir: stage, version: pack.version, name: ""), Dictionary(pack.files.filter { !$0.project.isEmpty }.map { ($0.project, $0.path) }) { a, _ in a })
        return try Profiles.adopt(pack.name, pack.version)
    }
}
