import Foundation

/// What the player adds to a profile: the name in core.js, the profile's folder it goes to and how its files end.
enum Kind: String, CaseIterable {
    case mods, packs, shaders
    /// They live in one world, so for them the profile is `Mods.within` it.
    case datapacks
    /// Not files in a profile: each one makes a profile (Modpacks).
    case modpacks

    var folder: String {
        switch self {
        case .mods: "mods"
        case .packs: "resourcepacks"
        case .shaders: "shaderpacks"
        case .datapacks: "datapacks"
        case .modpacks: ""
        }
    }
    var end: String { self == .mods ? ".jar" : self == .modpacks ? ".mrpack" : ".zip" }
    var label: String {
        switch self {
        case .mods: t("Mody", "Mods")
        case .packs: t("Paczki zasobów", "Resource packs")
        case .shaders: t("Shadery", "Shaders")
        case .datapacks: t("Datapacki", "Datapacks")
        case .modpacks: t("Modpacki", "Modpacks")
        }
    }
    var sign: String {
        switch self {
        case .mods: Sign.mods
        case .packs: Sign.palette
        case .shaders: Sign.shader
        case .datapacks: Sign.datapack
        case .modpacks: Sign.modpack
        }
    }
}

/// A mod or a pack in a profile.
struct Mod: Identifiable, Equatable {
    let file: URL
    /// What a mod calls itself; a pack has only its file's name.
    let mod: String, name: String, version: String
    /// Whose mod it says it is; empty when that is not known.
    var loaders: Set<String> = []

    var on: Bool { !file.lastPathComponent.hasSuffix(Mods.off) }
    /// The file's name whether it is on or off.
    var id: String { file.lastPathComponent.replacingOccurrences(of: Mods.off, with: "") }
}

struct Found: Decodable, Identifiable { let project, title, text, author, icon: String; let downloads: Int; var id: String { project }; var site: String { project.hasPrefix("cf:") ? "CurseForge" : "Modrinth" } }
/// A file on Modrinth or CurseForge; `replaces` is the hash of the one it is a newer version of. Without `url` the player has to get it from `page`.
struct Extra: Decodable, Identifiable { let project, name, url, sha1: String; let replaces, build, number, at, title, page, folder: String?; let size: Int64?; var id: String { sha1 } }

/// One of the versions of a project; `id` is the site's.
struct Build: Decodable, Identifiable { let id, name, type, date: String; let games: [String] }

/// Mods and packs of one profile. Fabric API and our own mod come with the launcher and are not in the list.
enum Mods {
    static let off = ".disabled"
    private static func ours(_ name: String) -> Bool { name.hasPrefix("fabric-api-") || name.hasPrefix("slashclient-hud") }
    private static let ourMods: Set<String> = ["fabric-api", "fabric", "slashclient-hud", "slashclient_hud"]

    /// A world as the place where files go, for datapacks.
    static func within(_ p: Profile, _ world: URL) -> Profile { Profile(dir: world, version: p.version, name: p.name) }

    /// These projects as a search shows them, without those that are gone.
    static func named(_ projects: [String]) async throws -> [Found] {
        try await Core.shared.call("named", String(decoding: JSONEncoder().encode(projects), as: UTF8.self))
    }

