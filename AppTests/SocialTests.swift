import Network
import XCTest
@testable import SlashClient

final class SocialTests: XCTestCase {
    /// Against what the PC's own code sealed.
    func testChatEncryption() throws {
        let v = Json.of(try Data(contentsOf: XCTUnwrap(Bundle(for: Self.self).url(forResource: "chat-vectors", withExtension: "json"))))
        func key(_ name: String) -> DeviceKey { let j = v.object(name)!; return DeviceKey(device: j.text("device"), publicKey: j.text("publicKey"), privateKey: j.text("privateKey")) }
        let ala = key("ala"), ola = key("ola"), other = key("other"), text = v.text("text"), aad = v.text("aad"), sealed = v.text("sealed"), x = v.object("extra")!
        for own in [ala, ola] { XCTAssertEqual(ChatCrypto.openWithKey(sealed, try XCTUnwrap(ChatCrypto.messageKey(sealed, own, aad)), aad), text) }
        XCTAssertNil(ChatCrypto.messageKey(sealed, other, aad))
        XCTAssertNil(ChatCrypto.messageKey(sealed, ola, "u1|u3"), "another conversation")
        XCTAssertNil(ChatCrypto.messageKey("e2e1:AAAA", ola, aad))
        XCTAssertEqual(ChatCrypto.senderKey(sealed), ala.publicKey)
        XCTAssertEqual(ChatCrypto.envelopeDevices(sealed), [ala.device, ola.device])
        XCTAssertEqual(ChatCrypto.fingerprint(ala.publicKey), v.text("fingerprint"))
        XCTAssertEqual(ChatCrypto.messageKey(sealed, other, aad, ExtraWrap(by: x.text("by"), pub: x.text("pub"), iv: x.text("iv"), ct: x.text("ct"))), Data(base64Encoded: v.text("key")))
        // the picture
        let k = try XCTUnwrap(ChatCrypto.parseKey(v.text("imageText")))
        XCTAssertEqual(try ChatCrypto.openImage(Data(base64Encoded: v.text("blob"))!, k), Data(base64Encoded: v.text("picture")))
        XCTAssertNil(ChatCrypto.parseKey("{\"v\":1}"))
        // the key's backup
        let blob = v.text("backup")
        XCTAssertEqual(try ChatCrypto.openBackup(blob, v.text("password"), v.text("account")), ala)
        XCTAssertThrowsError(try ChatCrypto.openBackup(blob, "Zazolc 2026", v.text("account"))) { XCTAssertEqual($0 as? ChatCrypto.Refused, .init(why: "wrong_password")) }
        var huge = Json.of(Data(blob.utf8))
        huge["N"] = 1 << 24
        XCTAssertThrowsError(try ChatCrypto.openBackup(String(decoding: huge.data, as: UTF8.self), "x", "u1")) { XCTAssertEqual($0 as? ChatCrypto.Refused, .init(why: "bad_backup")) }
        XCTAssertEqual(try ChatCrypto.openBackup(ChatCrypto.sealBackup(ola, "Haslo 12345", "u1", n: 1 << 14), "Haslo 12345", "u1"), ola)
        for (password, why) in v.object("passwords")! { XCTAssertEqual(ChatCrypto.passwordProblem(password) ?? "", why as? String, password) }
    }

    func testFoundGif() throws {
        let at = "https://media2.giphy.com/media/x/", found: Json = ["id": "x1", "title": "kot  \n \"w\" pudełku", "w": 200, "h": 100, "still": at + "s.gif", "preview": at + "a.gif", "full": at + "f.gif", "mp4": at + "m.mp4", "kind": "gif"]
        let gif = try XCTUnwrap(Gif("giphy", found))
        XCTAssertEqual(Gif.less(gif.message), "[GIF] kot \"w\" pudełku")
        XCTAssertFalse(gif.message.contains("\\/"))
        XCTAssertEqual(Gif.shown(gif.message)?.url, at + "s.gif")
        XCTAssertEqual(Gif.shown(gif.message)?.shape, 2)
        XCTAssertEqual(Gif.shown(gif.message)?.moving, gif.moving)
        XCTAssertNil(Gif("other", found))
        XCTAssertNil(Gif("giphy", found.merging(["full": "https://example.com/f.gif"]) { $1 }))
        // too long with everything: without the film
        let long = try XCTUnwrap(Gif("giphy", found.merging(["mp4": at + String(repeating: "m", count: 440), "still": at + String(repeating: "s", count: 440), "preview": at + String(repeating: "a", count: 440), "full": at + String(repeating: "f", count: 440)]) { $1 }))
        XCTAssertLessThanOrEqual(long.message.count, 2000)
        XCTAssertFalse(long.message.contains("mmmm"))
        XCTAssertNotNil(Gif.shown(long.message))
    }

