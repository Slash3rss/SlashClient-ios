import CryptoKit
import ImageIO
import SwiftUI

/// A skin picture as the game wants it, and whether its arms are the thin ones.
struct Skin: Equatable, @unchecked Sendable {
    /// Mojang takes no bigger file.
    static let most = 24 * 1024
    let png: Data
    var slim: Bool
    /// Always 64x64: an old 64x32 skin gets its left arm and leg mirrored from the right ones, as in the game.
    let picture: CGImage
    var hash: String { Insecure.SHA1.hash(data: png).map { String(format: "%02x", $0) }.joined() }

    /// Without `slim` the picture itself says which arms it has.
    init(_ png: Data, slim: Bool? = nil) throws {
        guard png.starts(with: [0x89, 0x50]), let source = CGImageSourceCreateWithData(png as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil), image.width == 64, image.height == 64 || image.height == 32,
              let canvas = CGContext(data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 256, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let memory = canvas.data else {
            throw Problem(t("Skin musi być obrazkiem PNG 64×64 albo 64×32.", "A skin must be a PNG picture of 64×64 or 64×32."))
        }
        canvas.setBlendMode(.copy)
        canvas.draw(image, in: CGRect(x: 0, y: 64 - image.height, width: 64, height: image.height))
        let dots = memory.bindMemory(to: UInt32.self, capacity: 64 * 64)
        func clear(_ x: Int, _ y: Int) -> Bool { dots[y * 64 + x] >> 24 < 128 }
        if image.height == 32 {
            // the oldest skins have no transparency: the game then shows no hat, not a black box
            if !(0..<32).contains(where: { y in (32..<64).contains { clear($0, y) } }) { for y in 0..<16 { for x in 32..<64 { dots[y * 64 + x] = 0 } } }
            for (from, to) in [(0, 16), (40, 32)] {
                for y in 0..<16 {
                    for x in 0..<16 where y >= 4 || (4..<12).contains(x) {
                        let mirrored = y < 4 ? (x < 8 ? 11 - x : 19 - x) : x < 12 ? 11 - x : 27 - x
                        dots[(48 + y) * 64 + to + x] = dots[(16 + y) * 64 + from + mirrored]
                    }
                }
            }
        }
        self.png = png
        // thin arms leave the last column of the arm empty
        self.slim = slim ?? (dots[20 * 64 + 54] >> 24 == 0)
        picture = canvas.makeImage()!
    }

    /// The face with what is worn over it.
    var head: UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8), format: format).image { _ in
            for x in [8, 40] { UIImage(cgImage: picture.cropping(to: CGRect(x: x, y: 8, width: 8, height: 8))!).draw(at: .zero) }
        }
    }
}

/// A cape the account owns. Without a picture it can still be put on.
struct Cape: Identifiable, Equatable, @unchecked Sendable { let id, name: String; var worn: Bool; let picture: CGImage? }

/// A skin kept on the phone under the player's own name for it.
struct Kept: Identifiable { let file: URL, skin: Skin, name: String; var id: String { file.lastPathComponent } }

enum Skins {
    private static let api = "https://api.minecraftservices.com/minecraft/profile"
    private static let files = FileManager.default
    nonisolated(unsafe) static var folder = URL.applicationSupportDirectory.appending(path: "skins")

    /// The skin others see now, or nil when the account has only a default one.
    static func current(_ account: Account) async throws -> Skin? {
        guard account.offline else { return try await current(account.uuid) }
        if let own = try await OfflineSkins.skin(account.name) { return own }
        // without its own skin an offline one looks like the bought account of the same nick, as on a PC
        let id = Json.of(try await ask("https://api.mojang.com/users/profiles/minecraft/" + account.name).1).text("id")
        return id.isEmpty ? nil : try await current(id)
    }

