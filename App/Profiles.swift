import Foundation

/// A game with its own worlds, mods and settings: one folder, which the player sees in the Files app, described by the profile.json in it.
struct Profile: Identifiable, Equatable {
    let dir: URL
    var version: String, name: String
    /// Only marked: the worlds stay on the phone until the player erases them.
    var deleted = false
    /// The uuid of the account that plays it; empty: the one chosen in the launcher.
    var account = ""
    /// The mode for slower phones (Weak).
    var weak = ""
    /// The player's own options for Java, as they were typed (JavaArgs).
    var java = ""
    /// What loads the mods: empty is Fabric with our mod; or "quilt", "neoforge", "forge", `noHud` or `vanilla`.
    var loader = ""
    static let noHud = "nohud", vanilla = "plain", kinds = ["quilt", "neoforge", "forge", noHud, vanilla]
    /// On NeoForge, Forge and Quilt: without our mod; Fabric has `noHud` for that.
    var bare = false
    /// Whether the player wants our mod in this game; Install.withHud knows if there is one for it.
    var hud: Bool { !plain && loader != Self.noHud && (loader.isEmpty || !bare) }
    /// NeoForge and Forge come as a program that makes its own game out of Mojang's.
    var installer: Bool { loader == "neoforge" || loader == "forge" }
    /// Before 1.14 there is no Fabric, so such a game is always the plain one.
    var plain: Bool { loader == Self.vanilla || !installer && Versions.compare(version, "1.14") < 0 }
    /// Its version, when a mod needs another than the launcher's own; empty: that one.
    var loaderVersion = ""
    /// Both as core.js takes them.
    var loads: String { plain ? Self.vanilla : loader == "quilt" || installer ? loader + "-" + loaderVersion : loaderVersion }
    /// The game for which mods are looked for.
    var plays: String { !plain && (loader == "quilt" || installer) ? version + "|" + loader : version }
    var loaderName: String { plain ? "Vanilla" : Self.title(loader) }
    static func title(_ loader: String) -> String { ["quilt": "Quilt", "neoforge": "NeoForge", "forge": "Forge"][loader] ?? "Fabric" }
    /// The game's memory in MB; 0: as in the settings.
    var memory = 0
    /// The block that is its picture, when it has none of its own; empty: grass.
    var block = ""
    static let blocks = ["", "dirt", "stone", "sand", "planks", "log", "diamond-ore", "obsidian", "netherrack"]
    /// The same, as the launchers write it down.
    var iconName: String { FileManager.default.fileExists(atPath: icon.path) ? "custom" : block.isEmpty ? "" : "block:" + block }
    /// In a list: the version, and what runs it when that is not the usual.
    var about: String { "Minecraft \(version)" + (loader.isEmpty || loader == Self.noHud || plain && loader != Self.vanilla ? "" : " " + loaderName) }
    /// The game's settings and servers (Sync) and the folder of resource packs (SharedPacks) common with other profiles.
    var shared = false, packs = false

    /// Its folder never changes, the name can.
    var key: String { dir.path.replacingOccurrences(of: Profiles.root.path + "/", with: "") }
    var id: String { key }
    /// The player's own picture for it, if there is one; in the place the launcher for Android has it.
    var icon: URL { dir.appending(path: ".slashclient/icon.png") }
}

/// There is no list that could break: the folders are the list.
enum Profiles {
    nonisolated(unsafe) static var root = URL.documentsDirectory
    private static var folder: URL { root.appending(path: "Profile") }
    // the same fields as in the launcher for Android
    private struct Saved: Codable { var name, version: String; var deleted: Bool?; var account, weak, java, loader, loaderVersion, icon: String?; var shared, packs, noHud: Bool?; var memory: Int? }

    /// Every profile on the phone, removed ones too.
    static func all() -> [Profile] {
        let files = FileManager.default
        // from before there were profiles, each version had one folder
        let old = ((try? files.contentsOfDirectory(atPath: root.path)) ?? []).filter { $0.hasPrefix("Minecraft ") }.sorted().map { read(root.appending(path: $0), String($0.dropFirst(10))) }
        let new = ((try? files.contentsOfDirectory(atPath: folder.path)) ?? []).compactMap(Int.init).sorted().map { read(folder.appending(path: "\($0)"), nil) }
        return (old + new).compactMap { $0 }
    }