    func testAddressesAndGifs() {
        XCTAssertTrue(["skyup.pl", "play.x.pl:25566", "żółw.pl"].allSatisfy(Social.isAddress))
        XCTAssertFalse(["", "--evil", "a b", "x.pl:123456", "x.pl\n"].contains(where: Social.isAddress))
        func gif(_ url: String, sealed: Bool = true) -> String? {
            Message(raw: ["id": 1], text: "[GIF] kot\nslashgif:" + String(decoding: (["w": 200, "h": 100, "a": url] as Json).data, as: UTF8.self), sealed: sealed, unreadable: false, picture: nil, w: 0, h: 0).gif?.url
        }
        XCTAssertEqual(gif("https://media2.giphy.com/x.gif"), "https://media2.giphy.com/x.gif")
        XCTAssertNil(gif("https://media.giphy.com.example.com/x.gif"))
        XCTAssertNil(gif("https://media2.giphy.com/x.gif", sealed: false))
    }

    func testCosmetics() {
        let me: Json = ["cape": "a", "loadout": ["hat": "b", "pet": ""], "minecraft": [["uuid": "1", "loadout": ["hat": "c"]], ["uuid": "2", "loadout": NSNull()]] as [Json]]
        XCTAssertEqual(Cosmetics.worn(me, ""), ["cape": "a", "hat": "b"])
        XCTAssertEqual(Cosmetics.worn(me, "1"), ["hat": "c"])
        XCTAssertEqual(Cosmetics.worn(me, "2"), ["cape": "a", "hat": "b"])
        XCTAssertEqual(Cosmetics.request(["cape": "", "hat": "x"], "1") as NSDictionary, ["character": "1", "cape": "", "loadout": ["hat": "x"]] as NSDictionary)
        XCTAssertNil(Cosmetics.picture(Cosmetic(["slot": "cape", "id": "../x"])))
        XCTAssertEqual([1, 3, 12, 22].map(sparks), polish ? ["1 Iskra", "3 Iskry", "12 Iskier", "22 Iskry"] : ["1 Spark", "3 Sparks", "12 Sparks", "22 Sparks"])
    }

    func testWhereThePlayerIs() {
        var p = Playing(version: "26.3")
        XCTAssertEqual(p.now(true).text("kind"), "menu")
        p.line("[10:00:00] [Render thread/INFO]: Connecting to skyup.pl, 25565")
        p.detail("SkyUp.pl", "§aWyspa  Notcha")
        XCTAssertEqual(p.now(true).text("server"), "skyup.pl")
        XCTAssertEqual(p.now(true).text("detail"), "Wyspa Notcha")
        XCTAssertEqual(p.now(false).text("detail"), "")
        p.line("[10:00:01] [Render thread/INFO]: [CHAT] ]: Connecting to zly.pl, 25565")
        XCTAssertEqual(p.now(true).text("server"), "skyup.pl")
        p.line("[10:00:02] [Server thread/INFO]: Stopping server")
        XCTAssertEqual(p.now(true).text("kind"), "menu")
        XCTAssertNil(Bridge.parse(Data("POST /x HTTP/1.1\r\nContent-Length: 5\r\n\r\nabc".utf8)))
        XCTAssertEqual(Bridge.parse(Data("POST /x HTTP/1.1\r\nContent-Length: 3\r\n\r\nabc".utf8))?.body, Data("abc".utf8))
    }

    @MainActor func testNews() {
        let off: Json = ["status": "offline"], on: Json = ["status": "online"], plays: Json = ["status": "online", "activity": ["kind": "server", "server": "skyup.pl"] as Json]
        var w = PlayingWatch()
        // who is there when the list loads is no news, and neither is a short break in the connection
        w.know("a", on, 1000)
        XCTAssertNil(w.update("a", off, 1010))
        XCTAssertNil(w.update("a", on, 1100))
        XCTAssertNil(w.update("a", off, 1110))
        XCTAssertEqual(w.update("a", on, 1300), .online)
        XCTAssertEqual(w.update("a", plays, 1310), .playing)
        // not again and again
        XCTAssertNil(w.update("a", on, 1320))
        XCTAssertNil(w.update("a", plays, 1600))
        XCTAssertNil(w.update("b", plays, 1000))
        XCTAssertNil(Notices.reward(["type": "achievement", "quiet": true, "achievement": ["name": "x"] as Json]))
        XCTAssertNil(Notices.reward(["type": "wallet", "sparks": 5]))
        XCTAssertEqual(Notices.reward(["type": "challenges-bonus", "period": "daily", "sparks": 5])?.text, "+" + sparks(5))
    }

