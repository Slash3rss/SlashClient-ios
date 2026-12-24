import Foundation
import Network

/// Worlds opened to LAN, for friends anywhere (src/main/lan.ts on a PC): each connection of the game goes through our server's
/// relay, so nobody opens a port to the internet. The one who opened the world gets a relay connection for each friend; a
/// friend's game connects to a port on its own phone, which leads through the relay to that world.
@MainActor
final class Lan {
    private unowned let social: Social
    private var world: Json?, port: UInt16?
    private var doors: [String: NWListener] = [:]

    init(_ social: Social) { self.social = social }

    /// The game opened its world, its players changed, or (nil) it closed the world.
    func host(_ port: UInt16?, _ world: Json?) {
        guard port != self.port || world.map(\.data) != self.world.map(\.data) else { return }
        self.port = port
        self.world = world
        tell()
    }

    private func tell() {
        guard let port else { return social.send(["type": "lan", "open": false]) }
        social.send(["type": "lan", "open": true, "world": world.map { $0.merging(["port": Int(port)]) { $1 } } ?? NSNull()])
    }

    /// After connecting to the server anew.
    func say() { if port != nil { tell() } }

    /// A friend joins the world this game opened.
    func accept(_ id: String) {
        guard let port = port.flatMap(NWEndpoint.Port.init), let token = social.token else { return }
        // when the world was closed a moment ago, the server tells the friend after a while
        carry(NWConnection(host: .ipv4(.loopback), port: port, using: Self.tcp()), ["type": "accept", "id": id, "token": token], says: false)
    }

    /// The port on this phone for the game to connect to, to play in the world of `host`.
    func join(_ host: String) async throws -> Int {
        if let door = doors[host], case .ready = door.state, let port = door.port { return Int(port.rawValue) }
        let how = Self.tcp()
        how.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        let door = try NWListener(using: how)
        door.newConnectionHandler = { [weak self] game in
            MainActor.assumeIsolated {
                guard let self, let token = self.social.token else { return game.cancel() }
                self.carry(game, ["type": "join", "host": host, "token": token], says: true)
            }
        }
        doors[host]?.cancel()
        doors[host] = door
        door.start(queue: .main)
        for _ in 0..<100 {
            if case .ready = door.state, let port = door.port { return Int(port.rawValue) }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw SocialError("offline")
    }

    func stop() {
        doors.values.forEach { $0.cancel() }
        doors = [:]
        host(nil, nil)
    }

    private static func tcp() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        return NWParameters(tls: nil, tcp: tcp)
    }

    /// Why a join ends before it starts; anything else is only a lost connection.
    private static let refusals: Set<String> = ["refused", "full", "not_open", "no_answer", "too_many", "daily_limit"]

    private func carry(_ game: NWConnection, _ first: Json, says: Bool) {
        guard let url = URL(string: social.server.replacingOccurrences(of: "http", with: "ws", options: .anchored) + "/v1/lan") else { return }
        let text = String(decoding: first.data, as: UTF8.self)
        // away from the main thread, where the game lives
        Task.detached {
            let reason = await Self.run(game, url, text)
            if says, Self.refusals.contains(reason) { await self.social.onLive(["type": "lan-failed", "reason": reason]) }
        }
    }

    /// The first message says who and what; once the server says "ok", bytes go both ways. Gives the server's reason when that never came.
    // shortcut: a player who gives up before the friend answers is noticed only after the answer; read ahead when friends complain
    nonisolated private static func run(_ game: NWConnection, _ url: URL, _ first: String) async -> String {
        let relay = URLSession.shared.webSocketTask(with: url)
        relay.maximumMessageSize = 8 << 20
        relay.resume()
        game.start(queue: .global(qos: .userInitiated))
        defer {
            relay.cancel(with: .normalClosure, reason: nil)
            game.cancel()
        }
        do {
            try await relay.send(.string(first))
            while true { if case .string(let s) = try await relay.receive(), Json.of(Data(s.utf8)).text("type") == "ok" { break } }
        } catch { return relay.closeReason.map { String(decoding: $0, as: UTF8.self) } ?? "" }
        await withTaskGroup(of: Void.self) { both in
            both.addTask {
                while let data = await read(game) { do { try await relay.send(.data(data)) } catch { return } }
            }
            both.addTask {
                while let m = try? await relay.receive() { if case .data(let d) = m, await !write(game, d) { return } }
            }
            await both.next()
            // the other one ends when both are closed
            relay.cancel(with: .normalClosure, reason: nil)
            game.cancel()
        }
        return ""
    }

    nonisolated private static func read(_ c: NWConnection) async -> Data? {
        await withCheckedContinuation { waiting in c.receive(minimumIncompleteLength: 1, maximumLength: 32 << 10) { data, _, _, _ in waiting.resume(returning: data?.isEmpty == false ? data : nil) } }
    }

    nonisolated private static func write(_ c: NWConnection, _ data: Data) async -> Bool {
        await withCheckedContinuation { waiting in c.send(content: data, completion: .contentProcessed { waiting.resume(returning: $0 == nil) }) }
    }
}