    static func list(_ p: Profile, _ kind: Kind) -> [Mod] {
        guard kind != .modpacks else { return [] }
        let folder = p.dir.appending(path: kind.folder)
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { let name = $0.lastPathComponent.replacingOccurrences(of: off, with: ""); return name.hasSuffix(kind.end) && !ours(name) }
            .map { file in
                let plain = String(file.lastPathComponent.replacingOccurrences(of: off, with: "").dropLast(kind.end.count))
                return describe(file, kind, plain) ?? Mod(file: file, mod: "", name: plain, version: t("nieznany plik", "unknown file"))
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// What the file says about itself; nil when it is not what `kind` says.
    static func describe(_ file: URL, _ kind: Kind, _ plain: String) -> Mod? {
        guard let zip = Zip(file) else { return nil }
        switch kind {
        case .mods:
            let loaders = made(zip)
            guard !loaders.isEmpty else { return nil }
            // some mods write it with line breaks inside texts, which the game forgives; then the file's name has to do
            let about = saidBy(zip).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            return Mod(file: file, mod: about?["id"] as? String ?? plain.lowercased(), name: about?["name"] as? String ?? plain, version: about?["version"] as? String ?? "", loaders: loaders)
        case .packs: return zip.read("pack.mcmeta") == nil ? nil : Mod(file: file, mod: "", name: plain, version: "")
        case .datapacks: return zip.read("pack.mcmeta") == nil || !zip.names.contains { $0.hasPrefix("data/") } ? nil : Mod(file: file, mod: "", name: plain, version: "")
        case .modpacks: return nil
        case .shaders: return zip.names.contains { $0.hasPrefix("shaders/") } ? Mod(file: file, mod: "", name: plain, version: "") : nil
        }
    }

    /// For which loaders a mod is. It can be for a few at once, with a file for each.
    private static func made(_ zip: Zip) -> Set<String> {
        let all = Set([("fabric.mod.json", "fabric"), ("quilt.mod.json", "quilt"), ("META-INF/neoforge.mods.toml", "neoforge"), ("META-INF/mods.toml", "forge")].filter { zip.names.contains($0.0) }.map(\.1))
        // libraries for these two say it only in the jar's manifest
        guard all.isEmpty, let manifest = zip.read("META-INF/MANIFEST.MF"), String(decoding: manifest, as: UTF8.self).contains("FMLModType") else { return all }
        return ["neoforge", "forge"]
    }

    /// Whether the profile's loader takes it. NeoForge at first took mods made for Forge.
    static func fits(_ m: Mod, _ p: Profile) -> Bool {
        let own = p.installer || p.loader == "quilt" ? p.loader : "fabric"
        return m.loaders.isEmpty || m.loaders.contains(own) || own == "quilt" && m.loaders.contains("fabric") || own == "neoforge" && m.loaders.contains("forge") && Versions.compare(p.version, "1.20.5") < 0
    }

    /// A mods.toml, of which only a little is needed: the tables between [[ ]] and in them lines like name = "value".
    static func toml(_ text: String) -> Data? {
        var tables: [(String, [String: String])] = []
        for line in text.components(separatedBy: .newlines).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("[") { tables.append((line, [:])) } else if let m = line.firstMatch(of: /^(\w+)\s*=\s*(?:"([^"]*)"|'([^']*)'|(\w+))/), !tables.isEmpty {
                let value = m.output.2 ?? m.output.3 ?? m.output.4 ?? ""
                if tables[tables.count - 1].1[String(m.output.1)] == nil { tables[tables.count - 1].1[String(m.output.1)] = String(value) }
            }
        }
        let mods = tables.filter { $0.0.hasPrefix("[[mods]]") }.map(\.1)
        guard let first = mods.first, let id = first["modId"], !id.isEmpty else { return nil }
        let needs = tables.filter { $0.0.hasPrefix("[[dependencies") && $0.1["mandatory"] != "false" && ["", "required"].contains(($0.1["type"] ?? "").lowercased()) }.compactMap { $0.1["modId"] }
        let version = first["version"] ?? ""
        // shortcut: which versions it needs is left to the loader; read them when players hit it
        return (["id": id, "name": first["displayName"] ?? id, "version": version.contains("${") ? "" : version, "provides": mods.dropFirst().compactMap { $0["modId"] }, "depends": Dictionary(needs.map { ($0, "*") }) { a, _ in a }] as Json).data
    }