    static func current(_ uuid: String) async throws -> Skin? {
        struct About: Decodable { struct Property: Decodable { let name, value: String }; let properties: [Property] }
        struct Worn: Decodable { struct All: Decodable { let SKIN: One? }; struct One: Decodable { struct Kind: Decodable { let model: String? }; let url: String; let metadata: Kind? }; let textures: All }
        let (_, about) = try await ask("https://sessionserver.mojang.com/session/minecraft/profile/" + uuid.replacingOccurrences(of: "-", with: ""))
        guard !about.isEmpty, let text = try JSONDecoder().decode(About.self, from: about).properties.first(where: { $0.name == "textures" })?.value, let data = Data(base64Encoded: text),
              let skin = try JSONDecoder().decode(Worn.self, from: data).textures.SKIN, let png = try await texture(skin.url) else { return nil }
        return try Skin(png, slim: skin.metadata?.model == "slim")
    }

    private static func texture(_ url: String) async throws -> Data? {
        let url = url.replacingOccurrences(of: "http://", with: "https://")
        guard url.hasPrefix("https://textures.minecraft.net/") else { return nil }
        return try await ask(url).1
    }

    /// Every cape the account owns.
    static func capes(_ account: Account) async throws -> [Cape] {
        struct Mine: Decodable { struct One: Decodable { let id: String; let alias, state, url: String? }; let capes: [One]? }
        let (status, body) = try await ask(api, token: account.token)
        try check(status, "")
        var out: [Cape] = []
        for c in try JSONDecoder().decode(Mine.self, from: body).capes ?? [] {
            let data = try? await texture(c.url ?? ""), picture = data.flatMap { UIImage(data: $0)?.cgImage }
            out.append(Cape(id: c.id, name: c.alias ?? "", worn: c.state == "ACTIVE", picture: picture?.width == 64 && picture?.height == 32 ? picture : nil))
        }
        return out
    }

    /// Puts a cape on, or with nil takes it off. The cape stays the account's either way.
    static func wear(_ account: Account, _ cape: String?) async throws {
        let body = try cape.map { try JSONEncoder().encode(["capeId": $0]) }
        let (status, _) = try await ask(api + "/capes/active", token: account.token, method: cape == nil ? "DELETE" : "PUT", type: "application/json", body: body)
        try check(status, t("Minecraft nie przyjął tej peleryny.", "Minecraft did not accept this cape."))
    }

    static func upload(_ account: Account, _ skin: Skin, _ name: String?) async throws {
        guard skin.png.count <= Skin.most else { throw tooBig }
        // the skin worn so far stays on the phone, to go back to
        do { if let old = try await current(account.uuid) { try keep(old, nil) } } catch {
            throw Problem(t("Nie udało się zapisać obecnego skina, więc nic nie zmieniamy. Spróbuj za minutę.", "Your present skin could not be saved, so nothing was changed. Try again in a minute."))
        }
        let line = "slash" + UUID().uuidString
        var body = Data("--\(line)\r\nContent-Disposition: form-data; name=\"variant\"\r\n\r\n\(skin.slim ? "slim" : "classic")\r\n--\(line)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"skin.png\"\r\nContent-Type: image/png\r\n\r\n".utf8)
        body += skin.png + Data("\r\n--\(line)--\r\n".utf8)
        let (status, _) = try await ask(api + "/skins", token: account.token, method: "POST", type: "multipart/form-data; boundary=\(line)", body: body)
        try check(status, t("Minecraft nie przyjął tego skina.", "Minecraft did not accept this skin."))
        try keep(skin, name)
    }

    static var tooBig: Problem { Problem(t("Plik skina jest za duży (najwyżej 24 KB).", "The skin file is too big (24 KB at most).")) }

    private static func check(_ status: Int, _ refused: String) throws {
        switch status {
        case 200, 204: return
        case 400: throw Problem(refused)
        case 401, 403: throw Problem(t("Sesja wygasła. Wejdź w „Konta” i zaloguj się jeszcze raz.", "The session expired. Open “Accounts” and sign in again."))
        case 429: throw Problem(t("Za dużo zmian naraz. Spróbuj za minutę.", "Too many changes at once. Try again in a minute."))
        default: throw Problem("Minecraft \(status)")
        }
    }

    // ---- on the phone

    private static var list: URL { folder.appending(path: "names.json") }
    private static func names() -> [String: String] { (try? Data(contentsOf: list)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:] }

    static func rename(_ file: String, _ name: String) throws {
        var all = names()
        all[file] = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try JSONEncoder().encode(all).write(to: list, options: .atomic)
    }

