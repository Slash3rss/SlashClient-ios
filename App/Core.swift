import Foundation
import JavaScriptCore

let polish = Locale.preferredLanguages.first?.hasPrefix("pl") ?? false

/// Every text in the app: Polish for phones in Polish, English for the rest.
func t(_ pl: String, _ en: String) -> String { polish ? pl : en }

/// A problem in words for the player.
struct Problem: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

struct Account: Codable, Sendable, Equatable { let name, uuid, token, refresh: String; let expiresAt: Double }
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
struct Launch: Codable, Sendable { let main: String; let classpath: [String]; let assets: String }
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
        let source = Bundle.main.url(forResource: "core", withExtension: "js")!
        js.evaluateScript(try! String(contentsOf: source, encoding: .utf8), withSourceURL: source)
        core = js.objectForKeyedSubscript("core")
        core.invokeMethod("setPolish", withArguments: [polish])
    }

    func call<T: Decodable>(_ name: String, _ args: String...) async throws -> T {
        let json: String = try await withCheckedThrowingContinuation { waiting in
            let ok: @convention(block) (String) -> Void = { waiting.resume(returning: $0) }
            let fail: @convention(block) (String) -> Void = { waiting.resume(throwing: Problem($0)) }
            core.invokeMethod("run", withArguments: [name, args, unsafeBitCast(ok, to: AnyObject.self), unsafeBitCast(fail, to: AnyObject.self)])
        }
        do { return try JSONDecoder().decode(T.self, from: Data(json.utf8)) } catch { throw Problem("\(name): \(error) \(json.prefix(200))") }
    }

    private struct Request: Decodable { let url: String; let method: String?; let headers: [String: String]?; let body: String? }

    /// Status 0 means there was no answer at all.
    nonisolated private static func send(_ json: String) async -> (Int, String) {
        guard let r = try? JSONDecoder().decode(Request.self, from: Data(json.utf8)), let url = URL(string: r.url) else { return (0, "") }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = r.method ?? "GET"
        request.allHTTPHeaderFields = r.headers
        request.httpBody = r.body.map { Data($0.utf8) }
        guard let (data, answer) = try? await URLSession.shared.data(for: request) else { return (0, "") }
        return ((answer as? HTTPURLResponse)?.statusCode ?? 0, String(decoding: data, as: UTF8.self))
    }
}
