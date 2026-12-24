import SwiftUI

struct SocialError: LocalizedError {
    let code: String, status: Int, wait: Int
    init(_ code: String, _ status: Int = 0, wait: Int = 0) { self.code = code; self.status = status; self.wait = wait }
    var errorDescription: String? { socialText(code, wait) }
}

/// A friend whose launcher has no key yet: what is sent to them could be read on the server, so the player decides.
struct NoKeys: LocalizedError { var errorDescription: String? { t("Ta osoba ma launcher bez szyfrowania.", "This person's launcher has no encryption.") } }

struct Person: Identifiable, Equatable {
    let id, handle, name, avatar: String
    init(_ j: Json) {
        id = j.text("id")
        handle = j.text("handle")
        name = j.text("name").isEmpty ? handle : j.text("name")
        avatar = j.text("avatar")
    }
}

struct Me: @unchecked Sendable {
    /// As the server gave it, for the game.
    let raw: Json
    let person: Person, showServer: Bool, minecraft: [(uuid: String, name: String)]
    /// When the nick can be changed again; nil when players cannot change it here.
    let nickAt: Date?
    /// What signs in to the account: discord, google, github, microsoft, minecraft.
    let providers: [String]
    var id: String { person.id }
    init(_ j: Json) {
        raw = j
        person = Person(j)
        showServer = j.yes("showServer")
        providers = j["providers"] as? [String] ?? []
        minecraft = j.list("minecraft").map { ($0.text("uuid"), $0.text("name")) }
        nickAt = j.has("handleChangeAt") ? Date(timeIntervalSince1970: Double(j.int("handleChangeAt")) / 1000) : nil
    }
}

struct Friend: Identifiable, @unchecked Sendable {
    let person: Person, muted: Bool, clan: String, rank: Rank?
    /// What they broadcast now, nil when they do not.
    var stream: Json?
    var presence: Json, unread: Int, lastAt: Int
    var id: String { person.id }
    var name: String { person.name }

    init(_ j: Json) {
        person = Person(j)
        muted = j.yes("muted")
        clan = j.text("clan")
        rank = Rank(j.object("badgeRank"))
        stream = j.object("stream")
        presence = j.object("presence") ?? [:]
        unread = j.int("unread")
        lastAt = j.int("lastMessageAt")
    }

    private var activity: Json { presence.object("activity") ?? [:] }
    var offline: Bool { presence.text("status") == "offline" || presence.isEmpty }
    var playing: Bool { !offline && !["", "launcher"].contains(activity.text("kind")) }
    /// The address of the server they play on, when they show it.
    var server: String? { playing && activity.text("kind") == "server" && Social.isAddress(activity.text("server")) ? activity.text("server") : nil }
    /// Their world is open to friends.
    var lan: Bool { !offline && presence.yes("lan") }
    var version: String { activity.text("version").components(separatedBy: " · ")[0] }
    /// Only an address of a channel there: tapping it opens the browser.
    var watch: URL? {
        guard let url = stream?.text("url"), url.range(of: #"^https://(www\.twitch\.tv|kick\.com)/[\w-]{1,40}\z"#, options: .regularExpression) != nil else { return nil }
        return URL(string: url)
    }

    var dot: Color {
        if offline { return .faint }
        if playing { return Color(hex: 0x60A5FA) }
        return statusColor(presence.text("status"))
    }
    /// Those who play first, those who are away last.
    var order: Int { playing ? 0 : offline ? 3 : presence.text("status") == "online" ? 1 : 2 }

    /// What they are doing, in the words the launcher for a PC uses.
    var line: String {
        let status = presence.text("status"), where_ = presence.yes("mobile") ? t(" · na telefonie", " · on the phone") : ""
        if offline { return presence.int("lastSeen") > 0 ? "Offline · \(ago(Date(timeIntervalSince1970: Double(presence.int("lastSeen")) / 1000)))" : "Offline" }
        let game = "Minecraft \(activity.text("version"))".trimmingCharacters(in: .whitespaces), server = activity.text("server"), detail = activity.text("detail")
        switch presence.yes("mobile") ? "" : activity.text("kind") {
        case "server":
            if server.isEmpty { return t("\(game) · na serwerze", "\(game) · on a server") }
            if detail.isEmpty { return t("\(game) · na \(server)", "\(game) · on \(server)") }
            let name = activity.text("serverName").isEmpty ? server : activity.text("serverName")
            return t("Gra na \(name) · \(detail)", "Playing on \(name) · \(detail)")
        case "singleplayer": return presence.yes("lan") ? t("\(game) · świat otwarty w LAN", "\(game) · world open to LAN") : t("\(game) · gra jednoosobowa", "\(game) · singleplayer")
        case "menu": return t("\(game) · w menu", "\(game) · in the menu")
        default:
            if status == "away" || status == "busy" { return statusName(status) + where_ }
            return where_.isEmpty ? t("Dostępny w launcherze", "Online in the launcher") : t("Dostępny na telefonie", "Online on the phone")
        }
    }
}

struct ChatGroup: Identifiable {
    let id, name, owner: String, members: [Person]
    /// A clan's chat: who is in it changes with the clan.
    let clan: Bool
    var unread: Int, lastAt: Int
    init(_ j: Json) {
        id = j.text("id")
        name = j.text("name")
        owner = j.text("owner")
        members = j.list("members").map(Person.init)
        clan = j.has("clan")
        unread = j.int("unread")
        lastAt = j.int("lastMessageAt")
    }
}

/// One line of a conversation. `raw` is as the server gave it: opened again when a key comes later.
struct Message: Identifiable, @unchecked Sendable {
    var raw: Json
    let text: String, sealed, unreadable: Bool
    /// The picture's id, when this phone can open it.
    let picture: String?, w, h: Int
    var id: Int { raw.int("id") }
    var from: String { raw.text("from") }
    var at: Date { Date(timeIntervalSince1970: Double(raw.int("at")) / 1000) }
    var read: Bool { raw.has("readAt") }
    var edited: Bool { raw.int("editedAt") > 0 }
    var deleted: Bool { raw.yes("deleted") }
    var event: Json? { raw.object("event") }
    var invite: Json? { raw.object("invite") }

    var gif: (url: String, moving: String?, shape: Double)? { sealed && !unreadable && !deleted ? Gif.shown(text) : nil }
}

/// The open conversation.
struct Chat {
    let id: String, group: Bool
    var messages: [Message] = []
    /// There are earlier ones on the server.
    var more = false
    var loaded = false
    /// Members of a group whose launchers have no key.
    var cannotRead: [String] = []
    /// How long one's message can be changed; nil on a server that cannot.
    var editTime: Double?
    /// Whose messages the player may delete there besides their own ("all", "members").
    var moderator = ""

    /// Only words can be changed: a picture, an invitation or a GIF is sent anew.
    func canEdit(_ m: Message, _ me: String?) -> Bool {
        guard let editTime, m.from == me, -m.at.timeIntervalSinceNow < editTime, !m.deleted, !m.unreadable, m.event == nil, m.gif == nil else { return false }
        return !["invite", "waypoint", "image", "imageRemoved"].contains(where: m.raw.has)
    }
    // shortcut: a clan's officer is not offered to delete plain members' messages, until the app knows clans
    func canDelete(_ m: Message, _ me: String?) -> Bool { editTime != nil && !m.deleted && m.event == nil && (m.from == me || moderator == "all") }
}

/// What stays on the phone: the session and the chat's keys.
struct SocialKept: Codable, Equatable {
    var token: String?
    var status = "online"
    var key: DeviceKey?
    /// Keys this phone had before (removed on another device): still good for reading.
    var retired: [DeviceKey] = []
    var shares: [Sharing] = []
}

/// The SlashClient account on this phone: the session, friends, chats and sending (src/main/social.ts in the launcher for a PC).
@MainActor @Observable
final class Social {
    static let shared = Social(vault: .phone("social"))
    static let longest = 2000
    static let biggest = 4 << 20 - 64, page = 40