    /// From the phone only: an account that wears it still does.
    static func forget(_ k: Kept) throws {
        try files.removeItem(at: k.file)
        try rename(k.id, "")
    }

    static func keep(_ s: Skin, _ name: String?) throws {
        let file = s.hash + (s.slim ? "-slim.png" : ".png")
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        try s.png.write(to: folder.appending(path: file), options: .atomic)
        // a name the player gave it stays when the same skin is worn again
        if let name, names()[file, default: ""].isEmpty { try rename(file, name) }
    }

    /// Skins worn before, the newest first.
    static func kept() -> [Kept] {
        let names = names()
        return ((try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "png" }.map { ($0, Worlds.changed($0)) }.sorted { $0.1 > $1.1 }.compactMap { file, _ in
            guard let png = try? Data(contentsOf: file), let skin = try? Skin(png, slim: file.lastPathComponent.hasSuffix("-slim.png")) else { return nil }
            let name = names[file.lastPathComponent] ?? ""
            return Kept(file: file, skin: skin, name: name.isEmpty ? "Skin" : name)
        }
    }

    // ---- heads

    private static func headFile(_ uuid: String) -> URL { URL.cachesDirectory.appending(path: "heads/\(uuid.filter { $0.isHexDigit }).png") }
    /// As last seen; nil before the first time.
    static func savedHead(_ uuid: String) -> UIImage? { UIImage(contentsOfFile: headFile(uuid).path) }

    static func head(_ account: Account) async throws -> UIImage? {
        guard let head = try await current(account)?.head else { return nil }
        let file = headFile(account.uuid)
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try head.pngData()?.write(to: file, options: .atomic)
        return head
    }

    /// No body when there is nothing under the address.
    private static func ask(_ address: String, token: String? = nil, method: String = "GET", type: String? = nil, body: Data? = nil) async throws -> (Int, Data) {
        guard let url = URL(string: address) else { throw Problem(address) }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = method
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpBody = body
            request.setValue(type, forHTTPHeaderField: "Content-Type")
        }
        let (data, answer) = try await URLSession.shared.data(for: request), status = (answer as? HTTPURLResponse)?.statusCode ?? 0
        if token == nil, ![200, 204, 404].contains(status) { throw Problem("Skin \(status)") }
        return (status, status == 200 ? data : Data())
    }
}

/// A box of the player's body: its corner and size in skin pixels, where its picture starts, and how far the outer layer stands off.
private struct Box { let x, y, z: Double, w, h, d, u, v, outerU, outerV: Int, off: Double }

/// The player in the skin, turned with a finger; `back` shows them from behind first. Seen without perspective, each side of a box is a plain slanted picture.
struct SkinView: View {
    let skin: Skin
    var cape: CGImage?
    var turning = true
    var back = false
    @State private var turned = 0.0
    @GestureState private var drag = 0.0

    private static let cloak = Box(x: -5, y: 8, z: 2.3, w: 10, h: 16, d: 1, u: 0, v: 0, outerU: 0, outerV: 0, off: 0)
    private static func boxes(_ slim: Bool) -> [Box] {
        let arm = slim ? 3 : 4
        return [
            Box(x: -4, y: 0, z: -4, w: 8, h: 8, d: 8, u: 0, v: 0, outerU: 32, outerV: 0, off: 0.5), Box(x: -4, y: 8, z: -2, w: 8, h: 12, d: 4, u: 16, v: 16, outerU: 16, outerV: 32, off: 0.25),
            Box(x: -4 - Double(arm), y: 8, z: -2, w: arm, h: 12, d: 4, u: 40, v: 16, outerU: 40, outerV: 32, off: 0.25), Box(x: 4, y: 8, z: -2, w: arm, h: 12, d: 4, u: 32, v: 48, outerU: 48, outerV: 48, off: 0.25),
            Box(x: -4, y: 20, z: -2, w: 4, h: 12, d: 4, u: 0, v: 16, outerU: 0, outerV: 32, off: 0.25), Box(x: 0, y: 20, z: -2, w: 4, h: 12, d: 4, u: 16, v: 48, outerU: 0, outerV: 48, off: 0.25),
        ]
    }