    func testLinksInMessages() {
        let server = "http://localhost:8811"
        XCTAssertEqual(communityCode("Wpadaj http://localhost:8811/c/AbCdEf12!", server), "abcdef12")
        XCTAssertEqual(communityCode("slashclient.pl/c/abcdef", server), "abcdef")
        for text in ["https://example.com/c/abcdef", "https://slashclient.pl/c/abc", "https://x.pl/slashclient.pl/c/abcdef"] { XCTAssertNil(communityCode(text, server), text) }
        let res: Json = ["reactions": [["emoji": "🔥", "count": 5, "users": [["name": "Ola"], ["name": "Kuba"]] as [Json]] as Json] as [Json]]
        XCTAssertTrue(["Ola, Kuba i 3 innych", "Ola, Kuba and 3 more"].contains(reactors(res, "🔥")))
        XCTAssertEqual(Waypoint(["name": "Baza", "x": 1, "y": 64, "z": -3, "dimension": "minecraft:the_nether", "world": "server:skyup.pl", "mode": "Wyspy"]).place, "1 64 -3 · Nether · skyup.pl · Wyspy")
    }

    func testFriendsExtras() throws {
        XCTAssertNil(Rank(["name": "VIP"]))
        XCTAssertNil(Rank(["id": "vip", "name": "VIP", "icon": "https://zly.pl/logo.png"])?.icon)
        XCTAssertEqual(Rank(["id": "vip", "name": "VIP", "icon": "/v1/ranks/vip/logo.png?v=2"])?.icon, "/v1/ranks/vip/logo.png?v=2")
        let content: [Json] = [["source": "modrinth", "id": "AANobbMI", "type": "mod", "name": "Sodium", "count": 4, "friends": [["name": "Ola"], ["name": "Kuba"]] as [Json]], ["source": "curseforge", "id": "123", "type": "mod", "count": 1], ["source": "modrinth", "id": "../x", "type": "mod"]]
        let liked = Popular.content(["enabled": true, "content": content])
        XCTAssertEqual(liked.map(\.key), ["AANobbMI", "cf:123"])
        XCTAssertTrue(["Ola, Kuba i 2 innych", "Ola, Kuba and 2 more"].contains(liked[0].who))
        XCTAssertTrue(Popular.content(["enabled": false, "content": content]).isEmpty)
        XCTAssertEqual(Popular.servers(["enabled": true, "servers": [["address": "skyup.pl"], ["address": "a b"]] as [Json]]).map(\.key), ["skyup.pl"])
        XCTAssertEqual(RewardsPage.inviteCode("https://slashclient.pl/z/abc_12?x=1"), "ABC_12")
        XCTAssertEqual(RewardsPage.inviteCode(" ab-c1 "), "ABC1")
        XCTAssertTrue(Suggestions.met(["minutes": 90, "mutual": 2, "server": "skyup.pl"]).contains("skyup.pl · 2 h · "))
        XCTAssertEqual(VoteItem.wait(0, 1_800_000_000_000), 0)
        XCTAssertEqual(VoteItem.wait(1_800_000_000_000, 1_800_000_000_000 + 86_340_000), 1)
        XCTAssertTrue(BugsPage.takesAnswers(["status": "closed"]))
        XCTAssertFalse(BugsPage.takesAnswers(["status": "closed", "private": true]))
        var friend = Friend(["id": "1", "name": "Ola", "stream": ["url": "https://www.twitch.tv/ola"] as Json])
        XCTAssertNotNil(friend.watch)
        friend.stream = ["url": "https://www.twitch.tv.zly.pl/ola"]
        XCTAssertNil(friend.watch)
        let link = try XCTUnwrap(WikiText.link(["t": "x", "wiki": "Dąb & sosna", "anchor": "Typy"]))
        XCTAssertEqual(WikiText.stop(link, .minecraft), WikiStop(wiki: .minecraft, id: "Dąb & sosna", anchor: "Typy"))
        XCTAssertNil(WikiText.link(["t": "x", "url": "javascript:alert(1)"]))
        XCTAssertNil(WikiText.link(["t": "x"]))
    }

    /// The code from the PC in the phone's own engine, on the real wikis.
    @MainActor func testWikis() async throws {
        for wiki in [Wiki.ours, .skyup] {
            let first = try await wiki.index().first?.list("articles").first
            let article = try await wiki.article(wiki.id(try XCTUnwrap(first)))
            XCTAssertFalse(article.list("blocks").isEmpty, wiki.rawValue)
        }
        let found = try await Wiki.minecraft.search("Creeper")
        XCTAssertTrue(found.contains { $0.text("title") == "Creeper" })
        do {
            _ = try await Wiki.minecraft.article("Nie ma takiej strony 123")
            XCTFail("an article that is not there")
        } catch { XCTAssertTrue(["Na wiki nie ma takiej strony.", "The wiki has no such page."].contains(error.localizedDescription), error.localizedDescription) }
    }

