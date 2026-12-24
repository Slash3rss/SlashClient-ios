import Foundation

/// Skins of offline accounts, as on a PC: the SlashClient account keeps them by nick, and players with our mod see them on the same
/// server. The list is also kept in a file, for a game started without a connection.
enum OfflineSkins {
    struct One: Equatable { let name, hash: String, slim: Bool }
    nonisolated(unsafe) static var file = URL.applicationSupportDirectory.appending(path: "offline-skins.json")

    /// From the server's answer or the kept file; what is not a skin's name and hash is left out, for it goes to Java.
    static func read(_ j: Json) -> [One] {
        j.list("skins").map { One(name: $0.text("name"), hash: $0.text("hash"), slim: $0.yes("slim")) }
            .filter { !$0.name.isEmpty && $0.hash.range(of: #"^[0-9a-f]{8,64}\z"#, options: .regularExpression) != nil }
    }

    static func known() -> [One] { (try? Data(contentsOf: file)).map { read(Json.of($0)) } ?? [] }
    static func of(_ list: [One], _ nick: String) -> One? { list.first { $0.name.lowercased() == nick.lowercased() } }

    /// What tells our mod the player's own skin.
    static func java(_ account: Account?) -> [String] {
        guard let account, account.offline, let one = of(known(), account.name) else { return [] }
        return ["-Dslashclient.offlineSkin=" + one.hash] + (one.slim ? ["-Dslashclient.offlineSkinSlim=true"] : [])
    }

    /// Asks the server; nil when it does not have them. Signed out there are none.
    @MainActor private static func refresh() async throws -> [One]? {
        var j: Json = ["skins": [Json]()]
        do { if Social.shared.signedIn { j = try await Social.shared.call("GET", "/v1/me/offline-skins") } } catch let e as SocialError where e.status == 404 { return nil }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try j.data.write(to: file, options: .atomic)
        return read(j)
    }

    /// The skin set for this nick, or nil. Without a connection the one known before.
    @MainActor static func skin(_ nick: String) async throws -> Skin? {
        let asked = try? await refresh()
        guard let one = of(asked ?? known(), nick) else { return nil }
        let kept = URL.cachesDirectory.appending(path: "offline-skins/\(one.hash).png")
        if let png = try? Data(contentsOf: kept), let skin = try? Skin(png, slim: one.slim) { return skin }
        let png = try await Social.shared.download("/v1/skin/\(one.hash).png", auth: false), skin = try Skin(png, slim: one.slim)
        try FileManager.default.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true)
        try png.write(to: kept, options: .atomic)
        return skin
    }

    @MainActor static func set(_ nick: String, _ skin: Skin, _ name: String?) async throws {
        try await change("PUT", nick, ["png": skin.png.base64EncodedString(), "slim": skin.slim])
        try Skins.keep(skin, name)
    }

    @MainActor static func remove(_ nick: String) async throws { try await change("DELETE", nick, nil) }

    @MainActor private static func change(_ method: String, _ nick: String, _ body: Json?) async throws {
        do { _ = try await Social.shared.call(method, "/v1/me/offline-skins/" + nick, body) } catch let e as SocialError {
            switch e.code {
            case "bad_name": throw Problem(t("Skin można ustawić tylko dla nicku z liter, cyfr i _ (najwyżej 16 znaków).", "A skin can be set only for a nick of letters, digits and _ (16 at most)."))
            case "bad_skin", "too_large": throw Problem(t("Serwer nie przyjął tego skina.", "The server did not accept this skin."))
            case "too_many": throw Problem(t("Masz już najwięcej skinów dla kont offline. Usuń skin z innego konta offline.", "You already have the most skins for offline accounts. Remove the skin of another offline account."))
            case "not_found": throw Problem(t("Ten serwer nie przechowuje skinów kont offline.", "This server does not keep skins of offline accounts."))
            default: throw e
            }
        }
        // the change itself is done, so a failure here only waits for the next look
        _ = try? await refresh()
    }
}