    // ---- what the pages show
    private(set) var signedIn = false
    private(set) var connected = false
    private(set) var me: Me?
    private(set) var friends: [Friend] = []
    private(set) var incoming: [Person] = []
    private(set) var outgoing: [Person] = []
    /// nil on a server that cannot block.
    private(set) var blocked: [Person]?
    private(set) var groups: [ChatGroup] = []
    private(set) var typing: Set<String> = []
    /// Grow when something changes there, and the pages ask anew.
    private(set) var clanNews = 0
    private(set) var partyNews = 0
    private(set) var chat: Chat?
    private(set) var pictures = true
    /// Whether screenshots and clips can be shared by link.
    private(set) var mediaLinks = true
    /// Players have pages of their own.
    private(set) var profiles = true
    /// Where bugs are reported: "site", "discord", or "" for nowhere.
    private(set) var bugs = ""
    /// The website has a page for supporting the project.
    private(set) var support = true
    /// Sparks can be spent.
    private(set) var shop = true
    private(set) var newGroups = true
    /// Offline accounts can have skins of their own.
    private(set) var offlineSkins = true
    var status: String { kept.status }
    var unread: Int { friends.reduce(0) { $0 + ($1.muted ? 0 : $1.unread) } + groups.reduce(0) { $0 + $1.unread } + incoming.count + communities.news }
    @ObservationIgnored private(set) var keys: ChatKeys!
    @ObservationIgnored private var theirs: Communities!
    var communities: Communities { theirs }

    let server: String
    @ObservationIgnored private(set) lazy var logins = Logins(self)
    @ObservationIgnored private let vault: Vault
    /// Set when the phone would not open what is saved: the chat key is in there, so nothing may be written over it.
    @ObservationIgnored private var locked = false
    var kept = SocialKept() {
        didSet {
            guard kept != oldValue, !locked else { return }
            do { try vault.save(JSONEncoder().encode(kept)) } catch { Launcher.shared.message = error.localizedDescription }
        }
    }

    init(vault: Vault, server: String = Social.address) {
        self.server = server
        self.vault = vault
        do { if let data = try vault.load() { kept = try JSONDecoder().decode(SocialKept.self, from: data) } } catch { locked = true }
        signedIn = kept.token != nil
        keys = ChatKeys(self)
        theirs = Communities(self)
    }

    nonisolated static var address: String {
        #if targetEnvironment(simulator)
        if let test = UserDefaults.standard.string(forKey: "server") { return test }
        #endif
        return "https://slashclient.pl"
    }

