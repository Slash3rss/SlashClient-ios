import Network
import UIKit

/// The small HTTP server through which SlashClient HUD in the game reaches friends and chat (src/main/bridge.ts on a PC, with
/// the same addresses and answers). The mod never sees the account's token: it has this server's address and a key, and only
/// what is named here can be asked for. Other apps on the phone see the port too, and get nothing without the key.
@MainActor
final class Bridge {
    private(set) static var now: Bridge?

    struct Answer { let status: Int, type: String, data: Data }
    struct Request { let method, url: String, headers: [String: String], body: Data }

    let key = Data((0..<24).map { _ in UInt8.random(in: 0...255) }).base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
    private(set) var port: UInt16 = 0
    private let social: Social, mod: String
    private var account: Account?
    private var playing: Playing
    private var listener: NWListener?
    private var events: [Json] = [], seq = 0
    private var watch: Task<Void, Never>?
    /// When our server last heard which Minecraft player this is.
    private var linked = Date.distantPast
    /// The accounts the player let the game change to.
    private var allowed: Set<String> = []

    init(_ social: Social, _ account: Account?, version: String, mod: String) {
        self.social = social
        self.account = account
        self.mod = mod
        playing = Playing(version: version)
    }

    /// What tells the mod where the launcher is. Never holds the game back: when something fails, it plays without friends.
    static func start(_ install: Install, _ account: Account?) async -> [String] {
        do {
            // the mod asks the server about other players' looks by itself, and reads its address here
            let folder = install.dir.appending(path: "config")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try (["socialUrl": Social.address, "seasonal": Launcher.shared.seasonal] as Json).data.write(to: folder.appending(path: "slashclient-launcher.json"), options: .atomic)
            let b = Bridge(.shared, account, version: install.version, mod: Mods.describe(install.hud, .mods, "")?.version ?? "0")
            try await b.open()
            b.follow(.documentsDirectory.appending(path: "java.log"))
            now = b
            return ["-Dslashclient.bridge=http://127.0.0.1:\(b.port)", "-Dslashclient.bridgeKey=\(b.key)"]
        } catch {
            print("SlashClient bridge: \(error)")
            return []
        }
    }

    func open() async throws {
        listen()
        for _ in 0..<100 where port == 0 { try await Task.sleep(for: .milliseconds(20)) }
        if port == 0 { throw SocialError("offline") }
        social.onLive = { [weak self] in self?.push($0) }
    }

    func close() {
        watch?.cancel()
        listener?.cancel()
        listener = nil
        social.onLive = { _ in }
        social.lan.stop()
        social.playing(nil)
    }

