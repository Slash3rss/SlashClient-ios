import Foundation
import Observation

/// How high a built-in role is.
private func rank(_ role: String) -> Int { ["member", "moderator", "admin", "owner"].firstIndex(of: role) ?? 0 }

struct Channel: Identifiable {
    let j: Json
    var id: String { j.text("id") }
    var kind: String { j.text("kind") }
    var canPost: Bool { j.yes("canPost") }
    var unread: Int { j.int("unread") }
    var mentions: Int { j.int("mentions") }
    var slowMode: Int { j.int("slowMode") }
    var name: String { kind == "general" ? t("Ogólny", "General") : kind == "announcements" ? t("Ogłoszenia", "Announcements") : j.text("name") }
}

/// A community as its member sees it, or (without a role) as the directory shows it.
struct Community: Identifiable {
    var j: Json
    init(_ j: Json) { self.j = j }
    var id: String { j.text("id") }
    var name: String { j.text("name") }
    var tag: String { j.text("tag") }
    var open: Bool { j.text("visibility") != "private" }
    var role: String { j.text("role").isEmpty ? "member" : j.text("role") }
    var notify: String { j.text("notify") }
    var unread: Int { j.int("unread") }
    var channels: [Channel] { j.list("channels").map(Channel.init) }
    var server: String { j.object("server")?.text("address") ?? "" }
    var line: String { [tag.isEmpty ? "" : "#" + tag, t("osób: \(j.int("members"))", "people: \(j.int("members"))"), open ? "" : t("prywatna", "private")].filter { !$0.isEmpty }.joined(separator: " · ") }
    /// What shows by the community: every message for who follows all of them, else only words to this player.
    var news: Int { (notify == "all" ? unread : notify == "mentions" ? j.int("mentions") : 0) + j.int("pending") + j.int("reports") }

    private func power(_ role: String, _ own: String) -> Int { rank(role) * 1000 + (j.list("roles").first { $0.text("id") == own && !own.isEmpty }?.int("position") ?? 0) }
    /// Whether the server lets this member do it at all, their own role counted in.
    func can(_ what: String) -> Bool { j.object("permissions")?.yes(what) ?? false }
    /// The same to a player with these roles, who has to be below.
    func can(_ what: String, _ to: Json) -> Bool {
        can(what) && power(role, j.object("customRole")?.text("id") ?? "") > power(to.text("role"), to.object("customRole")?.text("id") ?? "")
    }
    /// Built-in roles this member may give to one with `now`.
    func gives(_ now: String) -> [String] { rank(role) >= 2 && rank(now) < rank(role) ? ["member", "moderator", "admin"].filter { rank($0) < rank(role) && $0 != now } : [] }
    var runs: Bool { rank(role) >= 2 }
    /// The community's own roles this member may give to others.
    var givable: [Json] {
        let own = j.object("customRole")?.text("id") ?? "", place = j.list("roles").first { $0.text("id") == own }?.int("position") ?? 0
        return can("manageRoles") ? j.list("roles").filter { runs || $0.int("position") < place } : []
    }
    var links: Bool { runs || can("invite") && role != "member" }
}

/// A message in a community's channel. These are not encrypted: a community is a public place.
struct Post: Identifiable {
    var j: Json
    init(_ j: Json) { self.j = j }
    var id: Int { j.int("id") }
    var community: String { j.text("community") }
    var channel: String { j.text("channel") }
    var from: String { j.text("from") }
    var author: Json { j.object("author") ?? [:] }
    var name: String { author.text("name").isEmpty ? "?" : author.text("name") }
    var at: Date { Date(timeIntervalSince1970: Double(j.int("at")) / 1000) }
    var text: String { j.text("text") }
    var deleted: Bool { j.yes("deleted") }
    var pinned: Bool { j.yes("pinned") }
    var mentions: [String] { j["mentions"] as? [String] ?? [] }
    var image: Json? { j.object("image") }
    var picture: String? {
        guard let image, !image.yes("expired"), !image.yes("removed"), image.text("id").range(of: #"^[\w-]{22}\z"#, options: .regularExpression) != nil else { return nil }
        return image.text("id")
    }
    var gif: (url: String, moving: String?, shape: Double)? { deleted ? nil : Gif.shown(text) }
    var poll: Json? { j.object("poll") }
    var pollOpen: Bool { poll.map { !$0.yes("closed") && ($0.int("endsAt") == 0 || Double($0.int("endsAt")) / 1000 > Date.now.timeIntervalSince1970) } ?? false }
    var votes: [Int] { (poll?["mine"] as? [NSNumber])?.map(\.intValue) ?? [] }
    var short: String { deleted ? t("Wiadomość usunięta", "Message deleted") : image != nil ? t("Zdjęcie", "Picture") : poll?.text("question") ?? Gif.less(text) }

    func canEdit(_ me: String?, _ time: Int) -> Bool { from == me && !deleted && image == nil && poll == nil && gif == nil && Date.now.timeIntervalSince(at) * 1000 < Double(time) }

    /// A version pushed to everyone does not say what this player did: kept from the one there was.
    func after(_ old: Post) -> Post {
        guard !deleted else { return self }
        var new = self
        let mine = Set(old.j.list("reactions").filter { $0.yes("me") }.map { $0.text("emoji") })
        if j.has("reactions") { new.j["reactions"] = j.list("reactions").map { r in mine.contains(r.text("emoji")) ? r.merging(["me": true]) { $1 } : r } }
        if var p = poll, !p.has("mine") { p["mine"] = old.votes; new.j["poll"] = p }
        return new
    }

    /// Someone's emoji put or taken off; `mine` nil: not by this player.
    mutating func react(_ emoji: String, _ count: Int, _ mine: Bool?) {
        var list = j.list("reactions")
        let i = list.firstIndex { $0.text("emoji") == emoji } ?? list.count
        if i == list.count { list.append(["emoji": emoji]) }
        list[i]["count"] = count
        if let mine { list[i]["me"] = mine }
        j["reactions"] = list.filter { $0.int("count") > 0 }
    }
}

/// The open channel.
struct Room {
    let community, channel: String
    var posts: [Post] = []
    var more = false, loaded = false
    var editMs = 0, mutedUntil = 0, nextAt = 0, pins = 0
}

/// Communities of the account: lists, channels and what the player's role allows.
@MainActor @Observable final class Communities {
    @ObservationIgnored private unowned let social: Social
    private(set) var list: [Community] = []
    private(set) var invites: [Json] = []
    private(set) var requests: [Json] = []
    private(set) var limits: Json = [:]
    /// False on a server without communities, or with them switched off.
    private(set) var there = false
    private(set) var room: Room?
    private static let page = 40