    /// An address goes to the game as it is, so it must be one.
    nonisolated static func isAddress(_ s: String) -> Bool { s.range(of: #"^[\p{L}\p{N}][\p{L}\p{N}._-]{0,252}(:\d{1,5})?\z"#, options: .regularExpression) != nil }

    var token: String? { kept.token }
    /// Worlds opened to LAN, one's own and friends'.
    @ObservationIgnored private(set) lazy var lan = Lan(self)

    /// This phone's key, made on first use. The private half never leaves the phone.
    var key: DeviceKey {
        if let key = kept.key { return key }
        let new = ChatCrypto.newKey()
        kept.key = new
        return new
    }

    /// The key was removed on another device: a new one, and the old one stays for reading.
    func newKey() async throws {
        kept.retired = Array((kept.retired + [kept.key].compactMap { $0 }).suffix(5))
        kept.key = nil
        users = [:]
        groupKeys = [:]
        try await publishKey()
        try await keys.refresh()
    }

    // ---- requests

    private static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"

    private func http(_ method: String, _ path: String, _ body: Data?, type: String = "application/json", auth: Bool = true, who: String? = nil) async throws -> Data {
        let token = kept.token
        if auth, token == nil { throw SocialError("unauthorized", 401) }
        guard let url = URL(string: server + path) else { throw SocialError("not_found", 404) }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        r.httpMethod = method
        r.setValue(who ?? "app/\(Self.version)", forHTTPHeaderField: "X-SlashClient")
        // without a browser's name the server takes us for an old launcher and hides newer things
        r.setValue("Mozilla/5.0 (iPhone) SlashClientIOS/\(Self.version)", forHTTPHeaderField: "User-Agent")
        if auth, let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            r.httpBody = body
            r.setValue(type, forHTTPHeaderField: "Content-Type")
        }
        guard let (data, answer) = try? await URLSession.shared.data(for: r), let status = (answer as? HTTPURLResponse)?.statusCode else { throw SocialError("offline") }
        if status < 400 { return data }
        // a late answer to an earlier session does not end the present one
        if status == 401, auth, kept.token == token { drop() }
        let j = Json.of(data)
        throw SocialError(j.text("error").isEmpty ? "http_\(status)" : j.text("error"), status, wait: j.int("retryAfter"))
    }

    /// A request to the server with the session; what went wrong comes as a SocialError.
    func call(_ method: String, _ path: String, _ body: Json? = nil, auth: Bool = true, who: String? = nil) async throws -> Json { Json.of(try await http(method, path, body?.data, auth: auth, who: who)) }
    func upload(_ path: String, _ data: Data, _ type: String) async throws -> Json { Json.of(try await http("POST", path, data, type: type)) }
    func download(_ path: String, auth: Bool = true) async throws -> Data { try await http("GET", path, nil, auth: auth) }

    /// What the server writes down about a packed profile.
    private func about(_ name: String, _ version: String, _ loader: String, _ more: [URLQueryItem] = []) -> String {
        var about = URLComponents()
        about.queryItems = [URLQueryItem(name: "name", value: name), URLQueryItem(name: "game", value: version), URLQueryItem(name: "loader", value: loader)] + more
        // a plus would be read as a space
        return "?" + (about.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B")
    }
    private static let packType = "application/x-modrinth-modpack+zip"

    /// Gives a packed profile a code.
    func share(_ pack: Data, _ name: String, _ version: String, _ loader: String = "fabric") async throws -> String {
        try await upload("/v1/profile-shares" + about(name, version, loader), pack, Self.packType).object("share")?.text("code") ?? ""
    }

    /// Puts a packed profile on the account; gives the version it has there now.
    func keep(_ pack: Data, _ p: Profile, _ link: CloudLink, _ force: Bool) async throws -> Int {
        let more = [URLQueryItem(name: "device", value: UIDevice.current.model), URLQueryItem(name: "base", value: String(link.revision))] + (force ? [URLQueryItem(name: "force", value: "1")] : [])
        return Json.of(try await http("PUT", "/v1/cloud-profiles/" + link.id + about(p.name, p.version, p.loaderName.lowercased(), more), pack, type: Self.packType)).object("profile")?.int("revision") ?? 0
    }

    /// The profile under a code, as a file; without an account too.
    func shared(_ code: String) async throws -> URL { try await pack("/v1/profile-shares/\(code)/file", false, t("Nie ma takiego kodu albo już wygasł.", "There is no such code, or it has expired.")) }
    /// The same from the account.
    func fromAccount(_ id: String) async throws -> URL { try await pack("/v1/cloud-profiles/\(id)/file", true, t("Tego profilu nie ma już na koncie.", "This profile is no longer on the account.")) }

    private func pack(_ path: String, _ auth: Bool, _ gone: String) async throws -> URL {
        let to = URL.temporaryDirectory.appending(path: UUID().uuidString + ".mrpack")
        do { try await http("GET", path, nil, auth: auth).write(to: to) } catch let e as SocialError where e.status == 404 { throw Problem(gone) }
        return to
    }

    /// Puts a result on the website and gives its address; without an account too.
    func shareBenchmark(_ result: Json) async throws -> URL {
        do {
            let path = try await call("POST", "/v1/benchmarks", result, auth: false).text("url")
            if path.hasPrefix("/"), let url = URL(string: server + path) { return url }
        } catch let e as SocialError where [404, 503].contains(e.status) { throw Problem(t("Strony z wynikami są teraz wyłączone. Wyślij wynik jako tekst.", "Pages with results are switched off now. Send the result as text.")) }
        throw SocialError("bad_answer")
    }

    /// A log for a bug report; without an account too. Gives its id.
    func sendLog(_ log: String) async throws -> String { Json.of(try await http("POST", "/v1/logs", Data(log.utf8), type: "text/plain; charset=utf-8", auth: signedIn)).text("id") }

    // ---- the session

    /// Signs in as the Minecraft player, or links that player to the account signed in already. The phone "joins" a random
    /// server at Mojang and our server asks Mojang about it, so the Minecraft token never goes to our server.
    func signIn(_ account: Account) async throws {
        guard !locked else { throw Problem(t("iPhone nie otworzył zapisanego klucza czatu. Uruchom aplikację jeszcze raz.", "The iPhone did not open the saved chat key. Start the app again.")) }
        let id = try await call("POST", "/v1/auth/minecraft/start", auth: false).text("serverId")
        var r = URLRequest(url: URL(string: "https://sessionserver.mojang.com/session/minecraft/join")!, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.httpBody = (["accessToken": account.token, "selectedProfile": account.uuid.replacingOccurrences(of: "-", with: ""), "serverId": id] as Json).data
        guard let (_, answer) = try? await URLSession.shared.data(for: r) else { throw SocialError("offline") }
        guard let status = (answer as? HTTPURLResponse)?.statusCode, (200..<300).contains(status) else { throw SocialError("not_verified") }
        let res = try await call("POST", "/v1/auth/minecraft/finish", ["serverId": id, "name": account.name], auth: kept.token != nil)
        if res.yes("linked") { me = Me(res.object("user") ?? [:]) } else { begin(res) }
    }

    #if targetEnvironment(simulator)
    /// Only a server run for tests takes it.
    func signInTest(_ name: String) async throws { begin(try await call("POST", "/v1/auth/dev", ["name": name], auth: false)) }
    #endif

    /// The account after a change that another screen made.
    func became(_ res: Json) { if let user = res.object("user"), user.has("id") { me = Me(user) } }
    func health() async throws -> Json { try await call("GET", "/v1/health", auth: false) }

    func begin(_ res: Json) {
        forget()
        kept.token = res.text("token")
        signedIn = true
        me = Me(res.object("user") ?? [:])
        start()
    }

    func signOut() async {
        // the server forgets it by itself later if this fails
        _ = try? await call("POST", "/v1/auth/logout")
        drop()
    }

    private func drop() {
        kept.token = nil
        forget()
    }

    /// Everything about the account but this phone's keys.
    private func forget() {
        stop()
        keys.reset()
        communities.reset()
        signedIn = false
        me = nil
        friends = []; incoming = []; outgoing = []; blocked = nil; groups = []; typing = []; chat = nil
        users = [:]; seen = [:]; groupKeys = [:]; imageKeys = [:]
        images.removeAllObjects()
    }

    // ---- the live connection

    @ObservationIgnored private var live: Task<Void, Never>?
    @ObservationIgnored private var socket: URLSessionWebSocketTask?
    @ObservationIgnored private var pause: Task<Void, Error>?

    /// Connects when there is a session; safe to call again.
    func start() {
        guard kept.token != nil, live == nil else { return }
        live = Task { await run() }
    }

    func stop() {
        live?.cancel()
        live = nil
        socket?.cancel()
        socket = nil
        pause?.cancel()
        connected = false
    }

    private func run() async {
        var tries = 0
        while !Task.isCancelled, let token = kept.token, let url = URL(string: server.replacingOccurrences(of: "http", with: "ws", options: .anchored) + "/v1/ws") {
            let s = URLSession.shared.webSocketTask(with: url)
            s.maximumMessageSize = 8 << 20
            socket = s
            s.resume()
            do {
                try await s.send(.string(Self.line(["type": "auth", "client": activity == nil ? "app" : "launcher", "version": Self.version, "token": token, "presence": presence])))
                while !Task.isCancelled {
                    guard case .string(let text) = try await s.receive() else { continue }
                    if Task.isCancelled { return }
                    let e = Json.of(Data(text.utf8))
                    if e.text("type") == "ready" {
                        tries = 0
                        connected = true
                    }
                    // one that fails does not end the connection
                    do { try await onEvent(e) } catch { print("SlashClient social: \(error)") }
                }
            } catch {}
            if Task.isCancelled { return }
            connected = false
            tellState()
            // the session is over: signed out elsewhere, or the account is banned
            if [4001, 4003].contains(s.closeCode.rawValue) {
                if kept.token == token { drop() }
                return
            }
            // 1-5 s, then 4 s, 8 s... up to a minute, each a third more or less, so phones do not all come back in one second
            let wait = tries == 0 ? Double.random(in: 1...5) : min(60, 2 * pow(2, Double(tries))) * Double.random(in: 0.7...1.3)
            tries += 1
            let sleep = Task { try await Task.sleep(for: .seconds(wait)) }
            pause = sleep
            _ = await sleep.result
        }
    }

    private static func line(_ j: Json) -> String { String(decoding: j.data, as: UTF8.self) }

    func send(_ j: Json) {
        guard connected, let s = socket else { return }
        Task { do { try await s.send(.string(Self.line(j))) } catch { s.cancel() } }
    }

    /// The app is on the screen again: a waiting try goes now, and writing to a dead connection makes it end sooner.
    func hurry() {
        start()
        pause?.cancel()
        tellPresence()
        if let chat, front { Task { try? await markRead(chat.id, chat.group) } }
    }

    private var presence: Json { ["status": kept.status, "activity": activity ?? NSNull()] }
    private func tellPresence() { send(["type": "presence", "presence": presence]) }

    /// What friends see the player playing; nil outside the game.
    @ObservationIgnored private var activity: Json?

    /// To the server an "app" is a phone in a pocket. With a game this connects like a launcher on a PC, so the start and the
    /// end of a game connect anew.
    func playing(_ now: Json?) {
        let before = activity
        if (before as NSDictionary?) == (now as NSDictionary?) { return }
        activity = now
        if (before == nil) != (now == nil), live != nil {
            stop()
            start()
        } else { tellPresence() }
    }

    /// For the game: what comes from the server, with the messages opened.
    @ObservationIgnored var onLive: (Json) -> Void = { _ in }
    private func tellState() { onLive(["type": "state"]) }

    func setStatus(_ status: String) {
        kept.status = status
        tellState()
        tellPresence()
    }

    func type(to friend: String) { send(["type": "typing", "to": friend]) }

    /// The player sees the launcher: messages of the open chat count as read.
    var front: Bool { UIApplication.shared.applicationState == .active && !Launcher.shared.playing }

    private func onEvent(_ e: Json) async throws {
        let message = e.object("message")
        // a community's messages are not sealed
        if message == nil || e.text("type").hasPrefix("community") { onLive(e) }
        switch e.text("type") {
        case "ready":
            me = Me(e.object("me") ?? [:])
            tellState()
            lan.say()
            Notices.shared.ask()
            // each on its own, so one that fails does not take the rest with it
            let jobs: [() async throws -> Void] = [loadFriends, loadGroups, loadFeatures, publishKey, keys.refresh, communities.load, { if let c = self.chat { try await self.load(c.id, c.group) } }]
            for job in jobs { do { try await job() } catch { print("SlashClient social: \(error)") } }
        case "presence":
            let id = e.text("id"), p = e.object("presence") ?? [:]
            friend(id) { $0.presence = p }
            Notices.shared.presence(id, p, friends.first { $0.id == id })
        case "stream":
            friend(e.text("id")) { $0.stream = e.object("stream") }
            if e.yes("notify"), let f = friends.first(where: { $0.id == e.text("id") }), !f.muted, let s = f.stream {
                Notices.shared.say(.init(tag: "live" + f.id, title: f.name, text: t("nadaje na żywo: ", "is live: ") + (s.text("title").isEmpty ? s.text("category") : s.text("title")), place: "chat", to: [f.id]))
            }
        case "message", "message-edit", "message-delete": if let message { await onMessage(message, false, e) }
        case "group-message", "group-message-edit", "group-message-delete": if let message { await onMessage(message, true, e) }
        case "read":
            let by = e.text("by")
            if by == me?.id {
                friend(e.text("with")) { $0.unread = 0 }
                Notices.shared.read(e.text("with"))
            } else {
                change(by) { c in for i in c.messages.indices where c.messages[i].from != by && !c.messages[i].read { c.messages[i].raw["readAt"] = e["at"] } }
            }
        case "typing":
            let from = e.text("from")
            typing.insert(from)
            typed[from, default: 0] += 1
            let n = typed[from]
            Task {
                try? await Task.sleep(for: .seconds(5))
                if typed[from] == n { typing.remove(from) }
            }
        case "friends":
            for (what, text) in [("request", t("zaprasza Cię do znajomych", "invites you to be friends")), ("accepted", t("przyjmuje Twoje zaproszenie", "accepted your invite"))] {
                if let who = e.object(what).map(Person.init) { Notices.shared.say(.init(tag: what + who.id, title: who.name, text: text)) }
            }
            try await loadFriends()
        case "keys":
            users[e.text("user")] = nil
            groupKeys = [:]
            if e.text("user") == me?.id { try await keys.refresh() }
        case "lan-connect": lan.accept(e.text("id"))
        case "chat-keys", "chat-wraps": try await keys.refresh()
        case "groups":
            groupKeys = [:]
            try await loadGroups()
        case "features": try await loadFeatures()
        case let type where type.hasPrefix("communit"): try await communities.onEvent(type, e)
        case "achievement", "challenge", "challenges-bonus", "achievements-summary", "referral": if let n = Notices.reward(e) { Notices.shared.say(n) }
        case "bug-reply": Notices.shared.say(.init(tag: "bug\(e.int("id"))", title: t("Zgłoszenie #\(e.int("id"))", "Report #\(e.int("id"))"), text: t("Masz nową odpowiedź: ", "You have a new answer: ") + e.text("title"), place: "bug", to: ["\(e.int("id"))"]))
        case "clan":
            if let i = e.object("invite") {
                let by = i.object("by")?.text("name") ?? ""
                Notices.shared.say(.init(tag: "clan", title: i.text("name").isEmpty ? t("Klan", "Clan") : i.text("name"), text: t("\(by) zaprasza Cię do klanu", "\(by) invites you to the clan").trimmingCharacters(in: .whitespaces)))
            }
            clanNews += 1
        case "party": partyNews += 1
        default: break
        }
    }

    @ObservationIgnored private var typed: [String: Int] = [:]

    private func onMessage(_ raw: Json, _ group: Bool, _ e: Json) async {
        guard let me = me?.id else { return }
        let fresh = !e.text("type").hasSuffix("-edit") && !e.text("type").hasSuffix("-delete")
        let from = raw.text("from"), id = group ? raw.text("group") : from == me ? raw.text("to") : from, m = await open(raw, group), here = chat?.id == id
        onLive(e.merging(["message": view(m)]) { $1 })
        change(id) { Self.put(&$0, [m], add: fresh) }
        guard fresh else { return }
        if group, !groups.contains(where: { $0.id == id }) { try? await loadGroups() }
        let seen = here && front, more = from == me || m.event != nil || seen ? 0 : 1
        if group {
            if let i = groups.firstIndex(where: { $0.id == id }) { groups[i].unread += more; groups[i].lastAt = raw.int("at") }
        } else {
            friend(id) { $0.unread += more; $0.lastAt = raw.int("at") }
            typing.remove(from)
        }
        guard from != me, m.event == nil else { return }
        if seen {
            try? await markRead(id, group)
        } else if group {
            guard let g = groups.first(where: { $0.id == id }), let who = g.members.first(where: { $0.id == from }) else { return }
            Notices.shared.say(.init(tag: id, title: g.name, text: who.name + ": " + Notices.short(m), place: "group", to: [id]))
        } else if let f = friends.first(where: { $0.id == id }), !f.muted {
            Notices.shared.say(.init(tag: id, title: f.name, text: Notices.short(m), place: "chat", to: [id]))
        }
    }

    private func friend(_ id: String, _ how: (inout Friend) -> Void) { if let i = friends.firstIndex(where: { $0.id == id }) { how(&friends[i]) } }
    private func change(_ id: String, _ how: (inout Chat) -> Void) { if chat?.id == id { how(&chat!) } }

    // ---- friends

    private func take(_ res: Json) {
        guard res.has("friends") else { return }
        friends = res.list("friends").map(Friend.init)
        Notices.shared.know(friends)
        incoming = res.list("incoming").map(Person.init)
        outgoing = res.list("outgoing").map(Person.init)
        blocked = res.has("blocked") ? res.list("blocked").map(Person.init) : nil
    }

    func loadFriends() async throws { take(try await call("GET", "/v1/friends")) }
    /// Whether they are friends at once, because the other side had asked before.
    func invite(_ nick: String) async throws -> Bool {
        let res = try await call("POST", "/v1/friends/requests", ["handle": nick])
        take(res)
        return res.text("status") == "friends"
    }
    func accept(_ p: Person) async throws { take(try await call("POST", "/v1/friends/requests/\(p.id)/accept")) }
    /// Turns down an invitation, or takes back one's own.
    func decline(_ p: Person) async throws { take(try await call("DELETE", "/v1/friends/requests/\(p.id)")) }
    func blockInvite(_ p: Person) async throws { take(try await call("POST", "/v1/friends/requests/\(p.id)/block")) }
    func remove(_ p: Person) async throws { take(try await call("DELETE", "/v1/friends/\(p.id)")) }
    func block(_ p: Person) async throws { take(try await call("POST", "/v1/friends/\(p.id)/block")) }
    func unblock(_ p: Person) async throws { take(try await call("DELETE", "/v1/friends/blocked/\(p.id)")) }
    func mute(_ p: Person, _ muted: Bool) async throws { take(try await call("POST", "/v1/friends/\(p.id)/mute", ["muted": muted])) }
    /// An invitation to a server, as a message in the chat.
    func inviteToPlay(_ id: String, _ server: String) async throws {
        let m = await open(try await call("POST", "/v1/invites/\(id)", ["server": server]).object("message") ?? [:], false)
        change(id) { Self.put(&$0, [m]) }
    }

    /// `character`: one Minecraft account's own badge in the game. The answer has only what changed.
    func setBadge(_ rank: String, _ character: String?) async throws {
        var body: Json = ["rank": rank]
        if let character { body["character"] = character }
        let new = try await call("POST", "/v1/me/badge", body)
        if let old = me?.raw { take(me: old.merging(new) { $1 }) }
    }

    /// The conversation's pictures before a message, or the newest ones, and what the server says of them.
    func media(_ id: String, _ group: Bool, _ before: Int?) async throws -> ([Message], Json) {
        let j = try await call("GET", (group ? "/v1/groups/\(id)/media" : "/v1/messages/\(id)/media") + (before.map { "?before=\($0)" } ?? ""))
        return (await openAll(j.list("media"), group), j)
    }

    func setShowServer(_ show: Bool) async throws { take(me: try await call("POST", "/v1/me", ["showServer": show])) }
    func setNick(_ nick: String) async throws { take(me: try await call("POST", "/v1/me/handle", ["handle": nick])) }
    private func take(me j: Json) { if j.has("id") { me = Me(j) } }

    /// The longer side and the JPEG quality of pictures to send.
    @ObservationIgnored private var look = (side: 1920, quality: 90)
    @ObservationIgnored private var gifProxy = false
    /// Whose GIFs the server searches; nil when it has none.
    private(set) var gifs: String?

    /// What the server lets players do now, and how big pictures may be.
    func loadFeatures() async throws {
        let j = try await call("GET", "/v1/features", auth: false), f = j.object("features") ?? [:]
        if let p = j.object("pictures") { look = (min(3840, max(640, p.int("maxSide"))), min(100, max(50, p.int("quality")))) }
        pictures = !f.has("chatImages") || f.yes("chatImages")
        mediaLinks = !f.has("media") || f.yes("media")
        bugs = j.text("bugs")
        shop = !f.has("shop") || f.yes("shop")
        support = !f.has("support") || f.yes("support")
        Launcher.shared.seasons = (!f.has("seasonal") || f.yes("seasonal"), !f.has("seasonalPick") || f.yes("seasonalPick"))
        profiles = !f.has("profiles") || f.yes("profiles")
        offlineSkins = !f.has("offlineSkins") || f.yes("offlineSkins")
        newGroups = !f.has("groups") || f.yes("groups")
        let g = try? await call("GET", "/v1/gifs", auth: false)
        gifProxy = g?.yes("proxy") ?? false
        gifs = g?.yes("enabled") == true ? g?.text("provider") : nil
    }

    /// Through our server when it offers that, so GIPHY and Tenor do not see players' addresses.
    func gif(_ url: String) -> URL? {
        guard gifProxy else { return URL(string: url) }
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return URL(string: "\(server)/v1/gifs/media?u=\(url.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")")
    }

    func findGifs(_ kind: String, _ query: String, _ from: String) async throws -> ([Gif], String) {
        func encoded(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "" }
        let j = try await call("GET", "/v1/gifs/search?kind=\(kind)&q=\(encoded(String(query.trimmingCharacters(in: .whitespaces).prefix(50))))&pos=\(encoded(from))")
        return (j.list("results").compactMap { Gif(j.text("provider"), $0) }, j.text("next"))
    }

    func face(_ p: Person) -> URL? {
        if p.avatar.range(of: "^/v1/head/[0-9a-f]{32}$", options: .regularExpression) != nil { return URL(string: server + p.avatar) }
        return p.avatar.range(of: #"^https://(cdn\.discordapp\.com|lh3\.googleusercontent\.com|avatars\.githubusercontent\.com)/"#, options: .regularExpression) != nil ? URL(string: p.avatar) : nil
    }

    // ---- groups

    func loadGroups() async throws { groups = try await call("GET", "/v1/groups").list("groups").map(ChatGroup.init) }
    func newGroup(_ name: String, _ people: Set<String>) async throws -> String {
        let id = try await call("POST", "/v1/groups", ["name": name, "members": Array(people)]).object("group")?.text("id") ?? ""
        try await loadGroups()
        return id
    }
    func addMembers(_ g: ChatGroup, _ people: Set<String>) async throws { _ = try await call("POST", "/v1/groups/\(g.id)/members", ["members": Array(people)]); try await loadGroups() }
    func removeMember(_ g: ChatGroup, _ p: Person) async throws { _ = try await call("DELETE", "/v1/groups/\(g.id)/members/\(p.id)"); try await loadGroups() }
    func renameGroup(_ g: ChatGroup, _ name: String) async throws { _ = try await call("POST", "/v1/groups/\(g.id)/name", ["name": name]); try await loadGroups() }
    func leave(_ g: ChatGroup) async throws { _ = try await call("POST", "/v1/groups/\(g.id)/leave"); try await loadGroups() }

    // ---- keys of the people one writes with

    private struct Keys { let at = Date.now, list: [(user: String, device: PublicDevice)] }
    @ObservationIgnored private var users: [String: Keys] = [:]
    @ObservationIgnored private var groupKeys: [String: Keys] = [:]
    /// Every key seen for a player: a message is checked against its sender's keys, also of devices removed since.
    @ObservationIgnored private var seen: [String: Set<String>] = [:]

    private func keysIn(_ user: String?, _ res: Json) -> Keys { Keys(list: res.list("keys").map { (user ?? $0.text("user"), PublicDevice(device: $0.text("device"), pub: $0.text("pub"))) }) }

    private func keysOf(_ user: String) async throws -> [PublicDevice] {
        if let k = users[user], -k.at.timeIntervalSinceNow < 300 { return k.list.map(\.device) }
        let res = try await call("GET", "/v1/keys/\(user)"), k = keysIn(user, res)
        seen[user, default: []].formUnion(k.list.map(\.device.pub) + (res["past"] as? [String] ?? []))
        users[user] = k
        return k.list.map(\.device)
    }

    private func keysOfGroup(_ group: String) async throws -> [(user: String, device: PublicDevice)] {
        if let k = groupKeys[group], -k.at.timeIntervalSinceNow < 60 { return k.list }
        let k = keysIn(nil, try await call("GET", "/v1/groups/\(group)/keys"))
        groupKeys[group] = k
        return k.list
    }

    /// nil when they could not be fetched now: then a message is not called unverified for that.
    private func senders(_ user: String) async -> Set<String>? {
        for _ in 0..<2 where (try? await keysOf(user)) != nil { return seen[user] ?? [] }
        return nil
    }

    /// For handing the history over: who is not a friend any more has no keys to check with.
    func sendersOrNone(_ user: String) async throws -> Set<String> {
        do {
            _ = try await keysOf(user)
            return seen[user] ?? []
        } catch let e as SocialError where e.status == 403 || e.status == 404 { return [] }
    }

    private func publishKey() async throws {
        let k = key
        do {
            _ = try await call("POST", "/v1/keys", ["device": k.device, "pub": k.publicKey, "name": "SlashClient iOS · \(UIDevice.current.model)"])
            keys.revoked = false
        } catch let e as SocialError where e.code == "device_revoked" { keys.revoked = true }
    }

    /// More messages of the open conversation can be read now.
    func openAgain() async {
        guard let c = chat else { return }
        let again = await openAll(c.messages.map(\.raw), c.group)
        change(c.id) { Self.put(&$0, again, add: false) }
    }

    // ---- messages

    @ObservationIgnored private var imageKeys: [String: ImageKey] = [:]

    private func open(_ raw: Json, _ group: Bool) async -> Message { await openAll([raw], group)[0] }

    private func openAll(_ raw: [Json], _ group: Bool) async -> [Message] {
        // a group's messages are not checked for who sent them, as on a PC
        var from: [String: Set<String>] = [:]
        if !group { for user in Set(raw.map { $0.text("from") }) { from[user] = await senders(user) } }
        return raw.map { open($0, group, from[$0.text("from")]) }
    }

    private func open(_ raw: Json, _ group: Bool, _ senders: Set<String>?) -> Message {
        let from = raw.text("from"), aad = group ? "group:\(raw.text("group"))|\(from)" : "\(from)|\(raw.text("to"))"
        func read(_ text: String, _ field: String) -> Opened? {
            guard ChatCrypto.isEncrypted(text) else { return nil }
            let ref = Ref(kind: group ? "g" : "m", id: raw.int("id"), field: field)
            if let senders { return keys.openVerified(text, aad, from, senders, ref) }
            return keys.open(text, aad, ref).map { Opened(text: $0, verified: true) }
        }
        let image = raw.object("image")
        // a picture whose key is not surely the friend's stays closed
        var k: ImageKey?, id: String?
        if let image, let got = read(image.text("key"), "image"), got.verified, image.text("id").range(of: "^[A-Za-z0-9_-]{22}$", options: .regularExpression) != nil {
            k = ChatCrypto.parseKey(got.text)
            id = k == nil ? nil : image.text("id")
        }
        if let k, let id { imageKeys[id] = k }
        let text = raw.text("text"), sealed = ChatCrypto.isEncrypted(text), got = read(text, "text"), shown: String
        if let removed = raw.object("imageRemoved") {
            shown = removed.yes("expired") ? t("Zdjęcie wygasło i zniknęło z serwera.", "The picture expired and is gone from the server.") : t("Zdjęcie usunięte", "Picture deleted")
        } else if !sealed { shown = text } else if let got { shown = (got.verified ? "" : t("[Nie można potwierdzić nadawcy] ", "[Sender cannot be confirmed] ")) + got.text } else {
            shown = t("Wiadomość zaszyfrowana dla innego urządzenia.", "Message encrypted for another device.")
        }
        return Message(raw: raw, text: shown, sealed: sealed, unreadable: sealed && got == nil || image != nil && k == nil, picture: id, w: k?.w ?? 0, h: k?.h ?? 0)
    }

    /// Messages put into a conversation in the order they were sent; a change of one that is not there changes nothing.
    private static func put(_ c: inout Chat, _ new: [Message], add: Bool = true) {
        var have = Dictionary(uniqueKeysWithValues: c.messages.map { ($0.id, $0) })
        for m in new where add || have[m.id] != nil { have[m.id] = m }
        c.messages = have.values.sorted { $0.id < $1.id }
    }

    private func path(_ id: String, _ group: Bool) -> String { group ? "/v1/groups/\(id)/messages" : "/v1/messages/\(id)" }

    func openChat(_ id: String, _ group: Bool) async throws {
        if chat?.id != id { chat = Chat(id: id, group: group) }
        try await load(id, group)
        guard group else { return }
        let can = Set(try await keysOfGroup(id).map(\.user)), names = groups.first { $0.id == id }?.members.filter { !can.contains($0.id) && $0.id != me?.id }.map(\.name) ?? []
        change(id) { $0.cannotRead = names }
    }

    func closeChat() { chat = nil }

    /// The newest page, also after a break in the connection: the server does not repeat what came meanwhile.
    private func load(_ id: String, _ group: Bool) async throws {
        let res = try await call("GET", "\(path(id, group))?limit=\(Self.page)"), page = await openAll(res.list("messages"), group), whole = page.count == Self.page
        change(id) { c in
            // more came than one page: what was shown before goes, so no gap is left between
            let gap = whole && !c.messages.isEmpty && page[0].id > c.messages.last!.id
            if gap { c.messages = [] }
            Self.put(&c, page)
            if !c.loaded || gap { c.more = whole }
            c.loaded = true
            c.editTime = res.has("editWindowMs") ? Double(res.int("editWindowMs")) / 1000 : nil
            c.moderator = res.text("moderator")
        }
        if front { try await markRead(id, group) }
    }

    func older() async throws {
        guard let c = chat, let first = c.messages.first else { return }
        let page = await openAll(try await call("GET", "\(path(c.id, c.group))?limit=\(Self.page)&before=\(first.id)").list("messages"), c.group)
        change(c.id) {
            Self.put(&$0, page)
            $0.more = page.count == Self.page
        }
    }

    func markRead(_ id: String, _ group: Bool) async throws {
        _ = try await call("POST", (group ? "/v1/groups/" : "/v1/messages/") + id + "/read")
        if group { if let i = groups.firstIndex(where: { $0.id == id }) { groups[i].unread = 0 } } else { friend(id) { $0.unread = 0 } }
    }

    /// Seals texts for everyone who should read them, with one look at their keys. Never gives a text back open.
    private func sealer(_ id: String, _ group: Bool) async throws -> (String) throws -> String {
        guard let me = me?.id else { throw SocialError("offline") }
        let own = key
        var devices = [PublicDevice(device: own.device, pub: own.publicKey)]
        let others: [PublicDevice]
        if group { others = try await keysOfGroup(id).map(\.device) } else {
            let theirs = try await keysOf(id)
            if theirs.isEmpty { throw NoKeys() }
            others = try await theirs + keysOf(me)
        }
        for d in others where !devices.contains(where: { $0.device == d.device }) { devices.append(d) }
        let aad = group ? "group:\(id)|\(me)" : "\(me)|\(id)", all = devices
        return { try ChatCrypto.encrypt($0, own, all, aad) }
    }

    private static func check(_ text: String) throws {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { throw SocialError("empty") }
        if text.utf16.count > longest { throw SocialError("too_long") }
    }

    /// Throws NoKeys for a friend who cannot read encrypted messages; `open` sends as it is, once the player said so.
    func send(_ id: String, _ group: Bool, _ text: String, open: Bool = false) async throws {
        try Self.check(text)
        let body: String
        do { body = try await sealer(id, group)(text) } catch let e as NoKeys { if open { body = text } else { throw e } }
        try await post(id, group, ["text": body])
    }

    // ---- the game

    /// A message as the game reads it: opened.
    private func view(_ m: Message) -> Json {
        var j = m.raw
        j["text"] = m.text
        if let image = m.raw.object("image") { j["image"] = m.picture == nil ? ["id": image.text("id"), "unreadable": true] as Json : ["id": image.text("id"), "w": m.w, "h": m.h] }
        return j
    }

    /// The game's request: what it writes is sealed on the way out, and what it reads is opened on the way in. `mod` is its
    /// version: by it the server tells which cosmetics the game can draw.
    func chatCall(_ method: String, _ path: String, _ body: Json?, _ mod: String) async throws -> Json {
        let who = "mod/" + mod
        // a community's chat is on the server as it is
        if path.hasPrefix("/v1/communities") { return try await call(method, path, body, who: who) }
        let to = Bridge.match(#"/v1/(messages|groups)/([\w-]+)(?:[/?].*)?"#, path), group = to?[0] == "groups", id = to?[1] ?? ""
        var body = body
        if method == "POST", to != nil, let text = body?["text"] as? String {
            try Self.check(text)
            // to a friend who cannot read it, it does not go out open: the player is asked about that only in the launcher
            body?["text"] = try await sealer(id, group)(text)
        }
        var res = try await call(method, path, body, who: who)
        if path == "/v1/me" { take(me: res) }
        // an invitation taken or a friend muted in the game shows here too
        if path.hasPrefix("/v1/friends") { take(res) }
        if to != nil, path.hasSuffix("/read") { if group { if let i = groups.firstIndex(where: { $0.id == id }) { groups[i].unread = 0 } } else { friend(id) { $0.unread = 0 } } }
        if res["messages"] is [Json] { res["messages"] = await openAll(res.list("messages"), group).map(view) }
        if let m = res.object("message"), m.has("from") { res["message"] = view(await open(m, m.has("group"))) }
        return res
    }

    @discardableResult private func post(_ id: String, _ group: Bool, _ body: Json) async throws -> Json {
        let m = await open(try await call("POST", path(id, group), body).object("message") ?? [:], group)
        change(id) { Self.put(&$0, [m]) }
        return view(m)
    }

    /// The new words, sealed like the old ones: what was encrypted never goes out open.
    func edit(_ c: Chat, _ m: Message, _ text: String) async throws {
        try Self.check(text)
        let body: String
        do { body = try await sealer(c.id, c.group)(text) } catch let e as NoKeys { if m.sealed { throw e } else { body = text } }
        try await replace(c, "POST", "\(m.id)/edit", ["text": body])
    }

    func delete(_ c: Chat, _ m: Message) async throws { try await replace(c, "DELETE", "\(m.id)", nil) }

    private func replace(_ c: Chat, _ method: String, _ what: String, _ body: Json?) async throws {
        let new = await open(try await call(method, "\(path(c.id, c.group))/\(what)", body).object("message") ?? [:], c.group)
        change(c.id) { Self.put(&$0, [new], add: false) }
    }

    /// Only the picture: the message stays and says it is gone.
    func deletePicture(_ c: Chat, _ m: Message) async throws { _ = try await call("DELETE", "\(path(c.id, c.group))/\(m.id)/image") }

    /// Made anew, so where and when it was taken stays on the phone.
    @discardableResult func sendPicture(_ id: String, _ group: Bool, _ data: Data) async throws -> Json {
        let (image, jpeg) = try self.jpeg(data, await most(id, group))
        let seal = try await sealer(id, group), (blob, key) = try ChatCrypto.sealImage(jpeg, Int(image.size.width), Int(image.size.height))
        let up = Json.of(try await http("POST", group ? "/v1/groups/\(id)/images" : "/v1/images/\(id)", blob, type: "application/octet-stream")).text("id")
        images.setObject(jpeg as NSData, forKey: up as NSString, cost: jpeg.count)
        // the text is what an older launcher shows instead
        return try await post(id, group, ["text": seal(t("[Zrzut ekranu]", "[Screenshot]")), "image": ["id": up, "key": seal(ChatCrypto.keyText(key))] as Json])
    }

    /// A group's founder and the server's admin can allow only smaller pictures there; less what encryption adds.
    func most(_ id: String, _ group: Bool) async -> Int {
        guard group, let most = try? await call("GET", "/v1/groups/\(id)/media?limit=1").object("limits")?.int("maxBytes"), most > 64 else { return Self.biggest }
        return min(Self.biggest, most - 64)
    }

    /// A photo as big as the server lets it be, and of at most this many bytes.
    func jpeg(_ data: Data, _ most: Int) throws -> (image: UIImage, data: Data) {
        guard let image = Gallery.small(data, look.side) else { throw Problem(t("Nie udało się odczytać tego zdjęcia.", "This picture could not be read.")) }
        guard let jpeg = ([look.quality] + [80, 70, 55, 35].filter { $0 < look.quality }).lazy.compactMap({ image.jpegData(compressionQuality: Double($0) / 100) }).first(where: { $0.count <= most }) else { throw SocialError("too_large") }
        return (image, jpeg)
    }

    /// The middle of a picture as a logo: 64 by 64, as the server takes it.
    static func logo(_ data: Data) throws -> Data {
        guard let image = Gallery.small(data, 256), image.size.width > 0, image.size.height > 0 else { throw Problem(t("Nie udało się odczytać tego zdjęcia.", "This picture could not be read.")) }
        let format = UIGraphicsImageRendererFormat(), by = 64 / min(image.size.width, image.size.height), w = image.size.width * by, h = image.size.height * by
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 64, height: 64), format: format).pngData { _ in image.draw(in: CGRect(x: (64 - w) / 2, y: (64 - h) / 2, width: w, height: h)) }
    }

    /// Pictures opened lately, so scrolling does not download them again.
    @ObservationIgnored private let images = { let c = NSCache<NSString, NSData>(); c.totalCostLimit = 32 << 20; return c }()

    /// A picture that is not encrypted, from a community.
    func picture(_ id: String, _ path: String) async throws -> Data {
        if let have = images.object(forKey: id as NSString) { return have as Data }
        let data = try await http("GET", path + id, nil)
        images.setObject(data as NSData, forKey: id as NSString, cost: data.count)
        return data
    }

    func picture(_ id: String) async throws -> Data {
        if let have = images.object(forKey: id as NSString) { return have as Data }
        guard let key = imageKeys[id] else { throw SocialError("bad_image") }
        let blob = try await http("GET", "/v1/images/\(id)", nil)
        guard let data = try? ChatCrypto.openImage(blob, key) else { throw SocialError("bad_image") }
        images.setObject(data as NSData, forKey: id as NSString, cost: data.count)
        return data
    }
}

func ago(_ at: Date) -> String {
    let m = Int(-at.timeIntervalSinceNow) / 60
    if m < 1 { return t("przed chwilą", "just now") }
    if m < 60 { return t("\(m) min temu", "\(m) min ago") }
    return m < 48 * 60 ? t("\(m / 60) godz. temu", "\(m / 60) h ago") : t("\(m / 1440) dni temu", "\(m / 1440) days ago")
}

func statusName(_ s: String) -> String {
    switch s {
    case "away": t("Zaraz wracam", "Away")
    case "busy": t("Nie przeszkadzać", "Do not disturb")
    case "invisible": t("Niewidoczny", "Invisible")
    default: t("Dostępny", "Online")
    }
}
func statusColor(_ s: String) -> Color { s == "away" ? .gold : s == "busy" ? Color(hex: 0xEF4444) : s == "invisible" ? .faint : Color(hex: 0x22C55E) }

func socialText(_ code: String, _ wait: Int) -> String {
    switch code {
    case "offline": t("Nie można połączyć się z serwerem znajomych.", "The friends server cannot be reached.")
    case "unauthorized": t("Sesja wygasła. Zaloguj się ponownie.", "Your session expired. Sign in again.")
    case "not_found": t("Nie ma takiego gracza w SlashClient.", "There is no such player in SlashClient.")
    case "self": t("Nie możesz zaprosić samego siebie.", "You cannot invite yourself.")
    case "already_friends": t("Jesteście już znajomymi.", "You are friends already.")
    case "blocked": t("Ten gracz nie przyjmuje od Ciebie zaproszeń.", "This player does not take invites from you.")
    case "not_friends": t("Możecie pisać tylko do znajomych.", "You can only write to friends.")
    case "too_long": t("Wiadomość jest za długa (maks. 2000 znaków).", "The message is too long (2000 characters at most).")
    case "empty": t("Wiadomość jest pusta.", "The message is empty.")
    case "feature_disabled": t("Ta funkcja jest chwilowo wyłączona przez administratora.", "An administrator turned this off for now.")
    case "bad_name": t("Nick musi mieć 3–16 znaków: litery, cyfry lub _.", "A nick has 3–16 characters: letters, digits or _.")
    case "login_expired": t("Logowanie wygasło. Spróbuj ponownie.", "The sign-in expired. Try again.")
    case "not_verified": t("Mojang nie potwierdził konta Minecraft. Spróbuj ponownie.", "Mojang did not confirm the Minecraft account. Try again.")
    case "registration_closed": t("Zakładanie nowych kont jest teraz wyłączone.", "New accounts are turned off now.")
    case "bad_handle": t("Nick: od 1 do 24 znaków, tylko litery bez polskich znaków, cyfry, _ i kropka.", "Nick: 1 to 24 characters, only plain letters, digits, _ and a dot.")
    case "handle_taken": t("Ten nick ma już ktoś inny.", "Someone else has this nick.")
    case "handle_reserved": t("Tego nicku nie można wybrać.", "This nick cannot be picked.")
    case "handle_cooldown": t("Nick możesz zmienić dopiero później.", "You can change your nick only later.")
    case "bad_group_name": t("Nazwa grupy: 1–32 znaki.", "Group name: 1–32 characters.")
    case "too_many": t("Za dużo osób naraz.", "Too many people at once.")
    case "too_many_groups": t("Jesteś już w zbyt wielu grupach.", "You are in too many groups already.")
    case "not_owner": t("Tylko założyciel grupy może usuwać innych.", "Only the group's founder can remove others.")
    case "not_enough_sparks": t("Za mało Iskier.", "Not enough Sparks.")
    case "owned": t("Masz już ten przedmiot.", "You already have this item.")
    case "offensive_tag", "offensive_name", "offensive_description": t("Ten tekst jest niedozwolony. Wybierz inny.", "This text is not allowed. Pick another one.")
    case "tag_taken": t("Ten tag jest już zajęty.", "This tag is taken.")
    case "already_in_clan": t("Ten gracz albo Ty jesteś już w klanie. Najpierw trzeba go opuścić.", "You or this player are in a clan already. It has to be left first.")
    case "already_member": t("Ten gracz już tu jest.", "This player is here already.")
    case "no_clan": t("Nie jesteś w klanie.", "You are not in a clan.")
    case "not_allowed": t("Nie masz do tego uprawnień.", "You are not allowed to do this.")
    case "owner_must_transfer": t("Założyciel nie może odejść: przekaż to komuś albo usuń całość.", "The founder cannot leave: hand it over to someone or delete it.")
    case "not_an_image": t("To nie jest obraz.", "This is not a picture.")
    case "not_leader": t("Tylko lider może rozwiązać drużynę.", "Only the leader can disband the party.")
    case "too_many_owned": t("Masz już najwięcej społeczności, ile można założyć.", "You have as many communities of your own as one can have.")
    case "bad_clan_name": t("Nazwa klanu: 3–32 znaki.", "Clan name: 3–32 characters.")
    case "clan_full": t("Klan jest pełny.", "The clan is full.")
    case "clan_chat": t("Członków czatu klanu zmienia się w klanie.", "Members of a clan's chat change in the clan.")
    case "cloud_limit": t("Na koncie jest już najwięcej profili, ile można. Usuń któryś i spróbuj ponownie.", "Your account already holds as many profiles as it can. Delete one and try again.")
    case "cloud_quota": t("Profile na koncie zajmują już całe miejsce. Usuń któryś i spróbuj ponownie.", "The profiles on your account take up all the space. Delete one and try again.")
    case "cloud_conflict": t("Ten profil zmienił się na innym urządzeniu.", "This profile was changed on another device.")
    case "share_limit": t("Masz już za dużo udostępnionych profili. Usuń któryś kod i spróbuj ponownie.", "You have too many shared profiles already. Delete one of the codes and try again.")
    case "share_quota": t("Udostępnione profile zajmują już całe miejsce. Usuń któryś kod i spróbuj ponownie.", "Your shared profiles take up all the space. Delete one of the codes and try again.")
    case "bad_community_name": t("Nazwa społeczności: 3–40 znaków.", "Community name: 3–40 characters.")
    case "bad_description": t("Opis jest za długi albo ma niedozwolone znaki.", "The description is too long or has characters that are not allowed.")
    case "too_many_communities": t("Jesteś już w zbyt wielu społecznościach. Opuść którąś.", "You are in too many communities already. Leave one.")
    case "community_full": t("Społeczność jest pełna.", "The community is full.")
    case "community_banned": t("Masz bana w tej społeczności.", "You are banned from this community.")
    case "banned_user": t("Ten gracz ma bana w tej społeczności. Najpierw go zdejmij.", "This player is banned from this community. Lift the ban first.")
    case "already_requested": t("Prośba już czeka na moderatorów.", "Your request already waits for the moderators.")
    case "invite_only": t("Do tej społeczności dołącza się tylko na zaproszenie.", "This community is joined by invitation only.")
    case "invite_not_found": t("Nie ma takiego zaproszenia.", "There is no such invite.")
    case "invite_expired": t("To zaproszenie już nie działa.", "This invite does not work any more.")
    case "too_many_requests": t("Za dużo osób czeka na przyjęcie. Spróbuj później.", "Too many people wait to be let in. Try later.")
    case "community_muted": t("Wyciszono Cię w tej społeczności.", "You are muted in this community.")
    case "read_only_channel": t("W tym kanale możesz tylko czytać.", "You can only read in this channel.")
    case "already_reported": t("Ta wiadomość jest już przez Ciebie zgłoszona.", "You have reported this message already.")
    case "not_member": t("Ten gracz nie jest w społeczności.", "This player is not in the community.")
    case "bad_reply", "reply_deleted": t("Na tę wiadomość nie można już odpowiedzieć.", "This message cannot be replied to any more.")
    case "slow_mode": t("Tryb powolny: możesz napisać za \(wait) s.", "Slow mode: you can write in \(wait) s.")
    case "bad_reaction": t("Tej reakcji nie można dodać.", "This reaction cannot be added.")
    case "too_many_reactions": t("Pod tą wiadomością jest już najwięcej różnych reakcji.", "This message has as many different reactions as it can.")
    case "too_many_pins": t("W tym kanale przypięto już najwięcej wiadomości. Najpierw odepnij którąś.", "This channel has as many pinned messages as it can. Unpin one first.")
    case "gifs_unavailable", "gifs_disabled": t("GIF-y są teraz wyłączone.", "GIFs are off now.")
    case "gifs_failed": t("Nie udało się wczytać GIF-ów. Spróbuj za chwilę.", "GIFs could not be loaded. Try again in a moment.")
    case "too_many_channels": t("Ta społeczność ma już najwięcej kanałów. Usuń któryś.", "This community has as many channels as it can. Delete one.")
    case "bad_channel_name": t("Nazwa kanału: 2–24 znaki – litery, cyfry, - i _.", "Channel name: 2–24 characters – letters, digits, - and _.")
    case "channel_taken": t("Kanał o tej nazwie już jest.", "There is a channel with this name already.")
    case "builtin_channel": t("Wbudowanego kanału nie można przemianować, ukryć ani usunąć.", "A built-in channel cannot be renamed, hidden or deleted.")
    case "too_many_roles": t("Ta społeczność ma już najwięcej własnych ról. Usuń którąś.", "This community has as many roles of its own as it can. Delete one.")
    case "bad_role_name": t("Nazwa roli: 1–24 znaki.", "Role name: 1–24 characters.")
    case "role_taken": t("Rola o tej nazwie już jest.", "There is a role with this name already.")
    case "too_many_links": t("Za dużo linków. Usuń któryś.", "Too many links. Delete one.")
    case "bad_poll": t("Ankieta: pytanie i 2–10 różnych odpowiedzi.", "A poll: a question and 2–10 different answers.")
    case "bad_poll_end": t("Ankieta trwa najwyżej miesiąc.", "A poll lasts a month at most.")
    case "poll_closed": t("Ta ankieta jest już zakończona.", "This poll is over.")
    case "too_large": t("Obraz jest za duży.", "The picture is too big.")
    case "image_quota": t("Wysłano dziś za dużo obrazów. Spróbuj jutro.", "Too many pictures sent today. Try tomorrow.")
    case "bad_image": t("Nie udało się otworzyć albo wysłać obrazu.", "The picture could not be opened or sent.")
    case "chat_media_full": t("Ten czat ma już pełny limit multimediów – usuń stare albo poczekaj.", "This chat's media limit is full – delete old ones or wait.")
    case "chat_media_daily": t("Wysłano dziś do tego czatu za dużo zdjęć. Spróbuj jutro.", "Too many pictures were sent to this chat today. Try tomorrow.")
    case "not_author": t("Możesz zmieniać tylko swoje wiadomości.", "You can only change your own messages.")
    case "not_editable": t("Tej wiadomości nie można edytować.", "This message cannot be edited.")
    case "edit_expired": t("Minął czas na edycję tej wiadomości.", "The time to edit this message is over.")
    case "bad_server": t("To nie wygląda na adres serwera.", "This does not look like a server's address.")
    case "private": t("Ten profil jest prywatny.", "This profile is private.")
    case "rate_limited", "slow_down": wait > 0 ? t("Za szybko. Odczekaj \(wait) s.", "Too fast. Wait \(wait) s.") : t("Za szybko. Odczekaj chwilę.", "Too fast. Wait a moment.")
    case "provider_disabled": t("Ten sposób logowania jest wyłączony na serwerze.", "This way to sign in is turned off on the server.")
    case "provider_denied": t("Logowanie zostało anulowane.", "The sign-in was cancelled.")
    case "provider_failed": t("Nie udało się potwierdzić logowania. Spróbuj ponownie.", "The sign-in could not be confirmed. Try again.")
    case "already_linked": t("To konto jest już połączone z innym kontem SlashClient.", "This account is linked to another SlashClient account.")
    case "last_provider": t("To jedyny sposób logowania. Najpierw połącz inny.", "This is the only way to sign in. Link another one first.")
    case "not_linked": t("To konto nie jest podpięte do żadnego konta SlashClient. Zaloguj się kontem Minecraft i podepnij je w „Konto i czat”.", "This account is not linked to any SlashClient account. Sign in with Minecraft and link it in “Account and chat”.")
    case "banned": t("To konto SlashClient jest zablokowane.", "This SlashClient account is banned.")
    case "move_has_files": t("Tamto konto ma zrzuty, klipy, zdjęcia w czacie albo profile w chmurze. Zaloguj się na nie i najpierw je usuń albo podepnij tam inny sposób logowania.", "That account has screenshots, clips, chat pictures or cloud profiles. Sign in to it and delete them first, or link another way to sign in there.")
    case "move_has_support": t("Tamto konto ma aktywne wsparcie miesięczne. Zaloguj się na nie i najpierw anuluj subskrypcję albo podepnij tam inny sposób logowania.", "That account has active monthly support. Sign in to it and cancel the subscription first, or link another way to sign in there.")
    case "move_banned": t("Tamto konto jest zablokowane, więc tego logowania nie da się przenieść.", "That account is banned, so this login cannot be moved.")
    case "config_admin": t("Tamto konto jest adminem z konfiguracji serwera, więc tego logowania nie da się przenieść.", "That account is an admin by the server's configuration, so this login cannot be moved.")
    case "media_limit": t("Masz już za dużo udostępnionych zrzutów i klipów. Usuń któryś link i spróbuj ponownie.", "You have too many shared screenshots and clips already. Delete a link and try again.")
    case "media_quota": t("Twoje udostępnione zrzuty i klipy zajmują już całe miejsce. Usuń któryś link i spróbuj ponownie.", "Your shared screenshots and clips take up all the space. Delete a link and try again.")
    case "bad_media": t("Serwer nie przyjął tego pliku.", "The server did not accept this file.")
    default: t("Błąd serwera znajomych (\(code)).", "Friends server error (\(code)).")
    }
}