    private func listen() {
        let how = NWParameters.tcp
        how.allowLocalEndpointReuse = true
        how.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port) ?? .any)
        guard let l = try? NWListener(using: how) else { return }
        l.stateUpdateHandler = { [weak self] state in
            MainActor.assumeIsolated {
                guard let self, self.listener === l else { return }
                switch state {
                case .ready: self.port = l.port?.rawValue ?? self.port
                // iOS takes the port from an app that waited in the background; the game knows only that one
                case .failed:
                    l.cancel()
                    self.listener = nil
                    Task { try? await Task.sleep(for: .seconds(1)); if self.listener == nil { self.listen() } }
                default: break
                }
            }
        }
        l.newConnectionHandler = { [weak self] c in
            MainActor.assumeIsolated {
                c.start(queue: .main)
                self?.read(c, Data())
                // another app that only connects and says nothing does not stay for long; the longest answer takes 25 s
                Task { try? await Task.sleep(for: .seconds(90)); c.cancel() }
            }
        }
        listener = l
        l.start(queue: .main)
    }

    private func read(_ c: NWConnection, _ had: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, end, error in
            MainActor.assumeIsolated {
                guard let self else { return c.cancel() }
                let all = had + (data ?? Data())
                if let r = Self.parse(all) {
                    Task {
                        let known = r.headers["authorization"] == "Bearer " + self.key
                        let a = known ? await self.answer(r) : Self.no(401, "unauthorized")
                        let head = "HTTP/1.1 \(a.status) -\r\nContent-Type: \(a.type)\r\nContent-Length: \(a.data.count)\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"
                        c.send(content: Data(head.utf8) + a.data, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in c.cancel() })
                    }
                } else if end || error != nil || all.count > Self.most { c.cancel() } else { self.read(c, all) }
            }
        }
    }

    /// nil until all of it is here.
    nonisolated static func parse(_ data: Data) -> Request? {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let lines = String(decoding: data[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n"), first = lines[0].split(separator: " ")
        guard first.count == 3 else { return nil }
        var headers: [String: String] = [:]
        for l in lines.dropFirst() { if let at = l.firstIndex(of: ":") { headers[l[..<at].lowercased()] = l[l.index(after: at)...].trimmingCharacters(in: .whitespaces) } }
        let size = Int(headers["content-length"] ?? "") ?? 0
        guard size >= 0, data.distance(from: end.upperBound, to: data.endIndex) >= size else { return nil }
        return Request(method: String(first[0]), url: String(first[1]), headers: headers, body: Data(data[end.upperBound...].prefix(size)))
    }

    // ---- news for the game

    func push(_ event: Json) {
        let type = event.text("type")
        guard Self.forwarded.contains(type) else { return }
        // a friend's position comes every 2 seconds: only the newest waits, so they never crowd out messages
        if type == "friend-position" { events.removeAll { $0.text("type") == type && $0.text("from") == event.text("from") } }
        seq += 1
        events = (events + [event.merging(["seq": seq]) { $1 }]).suffix(200)
    }

    /// News after `after`; with none, waits for some. The mod gives up at 35 seconds.
    private func news(_ after: Int) async -> Answer {
        // a launcher started anew counts from 0 again: the game catches up from there
        if after > seq { return Self.ok(["seq": seq, "events": [Json]()]) }
        let end = Date.now.addingTimeInterval(25)
        while after >= seq, end > .now { try? await Task.sleep(for: .milliseconds(150)) }
        return Self.ok(["seq": seq, "events": events.filter { $0.int("seq") > after }])
    }

    // ---- where the player is

    private func follow(_ log: URL) {
        watch = Task { [weak self] in
            var at: UInt64 = 0, rest = ""
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard let self, !Task.isCancelled else { return }
                if let f = try? FileHandle(forReadingFrom: log) {
                    try? f.seek(toOffset: at)
                    // the places are in plain letters: a longer one cut in half does no harm
                    if let new = try? f.read(upToCount: 1 << 20), !new.isEmpty {
                        at += UInt64(new.count)
                        let lines = (rest + String(decoding: new, as: UTF8.self)).components(separatedBy: "\n")
                        rest = String(lines.last!.suffix(4096))
                        for l in lines.dropLast() { self.playing.line(l) }
                    }
                    try? f.close()
                }
                self.social.playing(self.playing.now(self.social.me?.showServer == true))
                // our server learns which Minecraft player this account is now: for the looks, emotes and waypoints
                if !self.social.connected { self.linked = .distantPast } else if let a = self.account, -self.linked.timeIntervalSinceNow > 240 {
                    self.linked = .now
                    // an account that is not this player's: again in a while
                    _ = try? await self.social.call("POST", "/v1/mc/link", a.offline ? ["uuid": a.uuid, "name": a.name, "offline": true] : ["uuid": a.uuid])
                }
            }
        }
    }

    // ---- answers

    private static func json(_ status: Int, _ body: Json) -> Answer { Answer(status: status, type: "application/json; charset=utf-8", data: body.data) }
    private static func ok(_ body: Json = ["ok": true]) -> Answer { json(200, body) }
    private static func no(_ status: Int, _ code: String) -> Answer { json(status, ["error": code]) }
    private static var bad: Answer { no(400, "bad_request") }

    func answer(_ r: Request) async -> Answer {
        let get = r.method == "GET", post = r.method == "POST", path = r.url.components(separatedBy: "?")[0], body = Json.of(r.body)
        do {
            switch (r.method, path) {
            case ("GET", "/state"):
                return Self.ok(["signedIn": social.me != nil, "user": social.me?.raw ?? NSNull(), "connected": social.connected, "status": social.status, "events": Self.forwarded])
            case ("GET", "/events"): return await news(Int(Self.query(r.url)["after"] ?? "") ?? 0)
            case ("GET", "/session"): return try await session(r)
            case ("GET", "/accounts"):
                return Self.ok(["accounts": Launcher.shared.accounts.all.map { ["id": $0.uuid, "name": $0.name, "type": $0.offline ? "offline" : "msa", "current": $0.uuid == account?.uuid] as Json }])
            case ("POST", "/accounts/use"): return try await use(body.text("id"))
            case ("GET", "/skyup-wiki/index"): return try await core("skyupIndex")
            case ("GET", "/skyup-wiki/search"): return try await core("skyupSearch", Self.query(r.url)["q"] ?? "")
            case ("GET", "/mc-wiki/search"), ("GET", "/mc-wiki/article"), ("GET", "/mc-wiki/lookup"):
                let q = Self.query(r.url), lang = q["lang"] ?? ""
                if path.hasSuffix("search") { return try await core("mcSearch", lang, q["q"] ?? "") }
                if path.hasSuffix("article") { return try await core("mcArticle", lang, q["title"] ?? "") }
                let found = try await core("mcLookup", lang, q["id"] ?? "", q["name"] ?? "")
                return found.data == Data("null".utf8) ? Self.no(404, "not_found") : found
            case ("GET", "/gif/still"):
                guard let u = Self.query(r.url)["u"], Gif.fine(u), let url = social.gif(u) else { return Self.no(404, "not_found") }
                let (data, answer) = try await URLSession.shared.data(from: url)
                guard (answer as? HTTPURLResponse)?.statusCode == 200, data.count <= 4 << 20 else { return Self.no(404, "not_found") }
                return Answer(status: 200, type: "application/octet-stream", data: data)
            case ("POST", "/status"):
                let server = body.text("server")
                guard !body.has("server") || Social.isAddress(server) else { return Self.bad }
                playing.detail(server, body.text("detail"))
                return Self.ok()
            case ("POST", "/lan/host"):
                let port = body.int("port"), open = body.has("port")
                guard body.keys.contains("port"), !open || (1...65535).contains(port) else { return Self.bad }
                let world: Json? = body.has("name") ? ["name": String(body.text("name").prefix(64)), "players": max(0, body.int("players")), "max": max(0, body.int("max")), "version": String(body.text("version").prefix(32))] : nil
                social.lan.host(open ? UInt16(port) : nil, world)
                return Self.ok()
            case ("POST", "/lan/join"):
                guard Self.match(#"[\w-]{1,64}"#, body.text("host")) != nil else { return Self.bad }
                return Self.ok(["port": try await social.lan.join(body.text("host"))])
            // the game is the only thing on the screen, and the mod shows this there itself
            case ("POST", "/notify"): return Self.ok()
            // nothing here can say what other apps play: the module stays hidden
            case ("GET", "/spotify/now"): return Self.ok(["available": false])
            case ("POST", "/chat/image"): return try await sendPicture(body)
            default: break
            }
            // the game stretches a picture of a chat over its window
            if get, let id = Self.match(#"/chat/image/([\w-]{22})"#, r.url)?.first { return try await png(social.picture(id), 2560) }
            if get, let m = Self.match(#"/community/image/([\w-]{1,32})/([\w-]{22})"#, r.url) { return try await png(social.picture(m[1], "/v1/communities/\(m[0])/images/"), 2560) }
            if get, let page = Self.match("/skyup-wiki/article/([a-z0-9][a-z0-9-]{0,79})", r.url)?.first { return try await core("skyupArticle", page) }
            if get, let id = Self.match("/(?:skyup|mc)-wiki/image/([0-9a-f]{20})", r.url)?.first {
                let known: String = try await Core.shared.call("wikiPicture", id)
                guard let url = URL(string: known), !known.isEmpty else { return Self.no(404, "not_found") }
                let (data, _) = try await URLSession.shared.data(from: url)
                guard data.count <= 4 << 20 else { throw SocialError("bad_image") }
                return try await png(data, 400)
            }
            if get, let m = Self.match(#"/(clan|community)/logo/([\w-]{1,32})\?v=(\d{1,16})"#, r.url) {
                return Answer(status: 200, type: "image/png", data: try await social.download("/v1/\(m[0] == "clan" ? "clans" : "communities")/\(m[1])/logo.png?v=\(m[2])"))
            }
            // the rest goes to our server with the account's session, when the game may ask for it
            guard Self.allowed.contains(where: { $0.0 == r.method && Self.match($0.1, r.url) != nil }) else { return Self.no(403, "forbidden") }
            let names = Set(body.keys), fine: Bool = switch r.url {
            case _ where !post: true
            // only what is worn: not, say, whether friends see the server
            case "/v1/me": names.isSubset(of: ["cape", "loadout", "character", "own"])
            // names only the player
            case "/v1/friends/requests": names == ["handle"] && Self.match(#"@?[\w.]{1,40}"#, body.text("handle")) != nil
            // on or off: picking friends stays in the launcher
            case "/v1/me/position-sharing": names == ["mode"] && ["off", "all", "some"].contains(body.text("mode"))
            default: true
            }
            guard fine else { return Self.no(403, "forbidden") }
            return Self.ok(try await social.chatCall(r.method, r.url, post ? body : nil, mod))
        } catch let e as SocialError {
            // a short code the mod knows, or a sentence for the player
            var j: Json = ["error": e.code]
            if e.status > 0 { j["status"] = e.status }
            return Self.json(get && (path.hasPrefix("/chat/") || path.hasPrefix("/community/")) ? 404 : 502, j)
        } catch { return Self.no(502, error.localizedDescription) }
    }

    private func core(_ name: String, _ args: String...) async throws -> Answer {
        Answer(status: 200, type: "application/json; charset=utf-8", data: Data(try await Core.shared.text(name, args).utf8))
    }

    /// The only kind of picture the game reads; made aside, so the game does not stop for it.
    private func png(_ data: Data, _ side: Int) async throws -> Answer {
        guard let png = await Task.detached(operation: { Gallery.small(data, side)?.pngData() }).value else { throw SocialError("bad_image") }
        return Answer(status: 200, type: "image/png", data: png)
    }

    /// Another account, picked in the game's menu. Any mod could ask for it, so the player says yes, once for each.
    private func use(_ id: String) async throws -> Answer {
        guard let a = Launcher.shared.accounts.all.first(where: { $0.uuid == id }) else { throw SocialError("no_account") }
        if !allowed.contains(id) {
            guard await Self.asked(a.name) else { throw Problem(t("Nie potwierdzono zmiany konta.", "The change of account was not confirmed.")) }
            allowed.insert(id)
        }
        account = a
        linked = .distantPast
        // the launcher starts the next game with it too
        Launcher.shared.play(as: a)
        return try await session(Request(method: "GET", url: "/session", headers: [:], body: Data()))
    }

    /// Over the game; no answer in time is a no, for the mod waits half a minute.
    private static func asked(_ name: String) async -> Bool {
        var top = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow }?.rootViewController
        while let next = top?.presentedViewController { top = next }
        guard let top else { return false }
        return await withCheckedContinuation { waiting in
            var open = true
            let alert = UIAlertController(title: t("Zmienić konto na \(name)?", "Change the account to \(name)?"), message: t("Gra będzie używać tego konta na serwerach i światach, do których teraz wejdziesz.", "The game will use this account on servers and worlds you join from now on."), preferredStyle: .alert)
            func end(_ yes: Bool) {
                guard open else { return }
                open = false
                waiting.resume(returning: yes)
            }
            alert.addAction(UIAlertAction(title: t("Anuluj", "Cancel"), style: .cancel) { _ in end(false) })
            alert.addAction(UIAlertAction(title: t("Zmień", "Change"), style: .default) { _ in end(true) })
            top.present(alert, animated: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) {
                if open { alert.dismiss(animated: true) }
                end(false)
            }
        }
    }

    private var forced = Date.distantPast

    /// The game's own session, renewed when it is about to end, or when a server refused it.
    private func session(_ r: Request) async throws -> Answer {
        func plain(_ s: String) -> String { s.replacingOccurrences(of: "-", with: "").lowercased() }
        guard var a = account, r.headers["x-slashclient-account"].map({ plain($0) == plain(a.uuid) }) ?? true else { return Self.no(404, "no_game_account") }
        if a.offline { return Self.ok(["type": "offline", "name": a.name, "uuid": a.uuid]) }
        // a server that refuses again and again does not make the phone ask Microsoft each time
        if r.url.hasSuffix("force=1"), -forced.timeIntervalSinceNow > 300 {
            forced = .now
            a = Account(name: a.name, uuid: a.uuid, token: a.token, refresh: a.refresh, expiresAt: 0)
        }
        a = try await Launcher.shared.fresh(a)
        account = a
        return Self.ok(["type": "msa", "name": a.name, "uuid": a.uuid, "accessToken": a.token, "xuid": "", "expiresAt": a.expiresAt])
    }

    /// The path comes from the game, so any mod could name any file: only a picture among a profile's screenshots goes out.
    private func sendPicture(_ j: Json) async throws -> Answer {
        let group = j.has("group"), community = j.has("community"), to = j.text(community ? "community" : group ? "group" : "friend"), channel = j.text("channel")
        guard Self.match(#"[\w-]{1,64}"#, to) != nil, !community || Self.match(#"[\w-]{1,64}"#, channel) != nil else { return Self.bad }
        let file = URL(filePath: j.text("path")).resolvingSymlinksInPath(), folder = file.deletingLastPathComponent().path
        guard Profiles.visible().contains(where: { Install(profile: $0).dir.appending(path: "screenshots").resolvingSymlinksInPath().path == folder }), let data = try? Data(contentsOf: file) else { throw SocialError("not_a_screenshot") }
        if community { return Self.ok(["message": try await social.communities.sendPicture(Room(community: to, channel: channel), data)]) }
        return Self.ok(["message": try await social.sendPicture(to, group, data)])
    }

    private static func query(_ url: String) -> [String: String] {
        Dictionary((URLComponents(string: url)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { $1 }
    }

    /// The parts of a whole text that fits; nil when it does not.
    nonisolated static func match(_ pattern: String, _ text: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: "\\A(?:" + pattern + ")\\z"), let m = re.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return (1..<m.numberOfRanges).map { Range(m.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
    }

    private static let most = 1 << 16

    /// News the game cares about; signing in and keys stay in the launcher.
    static let forwarded = [
        "message", "presence", "friends", "typing", "read", "state", "join", "emote", "achievement", "party", "cosmetics", "lan-own", "lan-ask", "lan-failed",
        "spray", "groups", "group-message", "clan", "message-edit", "message-delete", "group-message-edit", "group-message-delete",
        "wallet", "achievements-summary", "challenge", "challenges-bonus", "communities", "community-message", "community-message-edit",
        "community-message-delete", "community", "community-reaction", "community-pin", "community-poll", "friend-position", "stream",
    ]

    /// What the game may ask our server for: the same list as on a PC.
    private static let allowed: [(String, String)] = [
        ("GET", #"/v1/friends"#),
        ("GET", #"/v1/messages/[\w-]{1,64}(\?(before=\d+&?|limit=\d+&?)*)?"#),
        ("POST", #"/v1/messages/[\w-]{1,64}"#),
        ("POST", #"/v1/messages/[\w-]{1,64}/read"#),
        ("POST", #"/v1/invites/[\w-]{1,64}"#),
        // muting a friend from the game's friends list (on the account, so the launcher follows)
        ("POST", #"/v1/friends/[\w-]{1,64}/mute"#),
        // waypoints shared with friends, and parties (several friends invited at once)
        ("POST", #"/v1/waypoints"#),
        ("GET", #"/v1/parties"#),
        ("POST", #"/v1/parties"#),
        ("POST", #"/v1/parties/[\w-]{1,32}/(accept|decline|leave)"#),
        ("DELETE", #"/v1/parties/[\w-]{1,32}"#),
        ("POST", #"/v1/mc/emote"#),
        // friends on the minimap: the game's position while the player shares it, and the switch for it (only the mode: picking friends stays in the launcher)
        ("POST", #"/v1/mc/position"#),
        ("GET", #"/v1/me/position-sharing"#),
        ("POST", #"/v1/me/position-sharing"#),
        // who may join the player's world open to LAN, and the answer to a friend who asked
        ("GET", #"/v1/me/lan-rules"#),
        ("POST", #"/v1/me/lan-rules"#),
        ("POST", #"/v1/me/lan-answer"#),
        // a spray on a block, for players there with SlashClient
        ("POST", #"/v1/mc/spray"#),
        // the SkyUp fish atlas, for the admin panel only (in parts under the size limit)
        ("POST", #"/v1/mc/fish-atlas"#),
        // the cosmetics menu in the game: what there is, what is worn, and changing it
        ("GET", #"/v1/cosmetics"#),
        ("GET", #"/v1/me"#),
        ("POST", #"/v1/me"#),
        // the player's achievements (the cosmetics menu says how to earn the locked rewards)
        ("GET", #"/v1/achievements"#),
        // sparks from achievements: the balance, and buying a cosmetic with them in the game's menu
        ("GET", #"/v1/wallet"#),
        ("POST", #"/v1/shop/\w{1,64}/buy"#),
        // group chats (clan chats too): reading, writing, a new group, adding friends, leaving
        ("GET", #"/v1/groups"#),
        ("POST", #"/v1/groups"#),
        ("GET", #"/v1/groups/[\w-]{1,32}/messages(\?(before=\d+&?|limit=\d+&?)*)?"#),
        ("POST", #"/v1/groups/[\w-]{1,32}/(messages|read|members|leave)"#),
        // editing one's message for a while, and deleting it (in a group also others', for its moderators) (server 0.9.23+)
        ("POST", #"/v1/messages/[\w-]{1,64}/\d{1,15}/edit"#),
        ("DELETE", #"/v1/messages/[\w-]{1,64}/\d{1,15}"#),
        ("POST", #"/v1/groups/[\w-]{1,32}/messages/\d{1,15}/edit"#),
        ("DELETE", #"/v1/groups/[\w-]{1,32}/messages/\d{1,15}"#),
        // the clan: who is in it and online (managing it stays in the launcher)
        ("GET", #"/v1/clans/mine"#),
        // communities: the list, their chat (read, write, edit and delete one's own or as a moderator, report), members to look at (managing stays in the launcher)
        ("GET", #"/v1/communities/mine"#),
        ("GET", #"/v1/communities/[\w-]{1,32}/channels/[\w-]{1,32}/messages(\?(before=\d+&?|limit=\d+&?)*)?"#),
        ("POST", #"/v1/communities/[\w-]{1,32}/channels/[\w-]{1,32}/(messages|read)"#),
        ("POST", #"/v1/communities/[\w-]{1,32}/channels/[\w-]{1,32}/messages/\d{1,15}/(edit|report|reactions)"#),
        ("DELETE", #"/v1/communities/[\w-]{1,32}/channels/[\w-]{1,32}/messages/\d{1,15}"#),
        ("GET", #"/v1/communities/[\w-]{1,32}/members(\?(offset=\d+&?|limit=\d+&?)*)?"#),
        ("POST", #"/v1/communities/[\w-]{1,32}/notify"#),
        // a vote in a community's poll (server 0.9.30+)
        ("POST", #"/v1/communities/[\w-]{1,32}/channels/[\w-]{1,32}/messages/\d{1,15}/vote"#),
        // friend suggestions (players met recently on the same server): the list, "×", and a friend request to one of them
        ("GET", #"/v1/friends/suggestions(\?limit=\d{1,2})?"#),
        ("POST", #"/v1/friends/suggestions/[\w-]{1,64}/dismiss"#),
        ("POST", #"/v1/friends/requests"#),
        // friend requests to the player, taken or turned down in the game's friends window
        ("POST", #"/v1/friends/requests/[\w-]{1,64}/accept"#),
        ("DELETE", #"/v1/friends/requests/[\w-]{1,64}"#),
        // the Minecraft uuids of players in sight on this server, now and then (the server keeps only SlashClient players)
        ("POST", #"/v1/mc/nearby"#),
    ]
}

/// What friends see the player doing: the place from the game's log, and the words the mod read off the server's tab list.
struct Playing {
    let version: String
    private var kind = "menu", server: String?, since = Date.now
    private var said: (server: String, text: String)?

    init(version: String) { self.version = version }

    /// The address of the server a profile's game was on last, "" when there was none.
    static func last(_ p: Profile) -> String {
        guard let log = try? String(contentsOf: Install(profile: p).dir.appending(path: "logs/latest.log"), encoding: .utf8) else { return "" }
        var now = Playing(version: p.version), found = ""
        for line in log.split(separator: "\n") where line.contains("]: Connecting to ") {
            now.line(String(line))
            if let server = now.server, Social.isAddress(server) { found = server }
        }
        return found
    }

    mutating func line(_ line: String) {
        // words of another player are not a place
        if line.contains("[CHAT]") { return }
        if let at = line.range(of: "]: Connecting to ") {
            let parts = line[at.upperBound...].components(separatedBy: ", ")
            if parts.count > 1 {
                let port = parts[1].prefix(while: \.isNumber)
                go("server", parts[0] + (port == "25565" || port.isEmpty ? "" : ":" + port))
            }
        } else if line.contains("Starting integrated minecraft server") { go("singleplayer", nil) } else if line.range(of: "Stopping server|Disconnected from server|Lost connection", options: [.regularExpression, .caseInsensitive]) != nil { go("menu", nil) }
    }

    private mutating func go(_ kind: String, _ server: String?) {
        guard kind != self.kind || server != self.server else { return }
        self.kind = kind
        self.server = server
        since = .now
    }

    mutating func detail(_ server: String, _ text: String) {
        let clean = text.replacingOccurrences(of: "§.", with: "", options: .regularExpression).replacingOccurrences(of: #"[\p{Cc}\p{Cf}\p{Co}\p{Cn}]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        said = server.isEmpty || clean.isEmpty ? nil : (server, String(clean.prefix(48)).trimmingCharacters(in: .whitespaces))
    }

    /// `detail` only with the player's leave to show the server, and not from the server they just left.
    func now(_ showServer: Bool) -> Json {
        func plain(_ s: String) -> String { String((s.lowercased().hasSuffix(":25565") ? String(s.dropLast(6)) : s).lowercased()) }
        var j: Json = ["kind": kind, "version": version, "server": server ?? NSNull(), "since": Int(since.timeIntervalSince1970 * 1000), "detail": NSNull()]
        if showServer, let server, let said, plain(said.server) == plain(server) { j["detail"] = said.text }
        return j
    }
}