    init(_ social: Social) { self.social = social }

    var news: Int { list.reduce(invites.count) { $0 + $1.news } }
    func community(_ id: String) -> Community? { list.first { $0.id == id } }
    @ObservationIgnored private var links: [String: (at: Date, c: Community)] = [:]
    /// What an invite link leads to; kept for a minute, as scrolling a chat asks again and again.
    func link(_ code: String) async throws -> Community {
        if let old = links[code], old.at.timeIntervalSinceNow > -60 { return old.c }
        let c = Community(try await social.call("GET", "/v1/communities/links/\(code)").object("community") ?? [:])
        links[code] = (.now, c)
        return c
    }

    func reset() { links = [:]; list = []; invites = []; requests = []; there = false; room = nil }

    func load() async throws {
        do {
            let j = try await social.call("GET", "/v1/communities/mine")
            list = j.list("communities").map(Community.init)
            invites = j.list("invites")
            requests = j.list("requests")
            limits = j.object("limits") ?? [:]
            there = true
        } catch let e as SocialError where e.status == 404 || e.status == 503 { reset() }
    }

    /// Something that changes a community; the list comes anew after it. `path` begins with the community's id or a word.
    @discardableResult func act(_ method: String, _ path: String, _ body: Json? = nil) async throws -> Json {
        let answer = try await social.call(method, "/v1/communities" + path, body)
        try await load()
        return answer
    }

    // ---- one channel

    private func path(_ r: Room) -> String { "/v1/communities/\(r.community)/channels/\(r.channel)" }
    private func change(_ channel: String, _ how: (inout Room) -> Void) { if room?.channel == channel { how(&room!) } }
    private func change(_ channel: String, _ id: Int, _ how: (inout Post) -> Void) {
        change(channel) { r in if let i = r.posts.firstIndex(where: { $0.id == id }) { how(&r.posts[i]) } }
    }
    private static func put(_ posts: [Post], _ new: [Post]) -> [Post] { Dictionary((posts + new).map { ($0.id, $0) }) { $1 }.values.sorted { $0.id < $1.id } }

    func open(_ community: String, _ channel: String) async throws {
        let r = Room(community: community, channel: channel)
        if room?.channel != channel { room = r }
        let j = try await social.call("GET", path(r) + "/messages?limit=\(Self.page)"), page = j.list("messages").map(Post.init)
        change(channel) { now in
            // away for long: what lies between is not known, so the old part goes
            let gap = !now.posts.isEmpty && page.count == Self.page && page[0].id > now.posts.last!.id
            if !now.loaded || gap { now.more = page.count == Self.page }
            now.posts = Self.put(gap ? [] : now.posts, page)
            now.loaded = true
            now.editMs = j.int("editWindowMs")
            now.mutedUntil = j.int("mutedUntil")
            now.nextAt = j.int("nextPostAt")
            now.pins = j.int("pins")
        }
        if social.front { try await read(r) }
    }

    func close() { room = nil }

    func older() async throws {
        guard let r = room, let first = r.posts.first else { return }
        let page = try await social.call("GET", path(r) + "/messages?limit=\(Self.page)&before=\(first.id)").list("messages").map(Post.init)
        change(r.channel) { $0.posts = Self.put($0.posts, page); $0.more = page.count == Self.page }
    }

