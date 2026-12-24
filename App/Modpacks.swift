import CryptoKit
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
                if !["profile.json", "modrinth.json", CloudLink.file].contains(path) { try zip.extract(name, to: stage.appending(path: path)) }
            }
        }
        try Mods.settle(Profile(dir: stage, version: pack.version, name: ""), Dictionary(pack.files.filter { !$0.project.isEmpty }.map { ($0.project, $0.path) }) { a, _ in a })
        return try Profiles.adopt(pack.name, pack.version)
    }

    private struct Saved: Decodable { let linked: [String], index: String }

    /// The profile as one file, which the launcher for a PC and for Android open too. Accounts are never in it.
    /// With `without` it goes to other people: those files, the servers and the game's options stay home.
    static func save(_ p: Profile, worlds: Bool, without: Set<String>? = nil) async throws -> URL {
        let files = FileManager.default, folder = files.temporaryDirectory.appending(path: "export")
        try? files.removeItem(at: folder)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        // mods that are off, and those every launcher of ours adds by itself, stay home
        let content = ["mods", "resourcepacks", "shaderpacks"].flatMap { d in ((try? files.contentsOfDirectory(at: p.dir.appending(path: d), includingPropertiesForKeys: nil)) ?? []).map { (path: d + "/" + $0.lastPathComponent, file: $0) } }
            .filter { one in let name = one.file.lastPathComponent; return !name.hasPrefix(".") && !name.hasSuffix(".disabled") && !name.hasPrefix("slashclient-hud") && !name.hasPrefix("fabric-api-") }
        let whole = content.filter { !$0.file.hasDirectoryPath }
        let list: [Json] = try whole.map { one in
            let data = try Data(contentsOf: one.file, options: .mappedIfSafe)
            return ["path": one.path, "sha1": try Install.sha1(one.file), "sha512": SHA512.hash(data: data).map { String(format: "%02x", $0) }.joined(), "size": data.count]
        }
        let saved: Saved = try await Core.shared.call("savedPack", p.name, p.version, String(decoding: JSONSerialization.data(withJSONObject: list), as: UTF8.self))
        let name = p.name.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)).joined(separator: "_"), to = folder.appending(path: name + ".mrpack")
        let zip = try ZipWriter(to)
        func pack(_ file: URL, _ path: String) throws {
            if file.hasDirectoryPath {
                for one in try files.contentsOfDirectory(at: file, includingPropertiesForKeys: nil) { try pack(one, path + "/" + one.lastPathComponent) }
            } else if file.lastPathComponent != "session.lock", without?.contains(path) != true { try autoreleasepool { try zip.put("overrides/" + path, Data(contentsOf: file, options: .mappedIfSafe)) } }
        }
        for one in content where !saved.linked.contains(one.path) { try pack(one.file, one.path) }
        for name in ["config", "defaultconfigs"] + (without == nil ? ["servers.dat"] : []) + (worlds ? ["saves"] : []) {
            let file = p.dir.appending(path: name)
            var folder: ObjCBool = false
            if files.fileExists(atPath: file.path, isDirectory: &folder) { try pack(URL(filePath: file.path, directoryHint: folder.boolValue ? .isDirectory : .notDirectory), name) }
        }
        // Vulkan is this phone's need, a PC picks for itself
        if without == nil, let options = try? String(contentsOf: Install(profile: p).options, encoding: .utf8) {
            try zip.put("overrides/options.txt", Data(options.components(separatedBy: "\n").filter { !$0.hasPrefix("preferredGraphicsBackend:") }.joined(separator: "\n").utf8))
        }
        if files.fileExists(atPath: p.icon.path) { try pack(p.icon, ".slashclient/icon.png") }
        let parts = ["mods", "resourcepacks", "shaderpacks", "config", "settings"] + (without == nil ? ["options", "servers"] : []) + (worlds ? ["worlds"] : [])
        try zip.put("slashclient.profile.json", (["format": 1, "parts": parts, "name": p.name, "versionId": p.version, "loader": "fabric", "loaderVersion": "", "icon": files.fileExists(atPath: p.icon.path) ? "custom" : "", "hud": true] as Json).data)
        try zip.put("modrinth.index.json", Data(saved.index.utf8))
        try zip.close()
        return to
    }
}
