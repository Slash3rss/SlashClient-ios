import SwiftUI
import UserNotifications

/// iOS's notifications about messages, invitations and friends who start playing. iOS puts an app in the background to sleep and
/// our server cannot wake it, so they come while the launcher or the game is open and for a moment after.
@MainActor
final class Notices: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notices()
    enum Kind: String { case chat = "chatNotes", friends = "friendNotes" }

    /// Where a tap leads: "chat", "group", "community", "bug", or nowhere.
    struct Notice: Equatable {
        var kind = Kind.chat
        var tag = ""
        let title: String, text: String
        var place = ""
        var to: [String] = []
    }

    /// For the tests: the last one, also when iOS was never asked to show it.
    private(set) var last: Notice?
    private var watch = PlayingWatch()

    static func on(_ kind: Kind) -> Bool { UserDefaults.standard.object(forKey: kind.rawValue) == nil || UserDefaults.standard.bool(forKey: kind.rawValue) }

    /// Before the app has started: a tap on a notification can be what opened it.
    func listen() { UNUserNotificationCenter.current().delegate = self }

    /// The question comes once, when there is an account that something can come to.
    func ask() {
        #if !targetEnvironment(simulator) // it would cover the pictures of the pages
        guard !Launcher.shared.playing, Self.on(.chat) || Self.on(.friends) else { return }
        Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) }
        #endif
    }

    /// With our mod in the game, the mod shows all of this by itself.
    private var quiet: Bool { Launcher.shared.playing && Install(profile: Launcher.shared.profile).withHud }

    func say(_ n: Notice) {
        guard Self.on(n.kind), Social.shared.kept.status != "busy", !quiet else { return }
        last = n
        let c = UNMutableNotificationContent()
        (c.title, c.body, c.threadIdentifier) = (n.title, n.text, n.tag)
        c.userInfo = ["place": n.place, "to": n.to]
        if n.kind == .chat { c.sound = .default }
        // one conversation has one notification, with the newest message
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: n.tag.isEmpty ? UUID().uuidString : n.kind.rawValue + n.tag, content: c, trigger: nil))
    }

    /// The conversation was read, here or on another device.
    func read(_ chat: String) { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [Kind.chat.rawValue + chat]) }

    func know(_ friends: [Friend]) { for f in friends { watch.know(f.id, f.presence) } }

    func presence(_ id: String, _ p: Json, _ f: Friend?) {
        guard let news = watch.update(id, p), let f, !f.muted else { return }
        let activity = p.object("activity") ?? [:], server = activity.text("kind") == "server" ? activity.text("server") : ""
        say(Notice(kind: .friends, tag: id, title: f.name, text: news == .online ? t("jest teraz online", "is online now") : server.isEmpty ? t("zaczyna grać w Minecraft", "starts playing Minecraft") : t("gra na \(server)", "plays on \(server)"), place: "chat", to: [id]))
    }

    /// What the server says when something was earned; nil when there is nothing to say.
    static func reward(_ e: Json) -> Notice? {
        let count = e.int("sparks"), week = e.text("period") == "weekly"
        func paid(_ n: Int) -> String { n > 0 ? "+" + sparks(n) : t("Zobacz w SlashClient.", "See it in SlashClient.") }
        switch e.text("type") {
        case "achievement":
            // one of many at once: the summary that follows says it
            guard !e.yes("quiet"), let a = e.object("achievement") else { return nil }
            return Notice(title: t("Osiągnięcie odblokowane: ", "Achievement unlocked: ") + a.both("name"), text: paid(a.int("sparks")), place: "rewards")
        case "achievements-summary": return Notice(title: t("Odblokowano osiągnięcia: \(e.int("count"))", "Achievements unlocked: \(e.int("count"))"), text: paid(count), place: "rewards")
        case "challenge":
            guard let c = e.object("challenge") else { return nil }
            return Notice(title: t("Wyzwanie ukończone: ", "Challenge completed: ") + c.both("name"), text: paid(c.int("sparks")), place: "rewards")
        case "challenges-bonus": return Notice(title: week ? t("Wszystkie wyzwania tygodnia ukończone!", "All of this week's challenges completed!") : t("Wszystkie wyzwania dnia ukończone!", "All of today's challenges completed!"), text: paid(count), place: "rewards")
        case "referral":
            guard e.text("status") == "counted", let f = e.object("friend") else { return nil }
            return Notice(title: t("Zaproszenie zaliczone: \(f.text("name"))", "Invite counted: \(f.text("name"))"), text: paid(count), place: "rewards")
        default: return nil
        }
    }

    static func short(_ m: Message) -> String {
        if let i = m.invite { return (i.has("party") ? t("zaprasza Cię do drużyny na ", "invites you to a party on ") : t("zaprasza Cię na ", "invites you to ")) + i.text("server") }
        if m.picture != nil { return t("wysyła zdjęcie", "sent a picture") }
        if m.unreadable { return t("Nowa wiadomość", "New message") }
        return Gif.less(m.text)
    }

    private func open(_ place: String, _ to: [String]) {
        let app = Launcher.shared
        guard !app.playing else { return }
        switch place {
        case "chat", "group": if let id = to.first { app.openChat(id, place == "group") }
        case "community": 
            app.screen = .communities
            if to.count == 2 { app.openCommunity(to[0], to[1]) }
        case "rewards": app.screen = .rewards
        case "bug": if let id = to.first, id.allSatisfy(\.isNumber), let url = URL(string: Social.shared.server + "/zgloszenia/" + id) { UIApplication.shared.open(url) }
        default: app.screen = .social
        }
    }

    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, willPresent _: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }

    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo, place = info["place"] as? String ?? "", to = info["to"] as? [String] ?? []
        await open(place, to)
    }
}

/// What a friend started that is worth telling: online, or in a game; the same rules as friendActivity.ts on a PC.
struct PlayingWatch {
    enum News { case online, playing }
    private struct Seen { var online = false, playing = false, lastOnline = 0.0, lastPlaying = 0.0, toldOnline = 0.0, toldPlaying = 0.0 }
    private static let reconnect = 180.0, cooldown = 600.0
    private var seen: [String: Seen] = [:]

    private static func online(_ p: Json) -> Bool { !p.isEmpty && p.text("status") != "offline" }
    private static func playing(_ p: Json) -> Bool { online(p) && ["singleplayer", "server"].contains(p.object("activity")?.text("kind") ?? "") }

    /// The list loaded: who is there already is no news.
    mutating func know(_ id: String, _ p: Json, _ now: Double = Date.now.timeIntervalSince1970) {
        var s = seen[id] ?? Seen()
        (s.online, s.playing) = (Self.online(p), Self.playing(p))
        if s.online { s.lastOnline = now }
        if s.playing { s.lastPlaying = now }
        seen[id] = s
    }

    mutating func update(_ id: String, _ p: Json, _ now: Double = Date.now.timeIntervalSince1970) -> News? {
        guard var s = seen[id] else {
            know(id, p, now)
            return nil
        }
        let on = Self.online(p), plays = Self.playing(p)
        var news: News?
        if plays, !s.playing, now - s.lastPlaying >= Self.reconnect, now - s.toldPlaying >= Self.cooldown {
            news = .playing
            s.toldPlaying = now
        } else if on, !s.online, !plays, now - s.lastOnline >= Self.reconnect, now - s.toldOnline >= Self.cooldown {
            news = .online
            s.toldOnline = now
        }
        if s.online || on { s.lastOnline = now }
        if s.playing || plays { s.lastPlaying = now }
        (s.online, s.playing) = (on, plays)
        seen[id] = s
        return news
    }
}
