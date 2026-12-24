import CryptoKit
import UIKit

/// The player's own options for the game's Java; core.js knows which would stop the game.
struct JavaArgs: Decodable {
    let args, wrong: [String]

    static func of(_ text: String, _ p: Profile) async throws -> JavaArgs { try await Core.shared.call("javaArgs", text, "\(Weak.memory(p, Settings.memory))") }
}

/// The settings of our HUD as a code, the same as in the game, on Android and on a PC (its hudShare.ts).
enum HudCode {
    private static let prefix = "SCHUD1:", file = "slashclient-hud.json"
    /// The helpers servers may ban for, and whether the player read the warning about them.
    private static let own = ["assistWarned", "autoClicker", "autoTool", "autoRefill"]

    private static func now(_ p: Profile) -> Data? { (try? Data(contentsOf: ConfigFiles.root(p).appending(path: file))).flatMap { (try? JSONSerialization.jsonObject(with: $0)) is Json ? $0 : nil } }

    static func encode(_ json: Data) throws -> String {
        // what Apple calls zlib is the bare deflate that the game writes
        let small = try (json as NSData).compressed(using: .zlib) as Data
        return prefix + small.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func decode(_ code: String) throws -> Json {
        let s = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.hasPrefix(prefix) else { throw Problem(t("W schowku nie ma kodu ustawień SlashClient. Skopiuj go najpierw.", "There is no code of SlashClient settings on the clipboard. Copy one first.")) }
        var text = s.dropFirst(prefix.count).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/").replacingOccurrences(of: "=", with: "")
        text += String(repeating: "=", count: (4 - text.count % 4) % 4)
        // a real one is a few KB
        guard text.count < 64 << 10, let small = Data(base64Encoded: text), let json = try? (small as NSData).decompressed(using: .zlib) as Data, json.count <= 256 << 10,
              let new = (try? JSONSerialization.jsonObject(with: json)) as? Json, new["modules"] is Json
        else { throw Problem(t("Kod ustawień SlashClient jest uszkodzony.", "The code of SlashClient settings is damaged.")) }
        return new
    }

    static func copy(_ p: Profile) throws -> String {
        guard let now = now(p) else { throw Problem(t("Ten profil nie ma jeszcze ustawień HUD. Uruchom w nim grę albo wklej kod.", "This profile has no HUD settings yet. Start the game in it, or paste a code.")) }
        return try encode(now)
    }

    /// The settings from before stay as the previous version of the file, which the editor of settings files brings back.
    static func paste(_ p: Profile, _ code: String) throws {
        var new = try decode(code)
        let mine = now(p).map(Json.of) ?? [:]
        // somebody else's code must not switch them on without the warning
        for key in own { new[key] = mine[key] }
        try ConfigFiles.put(p, file, JSONSerialization.data(withJSONObject: new, options: .prettyPrinted))
    }
}

/// Every picture a profile ever had for its icon, kept once, so any profile can take it again (iconLibrary.ts on a PC).
enum IconLibrary {
    nonisolated(unsafe) static var folder = URL.applicationSupportDirectory.appending(path: "icons")
    private static let files = FileManager.default

    /// Those of the profiles go in first, so a picture is here before another one takes its place. The newest first; `used` when a profile has it.
    static func list() -> [(file: URL, used: Bool)] {
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        let used = Set(Profiles.all().compactMap { p -> String? in
            guard let name = (try? Install.sha1(p.icon)).map({ $0.prefix(16) + ".png" }) else { return nil }
            let to = folder.appending(path: name)
            if !files.fileExists(atPath: to.path) { try? files.copyItem(at: p.icon, to: to) }
            return name
        })
        return ((try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "png" }
            .sorted { Worlds.changed($0) > Worlds.changed($1) }.map { ($0, used.contains($0.lastPathComponent)) }
    }

    static func use(_ p: Profile, _ icon: URL) throws {
        try files.createDirectory(at: p.icon.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contentsOf: icon).write(to: p.icon, options: .atomic)
        try files.setAttributes([.modificationDate: Date.now], ofItemAtPath: icon.path)
    }
}

/// A file of settings as the player edits it: with "\n" line ends and no mark at its start, which `crlf` and `bom` put back on save.
struct ConfigText: Identifiable {
    let path: String, text: String, crlf: Bool, bom: Bool, at: Date
    var id: String { path }
}

/// The files in a profile's config folder, for the editor (configFiles.ts of the launcher for a PC). A path that leads out of the folder is refused.
enum ConfigFiles {
    /// Bigger ones are a log or a cache, not settings.
    private static let max = 2 << 20
    private static let files = FileManager.default