    /// What a mod says about itself in Fabric's way. One only for another loader says the same in its own, and that is written anew.
    private static func saidBy(_ zip: Zip, _ loader: String = "") -> Data? {
        let theirs = ["META-INF/neoforge.mods.toml", "META-INF/mods.toml"].lazy.compactMap { zip.read($0) }.first.flatMap { toml(String(decoding: $0, as: UTF8.self)) }
        if ["neoforge", "forge"].contains(loader), let theirs { return theirs }
        if let json = zip.read("fabric.mod.json") { return json }
        guard let q = zip.read("quilt.mod.json").map(Json.of)?.object("quilt_loader") else { return theirs }
        func ids(_ key: String) -> [String] {
            (q[key] as? [Any] ?? []).compactMap { one -> String? in
                let j = one as? Json
                // with the group before it, as "org.quiltmc:qsl"
                return j?.yes("optional") == true ? nil : (one as? String ?? j?.text("id"))?.components(separatedBy: ":").last
            }
        }
        // shortcut: which versions it needs is left to Quilt; read them when players hit it
        let needs = Dictionary(ids("depends").map { ($0, "*") }) { a, _ in a }
        return (["id": q.text("id"), "name": q.object("metadata")?.text("name") ?? q.text("id"), "version": q.text("version"), "provides": ids("provides"), "depends": needs] as Json).data
    }

    /// The mods that this one does not start without, by their own names.
    static func needs(_ m: Mod, _ loader: String) -> Set<String> {
        guard let json = Zip(m.file).flatMap({ saidBy($0, loader) }) else { return [] }
        return Set((Json.of(json).object("depends") ?? [:]).keys)
    }

    /// All that stops working without these, also through one another.
    static func dependent(_ all: [Mod], _ leaving: [Mod], _ loader: String) -> [Mod] {
        var out: [Mod] = [], next = leaving
        while !next.isEmpty {
            let left = all.filter { $0.on && !leaving.contains($0) && !out.contains($0) }
            // the same mod in another file still does the job
            let gone = Set(next.map(\.mod)).subtracting(left.map(\.mod))
            next = left.filter { !needs($0, loader).isDisjoint(with: gone) }
            out += next
        }
        return out
    }

    static func turn(_ m: Mod, _ on: Bool) throws {
        guard on != m.on else { return }
        try FileManager.default.moveItem(at: m.file, to: m.file.deletingLastPathComponent().appending(path: m.id + (on ? "" : off)))
    }

    static func delete(_ m: Mod) throws { try FileManager.default.removeItem(at: m.file) }

