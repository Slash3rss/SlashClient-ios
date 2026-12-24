import Foundation
import Network

/// What a server says about itself when asked the way the game's own list asks.
struct ServerStatus: Equatable {
    let ping: Int, version: String, players: Int, most: Int
    struct Bad: Error {}

    static func of(_ address: String) async throws -> ServerStatus {
        let typed = address.trimmingCharacters(in: .whitespaces), parts = typed.split(separator: ":", maxSplits: 1)
        guard let name = parts.first.map(String.init) else { throw Bad() }
        var host = name, port = parts.count > 1 ? UInt16(parts[1]) ?? 25565 : 25565
        if parts.count == 1 {
            // "priority weight port name."
            let found = await Task.detached { () -> String? in
                var answer = [CChar](repeating: 0, count: 300)
                return dns_srv("_minecraft._tcp." + name, &answer, answer.count) ? String(cString: answer) : nil
            }.value
            if let f = found?.split(separator: " "), f.count == 4, let p = UInt16(f[2]) { (host, port) = (String(f[3].dropLast()), p) }
        }
        let link = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: port) ?? 25565, using: .tcp)
        link.start(queue: .global())
        // cutting the connection ends whatever waits for it
        let limit = Task {
            try await Task.sleep(for: .seconds(6))
            link.cancel()
        }
        defer {
            limit.cancel()
            link.cancel()
        }
        // "just asking" instead of a version, then 1: the status
        var hello: [UInt8] = [0]
        hello += number(-1)
        hello += number(Int32(host.utf8.count))
        hello += Array(host.utf8)
        hello += [UInt8(port >> 8), UInt8(port & 255), 1]
        try await send(link, packet(hello) + packet([0]))
        var body = try await read(link)
        let kind = try number(&body), size = Int(try number(&body))
        guard kind == 0, size >= 0, size <= body.count else { throw Bad() }
        let json = Json.of(Data(body.prefix(size))), sent = ContinuousClock.now
        guard !json.isEmpty else { throw Bad() }
        // some servers hang up here; the status alone is still useful
        try? await send(link, packet([1, 0, 0, 0, 0, 0, 0, 0, 1]))
        _ = try? await read(link)
        let took = sent.duration(to: .now), players = json.object("players")
        return ServerStatus(
            ping: Int(took.components.seconds * 1000 + took.components.attoseconds / 1_000_000_000_000_000),
            version: (json.object("version")?.text("name") ?? "").replacingOccurrences(of: "§.", with: "", options: .regularExpression), players: players?.int("online") ?? 0, most: players?.int("max") ?? 0)
    }

    private static func send(_ link: NWConnection, _ bytes: [UInt8]) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            link.send(content: Data(bytes), completion: .contentProcessed { if let e = $0 { done.resume(throwing: e) } else { done.resume() } })
        }
    }

    private static func take(_ link: NWConnection, _ n: Int) async throws -> [UInt8] {
        try await withCheckedThrowingContinuation { done in
            link.receive(minimumIncompleteLength: n, maximumLength: n) { data, _, _, error in
                if let data, data.count == n { done.resume(returning: [UInt8](data)) } else { done.resume(throwing: (error as Error?) ?? Bad()) }
            }
        }
    }

    private static func read(_ link: NWConnection) async throws -> ArraySlice<UInt8> {
        var size = 0
        for k in 0..<5 {
            let b = Int(try await take(link, 1)[0])
            size |= (b & 127) << (7 * k)
            if b & 128 == 0 { break }
        }
        guard size > 0, size <= 2 << 20 else { throw Bad() }
        return try await take(link, size)[...]
    }

    static func packet(_ body: [UInt8]) -> [UInt8] { number(Int32(body.count)) + body }

    /// Minecraft's numbers: seven bits in a byte, the smallest first.
    static func number(_ n: Int32) -> [UInt8] {
        var left = UInt32(bitPattern: n), out: [UInt8] = []
        while left > 127 {
            out.append(UInt8(left & 127) | 128)
            left >>= 7
        }
        return out + [UInt8(left)]
    }

    static func number(_ from: inout ArraySlice<UInt8>) throws -> Int32 {
        var n: UInt32 = 0
        for k in 0..<5 {
            guard let b = from.popFirst() else { throw Bad() }
            n |= UInt32(b & 127) << (7 * UInt32(k))
            if b & 128 == 0 { return Int32(bitPattern: n) }
        }
        throw Bad()
    }
}

/// Where a profile's game was last: a server or a world.
enum LastPlace: Equatable {
    case server(String), world(String)

    /// What the game takes to go right there.
    var arguments: [String] {
        switch self {
        case .server(let s): ["--quickPlayMultiplayer", s]
        case .world(let w): ["--quickPlaySingleplayer", w]
        }
    }

    var words: String {
        switch self {
        case .server(let s): t("\(s) · serwer", "\(s) · server")
        case .world(let w): t("\(w) · świat", "\(w) · world")
        }
    }

    /// The last server joined, by the log of the profile's last game, and when.
    /// shortcut: a game that joined nothing starts a new log and the server before it is forgotten; keep it in the profile if players miss it
    static func server(_ dir: URL) -> (String, Date)? {
        let file = dir.appending(path: "logs/latest.log")
        guard let log = try? String(contentsOf: file, encoding: .utf8) else { return nil }
        func time(_ line: Substring) -> Int? {
            guard let m = line.prefixMatch(of: /\[(\d\d):(\d\d):(\d\d)\]/), let h = Int(m.1), let min = Int(m.2), let s = Int(m.3) else { return nil }
            return h * 3600 + min * 60 + s
        }
        var found: (String, Int)?, last = 0
        for line in log.split(whereSeparator: \.isNewline) {
            guard let now = time(line) else { continue }
            last = now
            // right after the thread's name: a chat message with these words is not a join
            guard line.contains("Connecting to "), let m = line.wholeMatch(of: /\[\d\d:\d\d:\d\d\] \[[^\]]*\]: Connecting to ([^,\s]+), (\d+)/) else { continue }
            found = ("\(m.1)" + (m.2 == "25565" ? "" : ":\(m.2)"), now)
        }
        guard let found, Social.isAddress(found.0) else { return nil }
        // the clock in the log may be of another time zone: only how long before its end counts
        return (found.0, Worlds.changed(file).addingTimeInterval(-Double((last - found.1 + 86_400) % 86_400)))
    }

    static func of(_ dir: URL) -> LastPlace? {
        let saves = (try? FileManager.default.contentsOfDirectory(at: dir.appending(path: "saves"), includingPropertiesForKeys: nil)) ?? []
        let worlds = saves.filter { !($0.lastPathComponent.hasPrefix("SlashClient ") && $0.lastPathComponent.hasSuffix("Benchmark")) }.map { ($0.lastPathComponent, Worlds.changed($0.appending(path: "level.dat"))) }.filter { $0.1 > .distantPast }
        let world = worlds.max { $0.1 < $1.1 }
        if let (address, at) = server(dir), at >= world?.1 ?? .distantPast { return .server(address) }
        return world.map { .world($0.0) }
    }
}
