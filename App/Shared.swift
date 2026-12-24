import Foundation

/// The game's settings, servers and saved hotbars common to the profiles that want it, as the launchers for a PC and Android have it.
/// iOS can end the game at any moment, so what was changed in one is taken over when the next game starts, not when it ends.
enum Sync {
    private static let files = FileManager.default, names = ["options.txt", "servers.dat", "hotbar.nbt"]
    static var dir: URL { Profiles.root.appending(path: "Profile/.shared") }

    /// Touched when a profile's files and the common ones were last made the same.
    private static func mark(_ p: Profile) -> URL { p.dir.appending(path: ".slashclient/synced") }
    private static func touch(_ p: Profile) throws { try write(Data(), mark(p)) }
    private static func write(_ data: Data, _ to: URL) throws {
        try files.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: to, options: .atomic)
    }

    /// Before the game of `p` starts: first what was changed in the others since, then all of it for `p`.
    static func before(_ p: Profile) async throws {
        guard p.shared else { return }
        for q in Profiles.visible().filter({ $0.shared && files.fileExists(atPath: mark($0).path) }).sorted(by: { Worlds.changed(Install(profile: $0).options) < Worlds.changed(Install(profile: $1).options) }) {
            // what a benchmark borrowed is not the player's
            try await Weak.giveBack(Install(profile: q))
            let since = Worlds.changed(mark(q))
            for name in names {
                let from = q.dir.appending(path: name), to = dir.appending(path: name)
                if Worlds.changed(from) > since { try copy(name, from, to, q, both: Worlds.changed(to) > since, backup: true) }
            }
            try touch(q)
        }
        // a profile that shares for the first time keeps its own servers next to the common ones
        let first = !files.fileExists(atPath: mark(p).path)
        for name in names {
            let common = dir.appending(path: name), mine = p.dir.appending(path: name)
            if files.fileExists(atPath: common.path) {
                try copy(name, common, mine, p, both: first, backup: first)
                // and the others get those servers
                if first, name == "servers.dat", files.fileExists(atPath: mine.path) { try copy(name, mine, common, p, both: true, backup: true) }
            } else if files.fileExists(atPath: mine.path) { try copy(name, mine, common, p, both: false, backup: false) }
        }
        try touch(p)
    }

    /// `both`: servers that only `to` has stay in it. A file that is empty or cut short never takes the place of a good one.
    private static func copy(_ name: String, _ from: URL, _ to: URL, _ p: Profile, both: Bool, backup: Bool) throws {
        let new = try Data(contentsOf: from), old = try? Data(contentsOf: to)
        guard !new.isEmpty else { return }
        var result = new
        switch name {
        case "options.txt": result = options(new, over: old ?? Data(), keep: Weak.held(p).union(["resourcePacks", "incompatibleResourcePacks"]))
        case "servers.dat":
            guard let list = ServerFile(new) else { return }
            let before = old.flatMap(ServerFile.init)
            if list.servers.isEmpty, before?.servers.isEmpty == false { return }
            if both, let before { result = list.joined(before) }
        default: break
        }
        guard result != old else { return }
        if backup, let old { try write(old, to.appendingPathExtension("bak")) }
        try write(result, to)
    }

    /// The game's `name:value` lines of `new` over those of `old`, except the ones that each profile keeps for itself.
    static func options(_ new: Data, over old: Data, keep: Set<String>) -> Data {
        func lines(_ d: Data) -> [(name: String, line: String)] {
            String(decoding: d, as: UTF8.self).components(separatedBy: .newlines).compactMap { l in l.firstIndex(of: ":").map { (String(l[..<$0]), l) } }
        }
        let top = lines(new).filter { !keep.contains($0.name) }, names = Set(top.map(\.name))
        return Data((lines(old).filter { !names.contains($0.name) } + top).map { $0.line + "\n" }.joined().utf8)
    }
}

/// One folder of resource packs for the profiles that want it; which of them are on, each profile keeps for itself.
enum SharedPacks {
    /// Laid out like a profile, so what works on a profile's packs works on it too.
    static var root: URL { Sync.dir.appending(path: "packs") }
    static var folder: URL { root.appending(path: Kind.packs.folder) }

    /// Where the packs of this profile are.
    static func of(_ p: Profile) -> Profile { p.packs ? Profile(dir: root, version: p.version, name: p.name) : p }

    /// The profile's packs go to the common folder too. Its own stay, so switching it off brings them back; one already there is never replaced.
    static func join(_ p: Profile) throws {
        let files = FileManager.default
        func plain(_ name: String) -> String { name.replacingOccurrences(of: Mods.off, with: "").lowercased() }
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let there = Set(try files.contentsOfDirectory(atPath: folder.path).map(plain)), own = p.dir.appending(path: Kind.packs.folder)
        for name in (try? files.contentsOfDirectory(atPath: own.path)) ?? [] where !name.hasPrefix(".") && !there.contains(plain(name)) {
            // under its own name only when whole
            let part = folder.appending(path: ".new")
            try? files.removeItem(at: part)
            try files.copyItem(at: own.appending(path: name), to: part)
            try files.moveItem(at: part, to: folder.appending(path: name))
        }
    }
}

