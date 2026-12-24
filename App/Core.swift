import Foundation
import CryptoKit
import JavaScriptCore

/// The language of the texts. The player's choice is kept where iOS keeps its own for one app, so the whole app follows it.
enum Language {
    private static let key = "AppleLanguages"
    /// "pl", "en", or empty for the phone's.
    static var chosen: String {
        get { UserDefaults.standard.string(forKey: "language") ?? "" }
        set {
            UserDefaults.standard.set(newValue, forKey: "language")
            if newValue.isEmpty { UserDefaults.standard.removeObject(forKey: key) } else { UserDefaults.standard.set([newValue], forKey: key) }
            polish = isPolish
        }
    }
    static var isPolish: Bool { (UserDefaults.standard.stringArray(forKey: key) ?? Locale.preferredLanguages).first?.hasPrefix("pl") ?? false }
}

nonisolated(unsafe) var polish = Language.isPolish

/// Every text in the app: Polish for phones in Polish, English for the rest.
func t(_ pl: String, _ en: String) -> String { polish ? pl : en }

/// A problem in words for the player.
struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

struct Account: Codable, Sendable, Equatable {
    let name, uuid, token, refresh: String; let expiresAt: Double
    /// Only a nick, for own worlds and servers that do not ask Mojang.
    var offline: Bool { refresh.isEmpty }
    var label: String { offline ? "\(name) (offline)" : name }

    /// With the same UUID that Minecraft itself and the launcher for a PC give this nick.
    static func offline(_ name: String) throws -> Account {
        guard name.range(of: "^[A-Za-z0-9_]{3,16}$", options: .regularExpression) != nil else {
            throw Problem(t("Nick musi mieć 3–16 znaków: litery bez polskich znaków, cyfry lub podkreślnik.", "A nick has 3–16 characters: letters a–z, digits or an underscore."))
        }
        var b = Array(Insecure.MD5.hash(data: Data("OfflinePlayer:\(name)".utf8)))
        b[6] = b[6] & 0x0F | 0x30
        b[8] = b[8] & 0x3F | 0x80
        let id = b.withUnsafeBytes { NSUUID(uuidBytes: $0.bindMemory(to: UInt8.self).baseAddress!) }.uuidString.lowercased()
        return Account(name: name, uuid: id, token: "0", refresh: "", expiresAt: 0)
    }
}
/// Everyone signed in on this phone, and who plays.
struct Accounts: Codable, Equatable {
    var all: [Account] = []
    var uuid = ""
    var chosen: Account? { all.first { $0.uuid == uuid } ?? all.first }

    /// A new one, or the same with a new token.
    mutating func put(_ a: Account) { if let i = all.firstIndex(where: { $0.uuid == a.uuid }) { all[i] = a } else { all.append(a) } }

    /// Before there could be a few, only the account itself was saved.
    init(saved data: Data) {
        if let list = try? JSONDecoder().decode(Accounts.self, from: data) { self = list } else if let one = try? JSONDecoder().decode(Account.self, from: data) { self.init([one]) } else { self.init() }
    }
    init(_ all: [Account] = []) { self.all = all }
}
struct DeviceCode: Decodable { let device, user, page: String; let interval: Double }
struct Poll: Decodable { let account: Account? }
struct GameFile: Decodable, Sendable { let path, url, sha1: String; let size: Int64? }
/// What starts the game: its main class, the jars Java reads and the list of its sounds and languages.
/// The rest came later than the first versions of the app, so an older note on the phone lacks it: `natives` is the folder of an older LWJGL's
/// libraries, `glfw` and `lwjgl2` say how the game wants its window, `log` its settings for Log4j, `named` where it looks for sounds by their names,
/// and `id`, `unpack` and `steps` are about NeoForge and Forge.
struct Launch: Codable, Sendable {
    struct Part: Codable, Sendable { let name, path: String }
    let main: String; let classpath: [String]; let assets: String
    var natives, log, named, id: String?, glfw, lwjgl2, applet, session: Bool?, java, game: [String]?, unpack: [Part]?, steps: [[String]]?
}
struct Plan: Decodable { let index: String; let files: [GameFile]; let launch: Launch }

/// Runs core/core.js, which is tested on a computer too, in the JavaScript engine that is part of iOS.
@MainActor
final class Core {
    static let shared = Core()
    private let js: JSContext
    private let core: JSValue

    private init() {
        js = JSContext()
        let http: @convention(block) (String, JSValue) -> Void = { request, done in
            Task { @MainActor in
                let (status, text) = await Core.send(request)
                done.call(withArguments: [status, text])
            }
        }
        js.setObject(unsafeBitCast(http, to: AnyObject.self), forKeyedSubscript: "hostHttp" as NSString)
        for name in ["core", "wiki"] {
            let source = Bundle.main.url(forResource: name, withExtension: "js")!
            js.evaluateScript(try! String(contentsOf: source, encoding: .utf8), withSourceURL: source)
        }
        core = js.objectForKeyedSubscript("core")
        speak()
    }

    /// In the language of the app.
    func speak() { core.invokeMethod("setPolish", withArguments: [polish]) }

    func call<T: Decodable>(_ name: String, _ args: String...) async throws -> T {
        let json = try await text(name, args)
        do { return try JSONDecoder().decode(T.self, from: Data(json.utf8)) } catch { throw Problem("\(name): \(error) \(json.prefix(200))") }
    }

    /// The answer as JSON.
    func text(_ name: String, _ args: [String]) async throws -> String {
        try await try await withCheckedThrowingContinuation { waiting in
            let ok: @convention(block) (String) -> Void = { waiting.resume(returning: $0) }
            let fail: @convention(block) (String) -> Void = { waiting.resume(throwing: Problem($0)) }
            core.invokeMethod("run", withArguments: [name, args, unsafeBitCast(ok, to: AnyObject.self), unsafeBitCast(fail, to: AnyObject.self)])
        }
    }

    private struct Request: Decodable { let url: String; let method: String?; let headers: [String: String]?; let body: String? }

    /// Status 0 means there was no answer at all.
    nonisolated private static func send(_ json: String) async -> (Int, String) {
        guard let r = try? JSONDecoder().decode(Request.self, from: Data(json.utf8)), let url = URL(string: r.url) else { return (0, "") }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = r.method ?? "GET"
        request.allHTTPHeaderFields = r.headers
        request.httpBody = r.body.map { Data($0.utf8) }
        guard var (data, answer) = try? await URLSession.shared.data(for: request) else { return (0, "") }
        // Mojang's servers share an address, and iOS a connection; one that does not serve this name says 421 and wants a new connection
        if (answer as? HTTPURLResponse)?.statusCode == 421, let again = try? await URLSession(configuration: .ephemeral).data(for: request) { (data, answer) = again }
        return ((answer as? HTTPURLResponse)?.statusCode ?? 0, String(decoding: data, as: UTF8.self))
    }
}
