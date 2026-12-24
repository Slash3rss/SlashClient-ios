import CryptoKit
import Foundation

/// What a modpack is made of, as core.js read it; `parts` are the folders in it with files of its own.
private struct Pack: Decodable { struct File: Decodable, Sendable { let path, url, sha1, project: String; let size: Int64 }; let version, loader, loaderVersion, name: String; let files: [File], hands: [Hand], parts: [String] }

/// A file whose author lets players take it only from CurseForge's page.
struct Hand: Codable, Identifiable, Equatable, Sendable { let project, title, name, page, folder, sha1: String; var id: String { folder + "/" + name } }

/// The files a profile still waits for.
enum Hands {
    static let file = "manual.json"
    static var waiting: String { t(" Kilka plików trzeba jeszcze pobrać samemu: są w zakładce Mody, na górze.", " Some files still have to be downloaded by you: they are at the top of the Mods tab.") }

    static func of(_ p: Profile) -> [Hand] { (try? JSONDecoder().decode([Hand].self, from: Data(contentsOf: p.dir.appending(path: file)))) ?? [] }

    static func save(_ p: Profile, _ all: [Hand]) throws {
        let to = p.dir.appending(path: file)
        if all.isEmpty { try? FileManager.default.removeItem(at: to) } else { try JSONEncoder().encode(all).write(to: to, options: .atomic) }
    }

    static func add(_ p: Profile, _ more: [Hand]) throws { if !more.isEmpty { try save(p, of(p).filter { old in !more.contains { $0.project == old.project } } + more) } }
}

/// The pack a profile is from. `id`, `number` and `at` are of its version, empty when the launcher only guessed the pack; `files` are what it brought.
struct PackOrigin: Codable, Sendable { let project, title, id, number, at: String; var files: [String] }

/// Modpacks from Modrinth (.mrpack) and CurseForge (.zip). Each one becomes a new profile, so nothing the player has can break.
enum Modpacks {
    static let file = "modpack.json"

    static func origin(_ p: Profile) -> PackOrigin? { try? JSONDecoder().decode(PackOrigin.self, from: Data(contentsOf: p.dir.appending(path: file))) }
    static func remember(_ p: Profile, _ o: PackOrigin) throws { try JSONEncoder().encode(o).write(to: p.dir.appending(path: file), options: .atomic) }

    /// A version of a pack, the newest one when `build` is empty.
    static func download(_ project: String, _ title: String, _ build: String) async throws -> (URL, PackOrigin) {
        let files: [Extra] = try await Core.shared.call("pick", project, Kind.modpacks.rawValue, "", "[]", build)
        guard let pack = files.first else { throw Problem(title) }
        guard !pack.url.isEmpty else { throw Problem(t("Autor pozwala pobrać tę paczkę tylko ze strony CurseForge. Pobierz ją tam i dodaj przez „Wczytaj paczkę z pliku”.", "The author lets you download this pack only from CurseForge's page. Get it there and add it with “Open a modpack file”.")) }
        return (try await Install.fetch(pack.url, pack.sha1), PackOrigin(project: project, title: title, id: pack.build ?? "", number: pack.number ?? "", at: pack.at ?? "", files: []))
    }

    /// The pack a file is, when it is one from Modrinth; without a connection it stays unknown.
    private static func known(_ file: URL) async -> PackOrigin? {
        guard let sum = try? Install.sha1(file), let o: PackOrigin = try? await Core.shared.call("packOf", sum), !o.project.isEmpty else { return nil }
        return o
    }

    /// What our launchers say of a profile, beside the pack. In a list of what to leave out it stands for the options for Java.
    static let ours = "slashclient.profile.json"

    /// Options for Java that are right on another device too: the memory of a phone is wrong for a PC and the other way round.
    static func travelling(_ java: String) -> String { java.split(whereSeparator: \.isWhitespace).filter { $0.wholeMatch(of: /-Xm[xsn].*/) == nil }.joined(separator: " ") }