    /// Signing in through the browser and links on a server whose Google, GitHub and Microsoft are made up (tools/social.mjs).
    @MainActor func testLoginsAndLinks() async throws {
        guard let server = ProcessInfo.processInfo.environment["SERVER"] else { throw XCTSkip("no test server") }
        func phone() -> Social { Social(vault: Vault { nil } save: { _ in }, server: server) }
        func page(_ path: String) async throws -> (Int, String) {
            let (data, answer) = try await URLSession.shared.data(from: XCTUnwrap(URL(string: server + path)))
            return ((answer as? HTTPURLResponse)?.statusCode ?? 0, String(decoding: data, as: UTF8.self))
        }
        func end(_ logins: Logins, _ what: (Login) -> Bool) async throws -> Login {
            for _ in 0..<200 {
                if let l = logins.state, what(l) { return l }
                try await Task.sleep(for: .milliseconds(100))
            }
            throw Problem("not in time: \(String(describing: logins.state))")
        }
        /// What the player does in the browser as `who`.
        func browser(_ logins: Logins, _ who: String, yes: Bool = true) async throws {
            let l = try await end(logins) { $0.url != nil }, url = try XCTUnwrap(l.url)
            let state = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "state" }?.value ?? ""
            let (status, html) = try await page("/v1/auth/\(l.provider)/callback?state=\(state)&code=\(who)")
            XCTAssertEqual(status, 200)
            XCTAssertTrue(l.confirm.count == 4 && html.contains(l.confirm), "the same code on the page")
            let answer = try XCTUnwrap(html.range(of: "/v1/auth/\(yes ? "confirm" : "cancel")\\?[^\"]+", options: .regularExpression))
            _ = try await page(html[answer].replacingOccurrences(of: "&amp;", with: "&"))
        }
        let ala = phone()
        try await ala.signInTest("LogAla")
        let health = try await ala.health()
        XCTAssertEqual(Logins.offered(health).sorted(), ["discord", "github", "google", "microsoft"])
        let logins = Logins(ala, pause: .milliseconds(50))
        logins.start("github", link: true)
        try await browser(logins, "ala1")
        let linkedNow = try await end(logins) { $0.said != nil }
        XCTAssertTrue(linkedNow.done && ala.me?.providers.contains("github") == true)
        try await logins.unlink("github")
        XCTAssertFalse(ala.me?.providers.contains("github") == true)
        logins.start("github", link: true)
        try await browser(logins, "ala1", yes: false)
        let refused = try await end(logins) { $0.said != nil }
        XCTAssertFalse(refused.done)
        logins.start("microsoft", link: true)
        let asks = try await end(logins) { $0.url != nil }
        XCTAssertTrue(asks.code.hasPrefix("CODE") && asks.confirm.isEmpty)
        _ = try await end(logins) { $0.said != nil }
        XCTAssertTrue(ala.me?.providers.contains("microsoft") == true)

        // a new account picks its nick, and then its only login moves to another account
        let iza = phone(), second = Logins(iza, pause: .milliseconds(50))
        second.start("google", link: false)
        try await browser(second, "iza")
        let new = try await end(second) { $0.signup != nil }
        XCTAssertEqual(new.nick, "iza")
        do { try await second.signUp("zła nazwa"); XCTFail("a wrong nick") } catch { XCTAssertEqual((error as? SocialError)?.code, "bad_handle") }
        try await second.signUp("@IzaLog")
        XCTAssertEqual(iza.me?.person.handle, "IzaLog")
        do { try await second.unlink("google"); XCTFail("the only login") } catch { XCTAssertEqual((error as? SocialError)?.code, "last_provider") }
        logins.start("google", link: true)
        try await browser(logins, "iza")
        let there = try await end(logins) { $0.move != nil }
        XCTAssertEqual(there.move?.handle, "IzaLog")
        XCTAssertEqual(there.move?.removes, true)
        try await logins.move()
        XCTAssertTrue(ala.me?.providers.contains("google") == true && logins.state?.done == true)