/// The game's servers.dat, read only as far as needed to put two lists together; every server stays exactly as the game wrote it.
struct ServerFile {
    let servers: [(address: String, bytes: ArraySlice<UInt8>)]
    /// The whole file, and where its list is.
    private let all: [UInt8], list: Range<Int>

    /// nil for a file that is not whole.
    init?(_ data: Data) {
        var r = Reader(all: [UInt8](data)), found: [(address: String, bytes: ArraySlice<UInt8>)] = [], place: Range<Int>?
        do {
            guard try r.byte() == 10 else { return nil }
            _ = try r.text()
            while true {
                let type = try r.byte()
                if type == 0 { break }
                guard try r.text() == "servers", type == 9 else { try r.skip(type); continue }
                let start = r.at, items = try r.byte(), count = try r.int()
                guard count <= 0 || items == 10 else { return nil }
                for _ in 0..<max(0, count) {
                    let from = r.at
                    var address = ""
                    while true {
                        let t = try r.byte()
                        if t == 0 { break }
                        if try r.text() == "ip", t == 8 { address = try r.text() } else { try r.skip(t) }
                    }
                    found.append((Self.key(address), r.all[from..<r.at]))
                }
                place = start..<r.at
            }
        } catch { return nil }
        guard let place else { return nil }
        servers = found
        all = r.all
        list = place
    }

    private static func key(_ address: String) -> String {
        let a = address.trimmingCharacters(in: .whitespaces).lowercased()
        return a.hasSuffix(":25565") ? String(a.dropLast(6)) : a
    }

    /// This list with the servers that only the other one has at its end.
    func joined(_ other: ServerFile) -> Data {
        let mine = Set(servers.map(\.address)), more = other.servers.filter { !$0.address.isEmpty && !mine.contains($0.address) }
        guard !more.isEmpty else { return Data(all) }
        let every = servers + more
        var out = Data(all[..<list.lowerBound])
        out.append(10)
        withUnsafeBytes(of: Int32(every.count).bigEndian) { out.append(contentsOf: $0) }
        for s in every { out.append(contentsOf: s.bytes) }
        out.append(contentsOf: all[list.upperBound...])
        return out
    }

    /// The file with one more server at the end of its list; nil when it is there already.
    static func adding(_ name: String, _ address: String, to old: Data?) throws -> Data? {
        func text(_ s: String) -> [UInt8] { let b = Array(s.utf8.prefix(60_000)); return [UInt8(b.count >> 8), UInt8(b.count & 255)] + b }
        var one: [UInt8] = [10, 0, 0, 9]
        one += text("servers")
        one += [10, 0, 0, 0, 1, 8]
        one += text("ip")
        one += text(address)
        one += [8]
        one += text("name")
        one += text(name)
        one += [0, 0]
        let new = Data(one)
        guard let old, !old.isEmpty else { return new }
        guard let mine = ServerFile(old), let its = ServerFile(new) else { throw Problem(t("Lista serwerów tego profilu jest uszkodzona. Uruchom grę i dodaj serwer w niej.", "This profile's server list is damaged. Start the game and add the server there.")) }
        let both = mine.joined(its)
        return both == old ? nil : both
    }

    /// Puts a server on the game's list of a profile, unless it is there.
    static func add(_ name: String, _ address: String, to p: Profile) throws -> Bool {
        let file = p.dir.appending(path: "servers.dat"), old = try? Data(contentsOf: file)
        let clean = name.replacingOccurrences(of: #"§.|\p{Cc}"#, with: "", options: .regularExpression)
        guard let new = try adding(String(clean.prefix(100)), address, to: old) else { return false }
        if let old { try old.write(to: file.appendingPathExtension("bak"), options: .atomic) }
        try FileManager.default.createDirectory(at: p.dir, withIntermediateDirectories: true)
        try new.write(to: file, options: .atomic)
        return true
    }

    private struct Reader {
        let all: [UInt8]
        var at = 0
        struct End: Error {}

        mutating func take(_ n: Int) throws -> ArraySlice<UInt8> {
            guard n >= 0, n <= all.count - at else { throw End() }
            defer { at += n }
            return all[at..<at + n]
        }
        mutating func byte() throws -> UInt8 { try take(1).first! }
        mutating func int() throws -> Int { Int(Int32(bitPattern: try take(4).reduce(0) { $0 << 8 | UInt32($1) })) }
        mutating func text() throws -> String { String(decoding: try take(try take(2).reduce(0) { $0 << 8 | Int($1) }), as: UTF8.self) }
        mutating func skip(_ type: UInt8, _ deep: Int = 0) throws {
            guard deep < 64 else { throw End() }
            switch type {
            case 1: _ = try take(1)
            case 2: _ = try take(2)
            case 3, 5: _ = try take(4)
            case 4, 6: _ = try take(8)
            case 7: _ = try take(try int())
            case 8: _ = try text()
            case 9:
                let t = try byte(), n = try int()
                // a list of nothing with a count would go on for ever
                guard t != 0 || n <= 0 else { throw End() }
                for _ in 0..<max(0, n) { try skip(t, deep + 1) }
            case 10:
                while true {
                    let t = try byte()
                    if t == 0 { break }
                    _ = try text()
                    try skip(t, deep + 1)
                }
            case 11: _ = try take(try int() * 4)
            case 12: _ = try take(try int() * 8)
            default: throw End()
            }
        }
    }
}