    /// Puts a checked file in the profile, in place of any older one of the same mod and of `old`. Returns its Mod.id.
    @discardableResult
    private static func put(_ p: Profile, _ kind: Kind, _ part: URL, _ mod: Mod, _ name: String, old: String? = nil) throws -> String {
        if kind == .mods, !fits(mod, p) {
            let whose = mod.loaders.sorted().map(Profile.title).joined(separator: ", ")
            throw Problem(t("\(mod.name) to mod dla: \(whose). Ten profil ma \(p.loaderName).", "\(mod.name) is a mod for \(whose). This profile has \(p.loaderName)."))
        }
        let files = FileManager.default, folder = p.dir.appending(path: kind.folder)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let here = list(p, kind), before = here.filter { $0.id == old || kind == .mods && $0.mod == mod.mod }, others = here.filter { !before.contains($0) }.map(\.id)
        var clean = name.replacingOccurrences(of: "\\", with: "/").split(separator: "/").last.map(String.init) ?? ""
        if clean.hasSuffix(kind.end) { clean = String(clean.dropLast(kind.end.count)) }
        clean = clean.replacingOccurrences(of: "[^\\w .+()\\[\\]-]", with: "_", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        if clean.isEmpty || ours(clean) { clean = "\(kind.rawValue)-\(clean)" }
        var key = clean + kind.end, n = 1
        while others.contains(key) { n += 1; key = "\(clean)-\(n)\(kind.end)" }
        // a mod the player switched off stays off after an update
        let to = folder.appending(path: key + (!before.isEmpty && before.allSatisfy { !$0.on } ? off : ""))
        // the new file is in the folder before any old one goes
        let next = folder.appending(path: ".new")
        try? files.removeItem(at: next)
        try files.copyItem(at: part, to: next)
        for m in before { try files.removeItem(at: m.file) }
        try files.moveItem(at: next, to: to)
        // what the copy on the account leaves out is left out in its new version too
        let gone = before.map { "\(kind.folder)/\($0.id)" }
        if var link = CloudLink.of(p), !link.skip.isDisjoint(with: gone) {
            link.skip = link.skip.subtracting(gone).union(["\(kind.folder)/\(key)"])
            try link.save(p)
        }
        return key
    }

    /// Adds a file the player picked.
    static func add(_ p: Profile, _ kind: Kind, _ picked: URL) throws {
        let open = picked.startAccessingSecurityScopedResource()
        defer { if open { picked.stopAccessingSecurityScopedResource() } }
        guard let mod = describe(picked, kind, picked.deletingPathExtension().lastPathComponent) else { throw notOne(kind) }
        guard !ourMods.contains(mod.mod) else { throw Problem(t("\(mod.name) jest już częścią launchera.", "\(mod.name) is already part of the launcher.")) }
        try put(p, kind, picked, mod, picked.lastPathComponent)
    }

    private static func notOne(_ kind: Kind) -> Problem {
        switch kind {
        case .mods: Problem(t("To nie jest mod do Minecrafta Java.", "This is not a mod for Minecraft Java."))
        case .packs: Problem(t("To nie jest paczka zasobów do Minecrafta Java.", "This is not a resource pack for Minecraft Java."))
        case .shaders: Problem(t("To nie jest paczka shaderów.", "This is not a shader pack."))
        case .datapacks: Problem(t("To nie jest datapack do Minecrafta Java.", "This is not a datapack for Minecraft Java."))
        case .modpacks: Problem(t("To nie jest paczka modów z Modrinth (.mrpack) ani z CurseForge (.zip).", "This is not a modpack from Modrinth (.mrpack) or CurseForge (.zip)."))
        }
    }

    // ---- Modrinth

    /// Projects added from here: project -> the mod's own name or the pack's file.
    static func added(_ p: Profile) -> [String: String] { (try? Data(contentsOf: p.dir.appending(path: "modrinth.json"))).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:] }

    static func projects(_ p: Profile) -> Set<String> {
        let here = Set(Kind.allCases.flatMap { kind in list(p, kind).map { kind == .mods ? $0.mod : $0.id } })
        return Set(added(p).filter { here.contains($0.value) }.keys)
    }

    private static func remember(_ p: Profile, _ known: [String: String]) throws { try JSONEncoder().encode(known).write(to: p.dir.appending(path: "modrinth.json"), options: .atomic) }

    /// Adds to what the profile remembers.
    static func learn(_ p: Profile, _ more: [String: String]) throws { try remember(p, added(p).merging(more) { _, new in new }) }

    /// Which of these files (by their hashes) came from CurseForge, with their projects there, for core.js.
    static func curse(_ p: Profile, _ kind: Kind, _ files: [String: Mod]) -> String {
        let from = Dictionary(added(p).filter { $0.key.hasPrefix("cf:") }.map { ($0.value, $0.key) }) { a, _ in a }
        return String(decoding: (files.compactMapValues { from[kind == .mods ? $0.mod : $0.id] } as Json).data, as: UTF8.self)
    }

    /// Files the player got from CurseForge's page go where they were missing; each is known by its hash. Returns how many fitted.
    static func byHand(_ p: Profile, _ picked: [URL]) throws -> Int {
        var fitted = 0
        for file in picked {
            let open = file.startAccessingSecurityScopedResource()
            defer { if open { file.stopAccessingSecurityScopedResource() } }
            let sum = try Install.sha1(file), all = Hands.of(p)
            guard let hand = all.first(where: { $0.sha1 == sum }), let kind = Kind.allCases.first(where: { $0.folder == hand.folder }) else { continue }
            let mod = describe(file, kind, String(hand.name.dropLast(kind.end.count))) ?? Mod(file: file, mod: "", name: hand.name, version: "")
            let key = try put(p, kind, file, mod, hand.name)
            try learn(p, [hand.project: kind == .mods && !mod.mod.isEmpty ? mod.mod : key])
            try Hands.save(p, all.filter { $0.sha1 != sum })
            fitted += 1
        }
        return fitted
    }