    static func visible() -> [Profile] { all().filter { !$0.deleted } }

    private static func read(_ dir: URL, _ version: String?) -> Profile? {
        let saved = (try? Data(contentsOf: dir.appending(path: "profile.json"))).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        guard let version = saved?.version ?? version else { return nil }
        // it becomes a part of an address and of a file's name
        let number = saved?.loaderVersion ?? "", loader = saved?.loader ?? "", block = blockOf(saved?.icon ?? "")
        return Profile(dir: dir, version: version, name: saved?.name ?? "Minecraft \(version)", deleted: saved?.deleted ?? false, account: saved?.account ?? "", weak: saved?.weak ?? "", java: saved?.java ?? "", loader: Profile.kinds.contains(loader) ? loader : "", bare: saved?.noHud ?? false, loaderVersion: number.wholeMatch(of: /[\w.+-]+/) == nil ? "" : number, memory: max(0, saved?.memory ?? 0), block: block, shared: saved?.shared ?? false, packs: saved?.packs ?? false)
    }

    /// Only a block we have a picture of.
    static func blockOf(_ icon: String) -> String { Profile.blocks.first { icon == "block:" + $0 } ?? "" }

    /// The one to play. A new player gets one with the version whose game is known to work.
    static func current() -> Profile {
        let list = visible(), key = UserDefaults.standard.string(forKey: "profile") ?? "Minecraft " + (UserDefaults.standard.string(forKey: "version") ?? "26.3")
        return list.first { $0.key == key } ?? list.first ?? first("26.3")
    }

    static func choose(_ p: Profile) { UserDefaults.standard.set(p.key, forKey: "profile") }

    static func first(_ version: String) -> Profile {
        let dir = root.appending(path: "Minecraft \(version)"), old = read(dir, version)
        // a removed one comes back with its worlds instead of a second one over it
        return Profile(dir: dir, version: old?.version ?? version, name: old?.name ?? "Minecraft \(version)")
    }

    @discardableResult
    static func save(_ p: Profile) throws -> Profile {
        try FileManager.default.createDirectory(at: p.dir, withIntermediateDirectories: true)
        try JSONEncoder().encode(Saved(name: p.name, version: p.version, deleted: p.deleted, account: p.account, weak: p.weak, java: p.java, loader: p.loader, loaderVersion: p.loaderVersion, icon: p.iconName, shared: p.shared, packs: p.packs, noHud: p.bare, memory: p.memory)).write(to: p.dir.appending(path: "profile.json"), options: .atomic)
        return p
    }

    static func create(_ name: String, _ version: String) throws -> Profile {
        try save(Profile(dir: next(), version: version, name: named(name, version)))
    }