    var body: some View {
        let turn = (back ? 2.6 : 0.5) + turned + drag / 90
        Canvas { canvas, size in draw(canvas, size, turn) }
            .contentShape(.rect)
            // beside the page's own scrolling, not instead of it
            .simultaneousGesture(DragGesture(minimumDistance: 8).updating($drag) { value, now, _ in now = value.translation.width }.onEnded { turned += $0.translation.width / 90 }, including: turning ? .all : .none)
            .accessibilityLabel("Skin")
    }

    private func draw(_ canvas: GraphicsContext, _ size: CGSize, _ turn: Double) {
        let scale = min(size.height / 36, size.width / 20), pitch = 0.22
        // to the screen: across, down, and how near
        func spot(_ x: Double, _ y: Double, _ z: Double) -> (x: Double, y: Double, near: Double) {
            let nx = x * cos(turn) + z * sin(turn), nz = z * cos(turn) - x * sin(turn)
            return (size.width / 2 + nx * scale, size.height / 2 + ((y - 16) * cos(pitch) + nz * sin(pitch)) * scale, nz * cos(pitch) - (y - 16) * sin(pitch))
        }
        func near(_ b: Box) -> Double { spot(b.x + Double(b.w) / 2, b.y + Double(b.h) / 2, b.z + Double(b.d) / 2).near }
        func paint(_ b: Box, outer: Bool, _ picture: CGImage, cloak: Bool) {
            let fine = picture.width / 64, o = outer ? b.off : 0, u = outer ? b.outerU : b.u, v = outer ? b.outerV : b.v, w = b.w, h = b.h, d = b.d
            let x0 = b.x - o, y0 = b.y - o, z0 = b.z - o, x1 = b.x + Double(w) + o, y1 = b.y + Double(h) + o, z1 = b.z + Double(d) + o
            // the cape hangs with its picture's front outwards, so it is drawn as a box turned around
            func place(_ x: Double, _ y: Double, _ z: Double) -> CGPoint { let s = cloak ? spot(-x, y, -z) : spot(x, y, z); return CGPoint(x: s.x, y: s.y) }
            // each side: its part of the picture, then where that part's top left, top right and bottom left corners go
            func side(_ px: Int, _ py: Int, _ w: Int, _ h: Int, _ a: CGPoint, _ r: CGPoint, _ l: CGPoint) {
                guard (r.x - a.x) * (l.y - a.y) - (r.y - a.y) * (l.x - a.x) > 0, let part = picture.cropping(to: CGRect(x: px * fine, y: py * fine, width: w * fine, height: h * fine)) else { return } // faces away
                var one = canvas
                one.concatenate(CGAffineTransform(a: (r.x - a.x) / Double(w), b: (r.y - a.y) / Double(w), c: (l.x - a.x) / Double(h), d: (l.y - a.y) / Double(h), tx: a.x, ty: a.y))
                one.draw(Image(decorative: part, scale: 1).interpolation(.none), in: CGRect(x: 0, y: 0, width: w, height: h))
            }
            side(u + d, v, w, d, place(x0, y0, z0), place(x1, y0, z0), place(x0, y0, z1))
            side(u + d + w, v, w, d, place(x0, y1, z1), place(x1, y1, z1), place(x0, y1, z0))
            side(u, v + d, d, h, place(x0, y0, z0), place(x0, y0, z1), place(x0, y1, z0))
            side(u + d, v + d, w, h, place(x0, y0, z1), place(x1, y0, z1), place(x0, y1, z1))
            side(u + d + w, v + d, d, h, place(x1, y0, z1), place(x1, y0, z0), place(x1, y1, z1))
            side(u + 2 * d + w, v + d, w, h, place(x1, y0, z0), place(x0, y0, z0), place(x1, y1, z0))
        }
        let parts = Self.boxes(skin.slim), front = cos(turn) >= 0
        func hang() { if let cape { paint(Self.cloak, outer: false, cape, cloak: true) } }
        // the cape is behind everything, or seen from the back in front of it; the head, seen a little from above, always covers what is under it
        if front { hang() }
        for b in parts.dropFirst().sorted(by: { near($0) < near($1) }) { for outer in [false, true] { paint(b, outer: outer, skin.picture, cloak: false) } }
        if !front { hang() }
        for outer in [false, true] { paint(parts[0], outer: outer, skin.picture, cloak: false) }
    }
}