    /// Makes a profile out of the pack. Everything is gathered in a folder of its own, which becomes a profile only when whole.
    /// `report` gets the part that is done, from 0 to 1.
    static func install(_ file: URL, _ from: PackOrigin? = nil, report: @MainActor @escaping (Double) -> Void) async throws -> Profile {
        defer { try? FileManager.default.removeItem(at: Profiles.stage) }
        let (pack, paths) = try await gather(file, nil, report), stage = Profile(dir: Profiles.stage, version: pack.version, name: "")
        let asked = await known(file)
        if var o = from ?? asked {
            o.files = paths.sorted()
            try remember(stage, o)
        }
        try Hands.save(stage, pack.hands)
        // one of our launchers says more
        let own = Zip(file)?.read(ours).map(Json.of) ?? [:], bare = own["hud"] as? Bool == false, noHud = pack.loader.isEmpty && bare
        var made = try Profiles.adopt(pack.name, pack.version, noHud ? Profile.noHud : pack.loader, block: Profiles.blockOf(own.text("icon")))
        made.loaderVersion = pack.loaderVersion
        made.bare = bare && !noHud && !made.plain
        made.java = travelling(String(own.text("jvmArgs").prefix(2000)))
        return try Profiles.save(made)
    }

    /// Another version of the pack in the same profile. Worlds, the game's settings, the list of servers and what the player added
    /// stay, and mods the player switched off stay off. All is downloaded before anything changes, and the mods from before are
    /// among the copies of mods; when something fails, they come back by themselves.
    static func update(_ p: Profile, _ file: URL, _ from: PackOrigin, report: @MainActor @escaping (Double) -> Void) async throws -> Profile {
        let files = FileManager.default, stage = Profiles.stage
        defer { try? files.removeItem(at: stage) }
        let (pack, paths) = try await gather(file, p, report)
        let staged = Profile(dir: stage, version: pack.version, name: ""), known = Mods.added(staged), was = origin(p)?.files ?? []
        try? files.removeItem(at: stage.appending(path: "modrinth.json"))
        let before = try Snapshots.make(p, t("Przed zmianą paczki na \(from.number)", "Before the pack's change to \(from.number)"))
        do {
            var ids: [String: String] = [:]
            for m in Mods.list(staged, .mods) where !m.mod.isEmpty { ids["mods/" + m.file.lastPathComponent] = m.mod }
            let mods = Mods.list(p, .mods), new = Set(ids.values), off = Set(mods.filter { !$0.on }.map(\.mod))
            for path in was where !paths.contains(path) && safe(path) {
                for end in ["", Mods.off] { try? files.removeItem(at: p.dir.appending(path: path + end)) }
            }
            // the same mod in another file, like one the player updated alone: twice it would stop the game
            for m in mods where new.contains(m.mod) && !paths.contains("mods/" + m.id) { try? files.removeItem(at: m.file) }
            // decided before the first file moves: a new world of the pack must not look like the player's halfway
            let moving = tree(stage).filter { !keeps(p.dir, $0) }
            for path in moving {
                let to = p.dir.appending(path: path), closed = p.dir.appending(path: path + Mods.off)
                let away = files.fileExists(atPath: closed.path) && !files.fileExists(atPath: to.path) || off.contains(ids[path] ?? "-")
                try files.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                for old in [to, closed] { try? files.removeItem(at: old) }
                try files.moveItem(at: stage.appending(path: path), to: away ? closed : to)
            }
            var next = p
            if p.loader != pack.loader, !(p.loader == Profile.noHud && pack.loader.isEmpty) { (next.loader, next.loaderVersion) = (pack.loader, "") }
            var now = try Profiles.toVersion(next, pack.version)
            if !pack.loaderVersion.isEmpty {
                now.loaderVersion = pack.loaderVersion
                now = try Profiles.save(now)
            }
            try Mods.learn(now, known)
            try remember(now, PackOrigin(project: from.project, title: from.title, id: from.id, number: from.number, at: from.at, files: paths.sorted()))
            try Hands.save(now, pack.hands.filter { !files.fileExists(atPath: now.dir.appending(path: $0.id).path) })
            if now.packs { try SharedPacks.join(now) }
            return now
        } catch {
            try Snapshots.restore(p, before, keep: false)
            throw error
        }
    }

    /// What the player has of their own and an update never takes: worlds, the game's settings and the servers.
    static func keeps(_ dir: URL, _ path: String) -> Bool {
        let parts = path.split(separator: "/"), files = FileManager.default
        if parts.first == "saves" { return parts.count > 2 && files.fileExists(atPath: dir.appending(path: "saves/" + parts[1]).path) }
        return ["options.txt", "optionsof.txt", "servers.dat"].contains(path) && files.fileExists(atPath: dir.appending(path: path).path)
    }

    private static func safe(_ path: String) -> Bool { !path.split(separator: "/", omittingEmptySubsequences: false).contains { ["..", ".", ""].contains($0) } }