    /// The game or a mod wrote the file after it was opened.
    struct Changed: Error {}

    static func root(_ p: Profile) -> URL { p.dir.appending(path: "config", directoryHint: .isDirectory) }

    private static func place(_ p: Profile, _ path: String) throws -> URL {
        let root = root(p), file = root.appending(path: path)
        // the real place, so a link in the folder does not lead out of it either
        guard !path.isEmpty, !path.split(separator: "/").contains(".."), file.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path + "/") else { throw Problem(t("Nieprawidłowa ścieżka pliku.", "This path is not allowed.")) }
        return file
    }

    static func list(_ p: Profile) -> [(path: String, size: Int)] {
        let root = root(p), all = files.enumerator(atPath: root.path)
        var out: [(path: String, size: Int)] = []
        while let path = all?.nextObject() as? String, out.count < 5000 {
            guard let about = all?.fileAttributes, about[.type] as? FileAttributeType == .typeRegular, !path.hasSuffix(".part") else { continue }
            out.append((path, about[.size] as? Int ?? 0))
        }
        return out.sorted { $0.path.localizedCaseInsensitiveCompare($1.path) == .orderedAscending }
    }

    private static func tooBig(_ size: Int) -> Problem { Problem(t("Plik jest za duży do edycji (\(size >> 10) KB, najwyżej \(max >> 10) KB).", "The file is too big to edit (\(size >> 10) KB, \(max >> 10) KB at most).")) }

    static func read(_ p: Profile, _ path: String) throws -> ConfigText {
        let file = try place(p, path), at = Worlds.changed(file)
        guard let data = try? Data(contentsOf: file) else { throw Problem(t("Nie ma już tego pliku.", "This file is gone.")) }
        if data.count > max { throw tooBig(data.count) }
        // a file in another encoding would lose letters when saved
        guard !data.prefix(8192).contains(0), var text = String(data: data, encoding: .utf8) else { throw Problem(t("To nie jest plik tekstowy, więc nie da się go tu edytować.", "This is not a text file, so it cannot be edited here.")) }
        let bom = data.starts(with: [0xEF, 0xBB, 0xBF]), crlf = text.contains("\r\n")
        if text.unicodeScalars.first == "\u{FEFF}" { text = String(text.unicodeScalars.dropFirst()) }
        return ConfigText(path: path, text: text.replacingOccurrences(of: "\r\n", with: "\n"), crlf: crlf, bom: bom, at: at)
    }

    /// The one version before the last save.
    static func previous(_ p: Profile, _ path: String) -> URL { p.dir.appending(path: ".slashclient/config-previous/" + path) }

    /// Saves the edited text; what was in the file goes to previous().
    static func write(_ p: Profile, _ was: ConfigText, _ text: String, force: Bool = false) throws -> ConfigText {
        let file = try place(p, was.path)
        if !force, files.fileExists(atPath: file.path), Worlds.changed(file) != was.at { throw Changed() }
        var data = Data(was.bom ? [0xEF, 0xBB, 0xBF] : [])
        data.append(Data((was.crlf ? text.replacingOccurrences(of: "\n", with: "\r\n") : text).utf8))
        if data.count > max { throw tooBig(data.count) }
        try put(p, was.path, data)
        return ConfigText(path: was.path, text: text, crlf: was.crlf, bom: was.bom, at: Worlds.changed(file))
    }

    static func put(_ p: Profile, _ path: String, _ data: Data) throws {
        let file = try place(p, path), before = previous(p, path)
        for one in [file, before] { try files.createDirectory(at: one.deletingLastPathComponent(), withIntermediateDirectories: true) }
        if let old = try? Data(contentsOf: file) { try old.write(to: before, options: .atomic) }
        try data.write(to: file, options: .atomic)
    }

    /// The version before the last save is back, and the present one is now the previous: done twice, it changes nothing.
    static func back(_ p: Profile, _ path: String) throws { try put(p, path, Data(contentsOf: previous(p, path))) }

    /// The file steps aside, and its mod writes a new one with its defaults at the next start.
    static func defaults(_ p: Profile, _ path: String) throws {
        let file = try place(p, path)
        var aside = URL(filePath: file.path + ".bak"), n = 1
        while files.fileExists(atPath: aside.path) { n += 1; aside = URL(filePath: file.path + ".\(n).bak") }
        try files.moveItem(at: file, to: aside)
    }
}