    /// After a modpack: takes out the mods the launcher brings itself and remembers the rest; `known` is project -> its file.
    static func settle(_ p: Profile, _ known: [String: String]) throws {
        let folder = p.dir.appending(path: Kind.mods.folder), files = FileManager.default
        var ids: [String: String] = [:]
        for file in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] {
            let name = file.lastPathComponent, mod = describe(file, .mods, name)?.mod
            if ours(name) || ourMods.contains(mod ?? "") { try files.removeItem(at: file) } else { ids["mods/" + name] = mod }
        }
        try remember(p, known.compactMapValues { path in path.hasPrefix("mods/") ? ids[path] : path.split(separator: "/").last.map(String.init) })
    }

    /// Downloads a project (its newest version or the `chosen` one) with the mods it needs, or its newer version, and puts them in place only when all are here. Until then the player has what they had.
    /// Returns what only the player can download; the profile remembers it (Hands).
    @discardableResult
    static func install(_ p: Profile, _ kind: Kind, _ project: String, chosen: String = "", update: (old: Mod, new: Extra)? = nil) async throws -> [Hand] {
        let have = String(decoding: try JSONEncoder().encode(Array(projects(p))), as: UTF8.self)
        var wanted: [Extra] = try await Core.shared.call("pick", project, kind.rawValue, p.plays, have, chosen)
        if let update { wanted = [update.new] + wanted.filter { $0.project != project } }
        var ready: [(extra: Extra, part: URL, mod: Mod)] = []
        defer { for r in ready { try? FileManager.default.removeItem(at: r.part) } }
        let hands = wanted.filter(\.url.isEmpty).map { Hand(project: $0.project, title: $0.title ?? $0.name, name: $0.name, page: $0.page ?? "", folder: kind.folder, sha1: $0.sha1) }
        for extra in wanted where !extra.url.isEmpty {
            let part = try await Install.fetch(extra.url, extra.sha1)
            guard let mod = describe(part, kind, String(extra.name.dropLast(kind.end.count))) else {
                try? FileManager.default.removeItem(at: part)
                throw notOne(kind)
            }
            ready.append((extra, part, mod))
        }
        let here = Set(list(p, .mods).map(\.mod))
        var known = added(p)
        for r in ready {
            if kind == .mods { known[r.extra.project] = r.mod.mod }
            // one the player already has stays the way it is
            if kind == .mods, r.extra.project != project && here.contains(r.mod.mod) || ourMods.contains(r.mod.mod) { continue }
            let key = try put(p, kind, r.part, r.mod, r.extra.name, old: r.extra.project == project ? update?.old.id : nil)
            if kind != .mods { known[r.extra.project] = key }
        }
        try remember(p, known)
        try Hands.add(p, hands)
        return hands
    }

    // ---- whether they fit each other

    struct Trouble: Decodable, Identifiable { let text, missing: String; let stops: Bool; var id: String { text } }
    private struct Jar: Encodable { let file, own: String; let inside: [String] }

    /// What would stop the game, or could, before it is started. A mod can carry others inside.
    static func check(_ p: Profile) async throws -> [Trouble] {
        let files = FileManager.default
        let jars: [Jar] = list(p, .mods).filter(\.on).compactMap { m in
            guard let zip = Zip(m.file), let own = saidBy(zip, p.loader) else { return nil }
            let inside: [String] = zip.names.filter { ($0.hasPrefix("META-INF/jars/") || $0.hasPrefix("META-INF/jarjar/")) && $0.hasSuffix(".jar") }.compactMap { name in
                let part = files.temporaryDirectory.appending(path: UUID().uuidString)
                defer { try? files.removeItem(at: part) }
                try? zip.extract(name, to: part)
                return Zip(part).flatMap { saidBy($0, p.loader) }.map { String(decoding: $0, as: UTF8.self) }
            }
            return Jar(file: m.id, own: String(decoding: own, as: UTF8.self), inside: inside)
        }
        let off = list(p, .mods).filter { !$0.on }.map(\.mod)
        return try await Core.shared.call("modcheck", String(decoding: JSONEncoder().encode(jars), as: UTF8.self), p.version, String(decoding: JSONEncoder().encode(off), as: UTF8.self))
    }

    /// Switches on what the player has, and adds the other missing ones that Modrinth or CurseForge has; gives those they do not.
    static func addMissing(_ p: Profile, _ ids: [String]) async throws -> [String] {
        var left: [String] = []
        for id in ids {
            if let mine = list(p, .mods).first(where: { !$0.on && $0.mod == id }) {
                try turn(mine, true)
                continue
            }
            let project: String = try await Core.shared.call("projectOf", id, p.plays)
            if project.isEmpty { left.append(id) } else { try await install(p, .mods, project) }
        }
        return left
    }

    /// What the profile's mods call these actions, from their files of names.
    static func keyNames(_ p: Profile, _ actions: Set<String>) -> [String: String] {
        var found: [String: String] = [:]
        guard !actions.isEmpty else { return found }
        for m in list(p, .mods) where m.on && found.count < actions.count {
            guard let zip = Zip(m.file) else { continue }
            for lang in [t("pl_pl", "en_us"), "en_us"] {
                for name in zip.names where name.hasPrefix("assets/") && name.hasSuffix("/lang/\(lang).json") {
                    let words = zip.read(name).map(Json.of) ?? [:]
                    for a in actions where found[a] == nil { found[a] = words[a] as? String }
                }
            }
        }
        return found
    }

    /// The mods that make the game faster, as on a PC: Sodium, Lithium, FerriteCore, Entity Culling, ImmediatelyFast; and Mod Menu.
    private static let faster = ["AANobbMI", "gvQqBUqZ", "uXXizFIs", "NNAgCjsB", "5ZwdcRci", "mOgUt4GM"].map { [$0] }
    /// NeoForge and Forge: Sodium or Embeddium (or Rubidium), FerriteCore, ModernFix, Entity Culling, ImmediatelyFast. The first of a few that has a version wins.
    private static func faster(_ p: Profile) -> [[String]] {
        guard p.installer else { return faster }
        return [p.loader == "forge" ? ["sk9rgfiA", "4ZqxOvjD"] : ["AANobbMI", "sk9rgfiA"], ["uXXizFIs"], ["nmDcB62a"], ["NNAgCjsB"], ["5ZwdcRci"]]
    }
    static func missingFaster(_ p: Profile) -> [[String]] { let here = projects(p); return faster(p).filter { here.isDisjoint(with: $0) } }

    /// One without a version for this game is left out. Says how many came.
    static func installFaster(_ p: Profile) async throws -> Int {
        var came = 0
        for some in missingFaster(p) {
            for project in some {
                let builds: [Build] = try await Core.shared.call("versionsOf", project, Kind.mods.rawValue, p.plays)
                guard !builds.isEmpty else { continue }
                try await install(p, .mods, project)
                came += 1
                break
            }
        }
        return came
    }

    /// What in the profile has a newer version, also files added by hand: Modrinth knows them by their hash.
    static func updates(_ p: Profile, _ kind: Kind) async throws -> [(old: Mod, new: Extra)] {
        let files = try Dictionary(list(p, kind).map { (try Install.sha1($0.file), $0) }) { a, _ in a }
        guard !files.isEmpty else { return [] }
        let new: [Extra] = try await Core.shared.call("updates", String(decoding: try JSONEncoder().encode(Array(files.keys)), as: UTF8.self), kind.rawValue, p.plays, curse(p, kind, files))
        return new.compactMap { e in files[e.replaces ?? ""].map { (old: $0, new: e) } }
    }
}