    /// What came to the open channel counts as read.
    private func read(_ r: Room) async throws {
        _ = try await social.call("POST", path(r) + "/read")
        guard let i = list.firstIndex(where: { $0.id == r.community }) else { return }
        var channels = list[i].j.list("channels")
        guard let c = channels.firstIndex(where: { $0.text("id") == r.channel }) else { return }
        for what in ["unread", "mentions"] {
            list[i].j[what] = max(0, list[i].j.int(what) - channels[c].int(what))
            channels[c][what] = 0
        }
        list[i].j["channels"] = channels
    }

    func send(_ r: Room, _ body: Json) async throws {
        let j = try await social.call("POST", path(r) + "/messages", body)
        if let m = j.object("message") { change(r.channel) { $0.posts = Self.put($0.posts, [Post(m)]); $0.nextAt = j.int("nextPostAt") } }
    }

    func sendPicture(_ r: Room, _ data: Data) async throws {
        let id = try await social.upload(path(r) + "/images", social.jpeg(data, max(1, limits.int("imageBytes"))).data, "image/jpeg").text("id")
        try await send(r, ["image": id, "lang": t("pl", "en")])
    }

    /// Edit, delete, react, pin, vote...: what the server gives back takes the message's place.
    func change(_ p: Post, _ method: String, _ what: String, _ body: Json? = nil) async throws {
        let j = try await social.call(method, "/v1/communities/\(p.community)/channels/\(p.channel)/messages/\(p.id)" + what, body)
        guard let new = j.object("message") else { return }
        change(p.channel) { if j.has("pins") { $0.pins = j.int("pins") } }
        change(p.channel, p.id) { old in
            switch what {
            // these answers leave out whom the message replies to
            case "/reactions": old.j["reactions"] = new.list("reactions")
            case "/pin": old.j["pinned"] = new.yes("pinned")
            case "/vote", "/poll/close": old.j["poll"] = new["poll"]
            default: old = Post(new).after(old)
            }
        }
    }

    // ---- what the server tells

    func onEvent(_ type: String, _ e: Json) async throws {
        let post = e.object("message").map(Post.init), channel = e.text("channel"), id = e.int("message")
        switch type {
        case "community-message":
            guard let post else { return }
            change(post.channel) { $0.posts = Self.put($0.posts, [post]) }
            if let r = room, r.channel == post.channel, social.front { return try await read(r) }
            guard post.from != social.me?.id, let i = list.firstIndex(where: { $0.id == post.community }) else { return }
            let toMe = post.mentions.contains(social.me?.id ?? "")
            var channels = list[i].j.list("channels")
            for what in ["unread"] + (toMe ? ["mentions"] : []) {
                list[i].j[what] = list[i].j.int(what) + 1
                if let c = channels.firstIndex(where: { $0.text("id") == post.channel }) { channels[c][what] = channels[c].int(what) + 1 }
            }
            list[i].j["channels"] = channels
            let c = list[i]
            if c.notify == "all" || c.notify == "mentions" && toMe {
                Notices.shared.say(.init(tag: post.channel, title: "\(c.name) · \(post.name)", text: (post.poll != nil ? t("Ankieta: ", "Poll: ") : "") + post.short, place: "community", to: [post.community, post.channel]))
            }
        case "community-message-edit", "community-message-delete": if let post { change(post.channel, post.id) { $0 = post.after($0) } }
        case "community-reaction":
            let mine: Bool? = e.text("user") == social.me?.id ? e.yes("on") : nil
            change(channel, id) { $0.react(e.text("emoji"), e.int("count"), mine) }
        case "community-poll":
            change(channel, id) { p in
                var new = p
                new.j["poll"] = e["poll"]
                p = new.after(p)
            }
        case "community-pin":
            guard let post else { return }
            let on = e.yes("pinned"), had = room?.posts.first { $0.id == post.id }?.pinned
            change(post.channel, post.id) { $0.j["pinned"] = on }
            if had != on { change(post.channel) { $0.pins = max(0, $0.pins + (on ? 1 : -1)) } }
        case "community-channel-delete": change(channel) { $0.posts = []; $0.more = false }
        case "communities", "community":
            func say(_ title: String, _ text: String) { Notices.shared.say(.init(title: title, text: text, place: "community")) }
            if let i = e.object("invite") {
                let by = i.object("by")?.text("name") ?? ""
                say(i.text("name"), t("\(by) zaprasza Cię do społeczności", "\(by) invites you to the community"))
            }
            if let a = e.object("accepted") { say(a.text("name"), t("Przyjęto Cię do społeczności", "You were let into the community")) }
            if let r = e.object("request") { say(r.text("community"), t("\(r.text("name")) prosi o dołączenie", "\(r.text("name")) asks to join")) }
            try await load()
        default: break
        }
    }
}