    /// Every file in a folder, by its path from there.
    private static func tree(_ dir: URL) -> [String] {
        let files = FileManager.default
        return ((try? files.subpathsOfDirectory(atPath: dir.path)) ?? []).filter { path in
            var folder: ObjCBool = false
            return files.fileExists(atPath: dir.appending(path: path).path, isDirectory: &folder) && !folder.boolValue
        }
    }

    /// Everything the pack has, in the stage, with the paths of what it put there. What the profile `have` holds already is not downloaded again.
    private static func gather(_ file: URL, _ have: Profile?, _ report: @MainActor @escaping (Double) -> Void) async throws -> (Pack, Set<String>) {
        let files = FileManager.default, stage = Profiles.stage
        try? files.removeItem(at: stage)
        guard let zip = Zip(file), let index = zip.read("modrinth.index.json") ?? zip.read("manifest.json") else {
            throw Problem(t("To nie jest paczka modów z Modrinth (.mrpack) ani z CurseForge (.zip).", "This is not a modpack from Modrinth (.mrpack) or CurseForge (.zip)."))
        }
        let pack: Pack = try await Core.shared.call("pack", String(decoding: index, as: UTF8.self))
        try files.createDirectory(at: stage, withIntermediateDirectories: true)
        let total = pack.files.reduce(0) { $0 + $1.size }, need = total + zip.names.reduce(100 << 20) { $0 + Int64(zip.size($1)) }
        if let room = Storage.room(), room <= need { throw Problem(t("Za mało miejsca: potrzeba \(need >> 20) MB, a wolne jest \(room >> 20) MB.", "Not enough space: \(need >> 20) MB needed, \(room >> 20) MB free.")) }

        var left: [Pack.File] = []
        for one in pack.files {
            let to = stage.appending(path: one.path)
            try files.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            let old = have.flatMap { p in ["", Mods.off].map { p.dir.appending(path: one.path + $0) }.first { (try? Install.sha1($0)) == one.sha1 } }
            if let old { try files.copyItem(at: old, to: to) } else { left.append(one) }
        }
        var done = total - left.reduce(0) { $0 + $1.size }
        try await withThrowingTaskGroup(of: Int64.self) { group in
            var waiting = left.makeIterator()
            func next() {
                guard let one = waiting.next() else { return }
                group.addTask {
                    let part = try await Install.fetch(one.url, one.sha1)
                    defer { try? FileManager.default.removeItem(at: part) }
                    try FileManager.default.moveItem(at: part, to: stage.appending(path: one.path))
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
        for part in pack.parts {
            for name in zip.names where name.hasPrefix(part) && !name.hasSuffix("/") {
                let path = String(name.dropFirst(part.count))
                guard safe(path) else { throw Zip.damaged }
                // what the launcher itself keeps there; a pack has no say in it
                if !["profile.json", "modrinth.json", Self.file, Hands.file, CloudLink.file].contains(path) { try zip.extract(name, to: stage.appending(path: path)) }
            }
        }
        try Mods.settle(Profile(dir: stage, version: pack.version, name: ""), Dictionary(pack.files.filter { !$0.project.isEmpty }.map { ($0.project, $0.path) }) { a, _ in a })
        let brought = Set(pack.files.map(\.path))
        return (pack, Set(tree(stage).filter { $0.hasPrefix("mods/") || brought.contains($0) }))
    }

    private struct Saved: Decodable { let linked: [String], index: String }

    static let content = ["mods", "resourcepacks", "shaderpacks"], config = ["config", "defaultconfigs", "kubejs", "scripts"]

    /// What is in a folder of a profile. Mods that are off, and those every launcher of ours adds by itself, stay home.
    private static func own(_ p: Profile, _ folder: String) -> [(path: String, file: URL)] {
        ((try? FileManager.default.contentsOfDirectory(at: p.dir.appending(path: folder), includingPropertiesForKeys: nil)) ?? []).map { (path: folder + "/" + $0.lastPathComponent, file: $0) }
            .filter { one in let name = one.file.lastPathComponent; return !name.hasPrefix(".") && !name.hasSuffix(Mods.off) && !name.hasPrefix("slashclient-hud") && !name.hasPrefix("fabric-api-") }
    }

    /// Whether a path is left out, by itself or with a folder it is in.
    static func left(_ path: String, _ skip: Set<String>) -> Bool {
        if skip.isEmpty { return false }
        var path = path[...]
        while !skip.contains(String(path)) {
            guard let cut = path.lastIndex(of: "/") else { return false }
            path = path[..<cut]
        }
        return true
    }

    private static func size(_ file: URL) -> Int { file.hasDirectoryPath ? Int(Storage.size(file)) : (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? Int ?? 0 }

    /// What a player can leave out of the copy on the account, by folders, each file with its size; single files are under an empty name.
    static func choices(_ p: Profile) -> [(folder: String, files: [(path: String, size: Int)])] {
        let folders = (content + config).map { d in (folder: d, files: own(p, d).sorted { $0.path.localizedCaseInsensitiveCompare($1.path) == .orderedAscending }.map { (path: $0.path, size: size($0.file)) }) }
        let single = ["options.txt", "servers.dat"].map { (path: $0, size: size(p.dir.appending(path: $0))) }.filter { $0.size > 0 }
        return folders.filter { !$0.files.isEmpty } + [(folder: "", files: single)]
    }

    /// The profile as one file, which the launcher for a PC and for Android open too. Accounts are never in it.
    /// Files and folders named in `without` stay home. A copy for the `cloud` also says which, so another device does not take them for
    /// deleted; it has a folder of its own, for it can go out by itself while the player saves a file.
    static func save(_ p: Profile, worlds: Bool, options: Bool = true, servers: Bool = true, without: Set<String> = [], cloud: Bool = false) async throws -> URL {
        let files = FileManager.default, folder = files.temporaryDirectory.appending(path: cloud ? UUID().uuidString : "export")
        try? files.removeItem(at: folder)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let content = Self.content.flatMap { own(p, $0) }.filter { !left($0.path, without) }
        let whole = content.filter { !$0.file.hasDirectoryPath }
        let list: [Json] = try whole.map { one in
            let data = try Data(contentsOf: one.file, options: .mappedIfSafe)
            return ["path": one.path, "sha1": try Install.sha1(one.file), "sha512": SHA512.hash(data: data).map { String(format: "%02x", $0) }.joined(), "size": data.count]
        }
        let saved: Saved = try await Core.shared.call("savedPack", p.name, p.version, String(decoding: JSONSerialization.data(withJSONObject: list), as: UTF8.self), p.loads)
        let name = p.name.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters)).joined(separator: "_"), to = folder.appending(path: name + ".mrpack")
        let zip = try ZipWriter(to)
        func pack(_ file: URL, _ path: String) throws {
            if file.hasDirectoryPath {
                for one in try files.contentsOfDirectory(at: file, includingPropertiesForKeys: nil) { try pack(one, path + "/" + one.lastPathComponent) }
            } else if file.lastPathComponent != "session.lock", !left(path, without) { try autoreleasepool { try zip.put("overrides/" + path, Data(contentsOf: file, options: .mappedIfSafe)) } }
        }
        for one in content where !saved.linked.contains(one.path) { try pack(one.file, one.path) }
        for name in config + (servers ? ["servers.dat"] : []) + (worlds ? ["saves"] : []) {
            let file = p.dir.appending(path: name)
            var folder: ObjCBool = false
            if files.fileExists(atPath: file.path, isDirectory: &folder) { try pack(URL(filePath: file.path, directoryHint: folder.boolValue ? .isDirectory : .notDirectory), name) }
        }
        // Vulkan is this phone's need, a PC picks for itself
        if options, !without.contains("options.txt"), let options = try? String(contentsOf: Install(profile: p).options, encoding: .utf8) {
            try zip.put("overrides/options.txt", Data(options.components(separatedBy: "\n").filter { !$0.hasPrefix("preferredGraphicsBackend:") }.joined(separator: "\n").utf8))
        }
        if files.fileExists(atPath: p.icon.path) { try pack(p.icon, ".slashclient/icon.png") }
        let parts = ["mods", "resourcepacks", "shaderpacks", "config", "settings"] + (options ? ["options"] : []) + (servers ? ["servers"] : []) + (worlds ? ["worlds"] : [])
        try zip.put(ours, (["format": 1, "parts": parts, "name": p.name, "versionId": p.version, "loader": p.loaderName.lowercased(), "loaderVersion": p.loaderVersion, "icon": p.iconName, "hud": p.hud, "jvmArgs": without.contains(ours) ? "" : travelling(p.java)] as Json).merging(cloud ? ["cloudSkip": without.sorted()] : [:]) { $1 }.data)
        try zip.put("modrinth.index.json", Data(saved.index.utf8))
        try zip.close()
        return to
    }
}