    private static func next() -> URL {
        let last = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).compactMap(Int.init).max() ?? 0
        return folder.appending(path: "\(last + 1)")
    }

    /// Where a profile is being put together; it is not in the list, and the Files app hides it.
    static var stage: URL { folder.appending(path: ".part") }

    /// Makes a profile out of what is in `stage`.
    static func adopt(_ name: String, _ version: String, _ loader: String = "", block: String = "") throws -> Profile {
        // a second copy, or a file taken in twice, gets a number, so they can be told apart
        let wanted = named(name, version), taken = Set(all().map(\.name))
        let free = taken.contains(wanted) ? (2...).lazy.map { "\(wanted) \($0)" }.first { !taken.contains($0) }! : wanted
        let made = try save(Profile(dir: stage, version: version, name: free, loader: loader, block: block)), dir = next()
        try FileManager.default.moveItem(at: stage, to: dir)
        return Profile(dir: dir, version: version, name: made.name, loader: loader, block: block)
    }

    /// A block instead of the player's own picture, which stays among their pictures.
    static func setBlock(_ p: Profile, _ block: String) throws -> Profile {
        if FileManager.default.fileExists(atPath: p.icon.path) {
            _ = IconLibrary.list()
            try FileManager.default.removeItem(at: p.icon)
        }
        var new = p
        new.block = block
        return try save(new)
    }

    static func setIcon(_ p: Profile, _ picture: Data) throws {
        guard let png = Gallery.small(picture, 256)?.pngData() else { throw Problem(t("To nie jest obrazek.", "This is not a picture.")) }
        try FileManager.default.createDirectory(at: p.icon.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png.write(to: p.icon, options: .atomic)
    }

    /// A new profile with the same mods and settings, and the worlds when asked. iOS shares the files' space until one of them changes.
    static func duplicate(_ p: Profile, worlds: Bool) throws -> Profile {
        let files = FileManager.default, left = ["profile.json", CloudLink.file, Snapshots.folder, "backups", "logs", "crash-reports", "screenshots", "clips"] + (worlds ? [] : ["saves"])
        try? files.removeItem(at: stage)
        defer { try? files.removeItem(at: stage) }
        try files.createDirectory(at: stage, withIntermediateDirectories: true)
        for name in try files.contentsOfDirectory(atPath: p.dir.path) where !left.contains(name) { try files.copyItem(at: p.dir.appending(path: name), to: stage.appending(path: name)) }
        var made = try adopt(p.name + t(" (kopia)", " (copy)"), p.version, p.loader, block: p.block)
        made.account = p.account
        made.weak = p.weak
        made.java = p.java
        made.memory = p.memory
        made.loaderVersion = p.loaderVersion
        made.shared = p.shared
        made.packs = p.packs
        return try save(made)
    }

    /// The same profile in another version of the game. Our mod and the Fabric API of the old one go, so the launcher brings those that fit.
    static func toVersion(_ p: Profile, _ version: String) throws -> Profile {
        let mods = p.dir.appending(path: "mods"), files = FileManager.default
        for name in (try? files.contentsOfDirectory(atPath: mods.path)) ?? [] where name.hasPrefix("fabric-api-") || name.hasPrefix("slashclient-hud") { try files.removeItem(at: mods.appending(path: name)) }
        try? files.removeItem(at: Install(profile: p).note)
        var new = p
        new.version = version
        // a chosen one can be only for the version before
        if version != p.version { new.loaderVersion = "" }
        if p.name == "Minecraft \(p.version)" { new.name = "Minecraft \(version)" }
        return try save(new)
    }

    /// The same profile with our mod or without it; it comes or goes at the next start.
    static func toHud(_ p: Profile, _ on: Bool) throws -> Profile {
        var new = p
        new.bare = !on
        return try save(new)
    }

    /// The same profile with other mods. Those for another loader are switched off, or the game would stop at them; returns their names too.
    static func toKind(_ p: Profile, _ loader: String, _ version: String = "") throws -> (Profile, [String]) {
        var new = p
        (new.loader, new.loaderVersion) = (loader, version)
        new = try save(new)
        let off = new.plain ? [] : Mods.list(new, .mods).filter { $0.on && !Mods.fits($0, new) }
        for m in off { try Mods.turn(m, false) }
        return (new, off.map(\.name))
    }

    @discardableResult
    static func rename(_ p: Profile, _ name: String) throws -> Profile {
        var p = p
        p.name = named(name, p.version)
        return try save(p)
    }

    private static func named(_ name: String, _ version: String) -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Minecraft \(version)" : name
    }

    static func delete(_ p: Profile, _ deleted: Bool = true) throws {
        var p = p
        p.deleted = deleted
        try save(p)
    }

    /// For good, with its worlds.
    static func erase(_ p: Profile) throws {
        // first, so an erase that is cut short leaves a removed profile, not a half empty one in the list
        for name in try FileManager.default.contentsOfDirectory(atPath: p.dir.path) where name != "profile.json" { try FileManager.default.removeItem(at: p.dir.appending(path: name)) }
        try FileManager.default.removeItem(at: p.dir)
    }
}