        // a screenshot by link
        let shot = URL.temporaryDirectory.appending(path: UUID().uuidString + ".png")
        try XCTUnwrap(UIGraphicsImageRenderer(size: CGSize(width: 40, height: 30)).image { _ in }.pngData()).write(to: shot)
        let link = try await MediaLinks.send(ala, shot, "Mój & dom")
        let listed = try await MediaLinks.list(ala)
        XCTAssertEqual(listed.map(\.title), ["Mój & dom"])
        XCTAssertTrue(link.until > .now && !link.clip)
        try await MediaLinks.remove(ala, link)
        try await MediaLinks.remove(ala, link)
        let left = try await MediaLinks.list(ala)
        XCTAssertTrue(left.isEmpty)
        for one in [ala, iza] { await one.signOut() }
    }

    /// Two players, and one of them on three devices, on a friends server that runs only for this test.
    @MainActor func testFriendsAndChat() async throws {
        guard let server = ProcessInfo.processInfo.environment["SERVER"] else { throw XCTSkip("no test server") }
        final class Box: @unchecked Sendable { var data: Data? }
        func phone() -> Social {
            let box = Box()
            return Social(vault: Vault { box.data } save: { box.data = $0 }, server: server)
        }
        func until(_ what: String, _ line: UInt = #line, _ yes: () -> Bool) async throws {
            for _ in 0..<200 {
                if yes() { return }
                try await Task.sleep(for: .milliseconds(100))
            }
            XCTFail("Waited for: " + what, line: line)
            throw CancellationError()
        }
        // Ala stays on this phone, for the pictures of the pages
        let ala = Social(vault: .phone("social"), server: server), ola = phone()
        defer { ala.stop(); ola.stop() }
        try await ala.signInTest("Ala")
        try await ola.signInTest("Ola")
        try await until("the connections and the keys") { ala.connected && ola.connected && ala.keys.supported && ola.keys.supported }
        let a = try XCTUnwrap(ala.me?.id), o = try XCTUnwrap(ola.me?.id)

        let already = try await ala.invite("Ola")
        XCTAssertFalse(already)
        try await until("the invitation") { ola.incoming.map(\.name) == ["Ala"] }
        try await ola.accept(ola.incoming[0])
        try await until("each other") { ala.friends.first?.offline == false && ola.friends.first?.offline == false }

        // words, sealed on the way
        try await ala.openChat(o, false)
        try await ala.send(o, false, "Zażółć gęślą jaźń 🎮")
        try await until("the unread one") { ola.friends[0].unread == 1 && ola.unread == 1 }
        try await until("the notification") { Notices.shared.last == .init(tag: a, title: "Ala", text: "Zażółć gęślą jaźń 🎮", place: "chat", to: [a]) }
        try await ola.openChat(a, false)
        XCTAssertEqual(ola.chat?.messages.last?.text, "Zażółć gęślą jaźń 🎮")
        XCTAssertEqual(ola.chat?.messages.last?.sealed, true)
        XCTAssertTrue(ChatCrypto.isEncrypted(try XCTUnwrap(ola.chat?.messages.last?.raw.text("text"))))
        let mine = try XCTUnwrap(ala.chat?.messages.last), chat = try XCTUnwrap(ala.chat)
        XCTAssertTrue(chat.canEdit(mine, a))
        XCTAssertFalse(chat.canEdit(mine, o))
        try await ala.edit(chat, mine, "Poprawione")
        try await until("the change") { ola.chat?.messages.last?.text == "Poprawione" && ola.chat?.messages.last?.edited == true }
        ola.type(to: a)
        try await until("typing") { ala.typing == [o] }

        // a picture
        let red = UIGraphicsImageRenderer(size: CGSize(width: 90, height: 60)).pngData { UIColor.red.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 90, height: 60)) }
        try await ola.sendPicture(a, false, red)
        try await until("the picture") { ala.chat?.messages.last?.picture != nil }
        let last = try XCTUnwrap(ala.chat?.messages.last), got = try await ala.picture(try XCTUnwrap(last.picture))
        XCTAssertEqual(UIImage(data: got)?.size.width, CGFloat(last.w))
        XCTAssertEqual(Double(last.w) / Double(last.h), 1.5)
        try await ala.send(o, false, "Do usunięcia")
        try await until("the one to delete") { ola.chat?.messages.last?.text == "Do usunięcia" }
        try await ala.delete(XCTUnwrap(ala.chat), XCTUnwrap(ala.chat?.messages.last))
        try await until("the deletion") { ola.chat?.messages.last?.deleted == true }
        do {
            try await ala.send(o, false, "  ")
            XCTFail("an empty message")
        } catch { XCTAssertEqual((error as? SocialError)?.code, "empty") }

        // a group
        let group = try await ala.newGroup("Ekipa", [o])
        try await until("the group") { ola.groups.map(\.name) == ["Ekipa"] }
        try await ala.openChat(group, true)
        XCTAssertEqual(ala.chat?.cannotRead, [])
        try await ala.send(group, true, "Cześć wszystkim")
        try await until("the group's message") { ola.groups[0].unread == 1 }
        try await ola.openChat(group, true)
        XCTAssertEqual(ola.chat?.messages.last?.text, "Cześć wszystkim")

        // a second device reads the history once the first one says yes
        let second = phone()
        defer { second.stop() }
        try await second.signInTest("Ola")
        try await until("the question about the new device") { ola.keys.pending.count == 1 && second.keys.supported }
        try await second.openChat(a, false)
        XCTAssertEqual(second.chat?.messages.first?.unreadable, true)
        XCTAssertEqual(ola.keys.pending[0].code, second.keys.code)
        try await ola.keys.decide(ola.keys.pending[0], true)
        try await until("the history") { second.chat?.messages.contains { $0.unreadable } == false }
        XCTAssertEqual(second.chat?.messages.first?.text, "Poprawione")
        XCTAssertTrue(ola.keys.pending.isEmpty)

        // a third one with the chat password
        try await ola.keys.setBackup("Zażółć gęślą 1")
        try await until("the backup") { ola.kept.shares.isEmpty && ola.keys.backupSince != nil }
        let third = phone()
        defer { third.stop() }
        try await third.signInTest("Ola")
        try await until("the backup on the third one") { third.keys.backupSince != nil }
        try await third.openChat(a, false)
        XCTAssertEqual(third.chat?.messages.first?.unreadable, true)
        do {
            try await third.keys.unlock("nie to hasło 1")
            XCTFail("a wrong password")
        } catch {}
        try await third.keys.unlock("Zażółć gęślą 1")
        try await until("the history with the password") { third.chat?.messages.contains { $0.unreadable } == false }
        try await until("the history wrapped anew") { third.kept.shares.isEmpty }
        let removed = try XCTUnwrap(ola.keys.devices.first { $0.id == third.key.device })
        try await ola.keys.revoke(removed)
        XCTAssertFalse(ola.keys.devices.contains { $0.id == third.key.device })

        // a profile given by a code
        let packed = URL.temporaryDirectory.appending(path: UUID().uuidString), zip = try ZipWriter(packed)
        try zip.put("modrinth.index.json", Data("{}".utf8))
        try zip.close()
        let pack = try Data(contentsOf: packed), code = try await ala.share(pack, "Żółw & 1+1", "26.3")
        let shares = try await ala.call("GET", "/v1/profile-shares").list("shares")
        XCTAssertEqual(shares.map { $0.text("name") }, ["Żółw & 1+1"])
        let copy = try await ola.shared(code)
        XCTAssertEqual(try Data(contentsOf: copy), pack)

        // a profile kept on the account, and changed on another device meanwhile
        let profile = Profile(dir: .temporaryDirectory.appending(path: UUID().uuidString), version: "26.3", name: "Mój")
        try FileManager.default.createDirectory(at: profile.dir, withIntermediateDirectories: true)
        try await CloudLink.keep(profile, [], 0, on: ala)
        let link = try XCTUnwrap(CloudLink.of(profile))
        XCTAssertEqual(link.revision, 1)
        try await CloudLink.keep(profile, [link.id], 0, on: ala)
        XCTAssertEqual([CloudLink.of(profile)?.id, CloudLink.of(profile).map { "\($0.revision)" }], [link.id, "2"])
        try link.save(profile)
        do {
            try await CloudLink.keep(profile, [link.id], 0, on: ala)
            XCTFail("an older copy over a newer one")
        } catch { XCTAssertEqual((error as? SocialError)?.code, "cloud_conflict") }
        try await CloudLink.keep(profile, [link.id], 0, on: ala, force: true)
        let account = try await ala.call("GET", "/v1/cloud-profiles").list("profiles")
        XCTAssertEqual(account.map { $0.text("name") }, ["Mój"])
        let back = try await ala.fromAccount(link.id)
        XCTAssertNotNil(Zip(back)?.read("modrinth.index.json"))

        do {
            // one that keeps itself up to date
            let usual = Profiles.root
            Profiles.root = .temporaryDirectory.appending(path: UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: Profiles.root); Profiles.root = usual }
            let own = try Profiles.create("Sam", "26.3")
            try await CloudLink.keep(own, [], 0, on: ala)
            var mine = try XCTUnwrap(CloudLink.of(own))
            (mine.auto, mine.sent) = (true, Date.now.addingTimeInterval(-60))
            try mine.save(own)
            let quiet = await CloudAuto.run(ala)
            XCTAssertNil(quiet)
            let after = try XCTUnwrap(CloudLink.of(own))
            XCTAssertEqual(after.revision, 2)
            XCTAssertTrue(after.auto)
            // changed on another device: the copy there stays, and the player is told
            try mine.save(own)
            let told = await CloudAuto.run(ala)
            XCTAssertEqual(told?.contains("Sam"), true)
            XCTAssertEqual([CloudLink.of(own)?.clash, CloudLink.of(own)?.auto], [true, true])
            let again = await CloudAuto.run(ala)
            XCTAssertNil(again)
            // deleted from the account: it does not come back by itself
            _ = try await ala.call("DELETE", "/v1/cloud-profiles/\(mine.id)")
            try mine.save(own)
            let gone = await CloudAuto.run(ala)
            XCTAssertNil(gone)
            XCTAssertEqual(CloudLink.of(own)?.auto, false)

            // the skin of an offline account
            let drawn = try SkinPaint(nil).skin()
            _ = try await ala.call("PUT", "/v1/me/offline-skins/Ala_offline", ["png": drawn.png.base64EncodedString(), "slim": true])
            let skins = OfflineSkins.read(try await ala.call("GET", "/v1/me/offline-skins"))
            XCTAssertEqual(skins.map(\.name), ["Ala_offline"])
            XCTAssertEqual(skins.first?.slim, true)
            let png = try await ola.download("/v1/skin/\(XCTUnwrap(skins.first).hash).png", auth: false)
            XCTAssertEqual(SkinPaint(try Skin(png)).pixels, SkinPaint(nil).pixels)
            _ = try await ala.call("DELETE", "/v1/me/offline-skins/Ala_offline")
        }

        // the clan and its news
        _ = try await ala.call("POST", "/v1/clans", ["tag": "TST", "name": "Klan testowy"])
        _ = try await ala.call("POST", "/v1/clans/invites", ["handle": "Ola"])
        let asked = try await ola.call("GET", "/v1/clans/mine").list("invites")
        XCTAssertEqual(asked.first?.object("clan")?.text("tag"), "TST")
        try await until("the clan's news") { ola.clanNews > 0 }

        // a community, where everyone reads as it is
        try await until("the communities") { ala.communities.there && ola.communities.there }
        let founded = try await ala.communities.act("POST", "", ["name": "Testowa", "tag": "", "description": "Opis", "visibility": "public", "joinMode": "open"])
        let club = try XCTUnwrap(founded.object("community")?.text("id"))
        try await ola.communities.act("POST", "/\(club)/join")
        let channel = try XCTUnwrap(ola.communities.community(club)?.channels.first { $0.canPost }?.id)
        try await ala.communities.open(club, channel)
        try await ola.communities.open(club, channel)
        try await ola.communities.send(XCTUnwrap(ola.communities.room), ["text": "Cześć, Ala"])
        try await until("the community's message") { ala.communities.room?.posts.last?.text == "Cześć, Ala" }
        let first = try XCTUnwrap(ala.communities.room?.posts.last)
        XCTAssertEqual(first.name, "Ola")
        XCTAssertTrue(ala.communities.community(club)!.can("deleteMessage", first.author))
        XCTAssertFalse(ola.communities.community(club)!.can("deleteMessage", first.author))
        try await ala.communities.change(first, "POST", "/reactions", ["emoji": "👍", "on": true])
        try await until("the reaction") { ola.communities.room?.posts.last?.j.list("reactions").first?.int("count") == 1 }
        XCTAssertEqual(ola.communities.room?.posts.last?.j.list("reactions").first?.yes("me"), false)
        XCTAssertEqual(ala.communities.room?.posts.last?.j.list("reactions").first?.yes("me"), true)
        try await ala.communities.send(XCTUnwrap(ala.communities.room), ["poll": ["question": "Gramy?", "options": ["Tak", "Nie"], "multiple": false] as Json, "lang": "pl"])
        try await until("the poll") { ola.communities.room?.posts.last?.pollOpen == true }
        try await ola.communities.change(XCTUnwrap(ola.communities.room?.posts.last), "POST", "/vote", ["options": [0]])
        try await until("the vote") { ala.communities.room?.posts.last?.poll?.int("voters") == 1 }
        XCTAssertEqual(ola.communities.room?.posts.last?.votes, [0])
        XCTAssertEqual(ala.communities.room?.posts.last?.votes, [])
        try await ola.communities.sendPicture(XCTUnwrap(ola.communities.room), red)
        try await until("the community's picture") { ala.communities.room?.posts.last?.picture != nil }
        let shot = try XCTUnwrap(ala.communities.room?.posts.last), bytes = try await ala.picture(XCTUnwrap(shot.picture), "/v1/communities/\(club)/images/")
        XCTAssertNotNil(UIImage(data: bytes))

        // its channels, roles, logo and log
        try await ala.communities.act("POST", "/\(club)/channels", ["name": "budowle", "readRole": "member", "postRole": "moderator", "readRoles": [String](), "writeRoles": [String]()])
        try await until("the new channel") { ola.communities.community(club)?.channels.first { $0.name == "budowle" }?.canPost == false }
        try await ala.communities.act("POST", "/\(club)/roles", ["name": "Budowniczy", "color": "#60a5fa", "permissions": ["pin"]])
        let given = try XCTUnwrap(ala.communities.community(club)?.givable.first)
        XCTAssertEqual(given.text("name"), "Budowniczy")
        try await ala.communities.act("POST", "/\(club)/members/\(o)/custom-role", ["role": given.text("id")])
        try await until("the role") { ola.communities.community(club)?.can("pin") == true }
        XCTAssertEqual(ola.communities.community(club)?.givable.count, 0)
        try await ala.communities.act("POST", "/\(club)/members/\(o)/custom-role", ["role": NSNull()])
        try await until("the role gone") { ola.communities.community(club)?.can("pin") == false }
        _ = try await ala.upload("/v1/communities/\(club)/logo", Social.logo(red), "image/png")
        try await ala.communities.load()
        XCTAssertEqual(ala.communities.community(club)?.j.has("logo"), true)
        let log = try await ala.call("GET", "/v1/communities/\(club)/log?limit=50").list("log")
        XCTAssertTrue(Set(log.map { $0.text("action") }).isSuperset(of: ["channel_create", "role_create", "member_role", "logo"]), "\(log)")
        ala.communities.close()
        ola.communities.close()

        // the game's way to all this
        let bridge = Bridge(ola, nil, version: "26.3", mod: "0.9.90")
        try await bridge.open()
        defer { bridge.close() }
        func game(_ method: String, _ path: String, _ body: Json? = nil, key: String? = nil) async throws -> (Int, Json) {
            var r = URLRequest(url: URL(string: "http://127.0.0.1:\(bridge.port)\(path)")!)
            r.httpMethod = method
            r.httpBody = body?.data
            r.setValue("Bearer " + (key ?? bridge.key), forHTTPHeaderField: "Authorization")
            let (data, answer) = try await URLSession.shared.data(for: r)
            return ((answer as! HTTPURLResponse).statusCode, Json.of(data))
        }
        let stranger = try await game("GET", "/state", key: "nie ten")
        XCTAssertEqual(stranger.0, 401)
        let state = try await game("GET", "/state").1
        XCTAssertTrue(state.yes("signedIn") && state.yes("connected"))
        let read = try await game("GET", "/v1/messages/\(a)?limit=10").1.list("messages")
        XCTAssertTrue(read.contains { $0.text("text") == "Poprawione" })
        let wrote = try await game("POST", "/v1/messages/\(a)", ["text": "Z gry"])
        XCTAssertEqual(wrote.1.object("message")?.text("text"), "Z gry")
        try await until("the words from the game") { ala.friends[0].unread > 0 }
        let since = try await game("GET", "/events?after=99999").1.int("seq")
        async let news = game("GET", "/events?after=\(since)")
        try await ala.send(o, false, "Do gry")
        let heard = try await news.1.list("events")
        XCTAssertEqual(heard.first { $0.text("type") == "message" }?.object("message")?.text("text"), "Do gry")
        for (method, path, body) in [("POST", "/v1/me", ["showServer": false]), ("GET", "/v1/keys/\(a)", nil), ("DELETE", "/v1/friends/\(a)", nil), ("GET", "/v1/me/../keys", nil)] as [(String, String, Json?)] {
            let no = try await game(method, path, body)
            XCTAssertEqual(no.0, 403, path)
        }
        // the wikis and the accounts of the game's menu
        let oak = try await game("GET", "/mc-wiki/article?lang=en&title=Oak%20Planks")
        XCTAssertEqual(oak.0, 200, "\(oak.1)")
        let picture = oak.1.list("blocks").compactMap { $0.object("img") ?? $0.list("spans").compactMap { $0.object("img") }.first }.first
        let drawn = try await game("GET", "/mc-wiki/image/" + (try XCTUnwrap(picture)).text("id"))
        XCTAssertEqual(drawn.0, 200)
        let unknown = try await game("GET", "/mc-wiki/image/" + String(repeating: "0", count: 20))
        XCTAssertEqual(unknown.0, 404)
        let accounts = try await game("GET", "/accounts").1
        XCTAssertTrue(accounts.has("accounts"))
        let nobody = try await game("POST", "/accounts/use", ["id": "nie ma"])
        XCTAssertEqual(nobody.1.text("error"), "no_account")
        let file = try await game("POST", "/chat/image", ["friend": a, "path": URL.documentsDirectory.appending(path: "social.json").path])
        XCTAssertEqual(file.1.text("error"), "not_a_screenshot")
        // Ala's world, which answers everything with the same: Ola's game reaches it through the server
        let echo = try NWListener(using: .tcp)
        echo.newConnectionHandler = { c in
            func again() { c.receive(minimumIncompleteLength: 1, maximumLength: 1000) { data, _, _, _ in if let data { c.send(content: data, completion: .contentProcessed { _ in again() }) } } }
            c.start(queue: .main)
            again()
        }
        echo.start(queue: .main)
        defer { echo.cancel() }
        try await until("Ala's world") { echo.port != nil && echo.state == .ready }
        ala.playing(["kind": "singleplayer", "version": "26.3", "since": 1])
        ala.lan.host(echo.port!.rawValue, ["name": "Swiat", "players": 1, "max": 8, "version": "26.3"])
        try await until("Ola sees the open world") { ola.friends[0].lan }
        let door = try await game("POST", "/lan/join", ["host": a]).1.int("port")
        let visitor = NWConnection(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: UInt16(door))!, using: .tcp)
        var answer = Data()
        visitor.start(queue: .main)
        visitor.send(content: Data("czesc".utf8), completion: .contentProcessed { _ in })
        visitor.receive(minimumIncompleteLength: 5, maximumLength: 5) { data, _, _, _ in answer = data ?? Data() }
        try await until("the answer from Ala's world") { answer == Data("czesc".utf8) }
        visitor.cancel()
        ala.lan.stop()
        try await until("the closed world") { !ola.friends[0].lan }
        ala.playing(nil)

        ola.playing(["kind": "server", "server": "skyup.pl", "version": "26.3", "since": 1])
        try await until("where Ola plays") { ala.friends[0].server == "skyup.pl" }

        // what the pictures of the pages show
        try await ala.markRead(o, false)
        ala.closeChat()
        try await ola.openChat(a, false)
        for text in ["Hej, grasz dziś?", "Jestem na skyup.pl"] { try await ola.send(a, false, text) }
        try await ola.inviteToPlay(a, "skyup.pl")
        try await until("the last ones") { ala.friends[0].unread == 3 }

        // a session ended elsewhere ends here too
        await second.signOut()
        XCTAssertFalse(second.signedIn)
        XCTAssertNotNil(second.kept.key, "the chat key stays")
    }
}
