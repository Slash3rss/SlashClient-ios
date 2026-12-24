import CryptoKit
import Foundation

/// A device's key for the chat; both halves as base64 DER, as the launcher for a PC writes them.
struct DeviceKey: Codable, Equatable, Sendable { let device, publicKey, privateKey: String }
struct PublicDevice: Equatable { let device, pub: String }
/// A message key wrapped later for one more device of the account, by device `by` that could open it.
struct ExtraWrap { let by, pub, iv, ct: String }
/// How to open a picture's bytes, and how big it is: what its message carries.
struct ImageKey { let key, iv: Data, type: String, w, h: Int }

typealias Json = [String: Any]
extension Dictionary where Key == String, Value == Any {
    func text(_ key: String) -> String { self[key] as? String ?? "" }
    func int(_ key: String) -> Int { (self[key] as? NSNumber)?.intValue ?? 0 }
    func yes(_ key: String) -> Bool { (self[key] as? NSNumber)?.boolValue ?? false }
    func object(_ key: String) -> Json? { self[key] as? Json }
    func list(_ key: String) -> [Json] { self[key] as? [Json] ?? [] }
    func has(_ key: String) -> Bool { self[key].map { !($0 is NSNull) } ?? false }
    var data: Data { (try? JSONSerialization.data(withJSONObject: self)) ?? Data() }
    static func of(_ data: Data) -> Json { (try? JSONSerialization.jsonObject(with: data)) as? Json ?? [:] }
}

/// End-to-end encryption of the chat, byte for byte the same as on a PC (src/main/chatCrypto.ts there has the whole picture):
/// a message is encrypted once with a fresh key, and that key is wrapped for every device that may read it.
enum ChatCrypto {
    static let prefix = "e2e1:"
    private static let spki = Data(base64Encoded: "MCowBQYDK2VuAyEA")!, pkcs8 = Data(base64Encoded: "MC4CAQAwBQYDK2VuBCIEIA==")!

    /// Why something about the chat's keys did not work, in one word; ChatKeys says it to the player.
    struct Refused: Error, Equatable { let why: String }
    private struct Bad: Error {}

    // Swift's own random numbers are the system's, made for keys
    static func bytes(_ n: Int) -> Data { Data((0..<n).map { _ in UInt8.random(in: 0...255) }) }

    static func newKey() -> DeviceKey {
        let key = Curve25519.KeyAgreement.PrivateKey()
        return DeviceKey(device: bytes(12).map { String(format: "%02x", $0) }.joined(), publicKey: (spki + key.publicKey.rawRepresentation).base64EncodedString(), privateKey: (pkcs8 + key.rawRepresentation).base64EncodedString())
    }

    private static func raw(_ der: String, _ head: Data) throws -> Data {
        guard let all = Data(base64Encoded: der), all.count == head.count + 32, all.starts(with: head) else { throw Bad() }
        return Data(all.dropFirst(head.count))
    }

    private static func wrapKey(_ own: DeviceKey, _ pub: String, _ info: String) throws -> SymmetricKey {
        let mine = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: raw(own.privateKey, pkcs8)), theirs = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: raw(pub, spki))
        return try mine.sharedSecretFromKeyAgreement(with: theirs).hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(), sharedInfo: Data(info.utf8), outputByteCount: 32)
    }

    private static func lock(_ key: SymmetricKey, _ data: Data, _ iv: Data, _ aad: Data) throws -> Data {
        let box = try AES.GCM.seal(data, using: key, nonce: AES.GCM.Nonce(data: iv), authenticating: aad)
        return box.ciphertext + box.tag
    }

    private static func unlock(_ key: SymmetricKey, _ data: Data, _ iv: Data, _ aad: Data) throws -> Data {
        guard data.count >= 16, iv.count == 12 else { throw Bad() }
        return try AES.GCM.open(AES.GCM.SealedBox(nonce: AES.GCM.Nonce(data: iv), ciphertext: data.dropLast(16), tag: data.suffix(16)), using: key, authenticating: aad)
    }

    private static func seal(_ key: SymmetricKey, _ data: Data, _ aad: String) throws -> Json {
        let iv = bytes(12)
        return ["iv": iv.base64EncodedString(), "ct": try lock(key, data, iv, Data(aad.utf8)).base64EncodedString()]
    }

    private static func open(_ key: SymmetricKey, _ j: Json, _ aad: String) throws -> Data {
        guard let iv = Data(base64Encoded: j.text("iv")), let ct = Data(base64Encoded: j.text("ct")) else { throw Bad() }
        return try unlock(key, ct, iv, Data(aad.utf8))
    }

    static func isEncrypted(_ text: String) -> Bool { text.hasPrefix(prefix) }

    private static func parse(_ text: String) -> Json { Json.of(Data(base64Encoded: String(text.dropFirst(prefix.count))) ?? Data()) }

    /// The public key the envelope says its sender's device has; it opens the message only together with that device's private key.
    static func senderKey(_ text: String) -> String { parse(text).text("pub") }
    static func envelopeDevices(_ text: String) -> Set<String> { Set((parse(text).object("keys") ?? [:]).keys) }

    /// The message key for this device: from its own wrap in the envelope, or else from one handed over to it later.
    static func messageKey(_ text: String, _ own: DeviceKey, _ aad: String, _ extra: ExtraWrap? = nil) -> Data? {
        let e = parse(text)
        if let mine = e.object("keys")?.object(own.device), let key = try? open(wrapKey(own, e.text("pub"), "slashclient-chat-v1|\(e.text("from"))|\(own.device)"), mine, aad), key.count == 32 { return key }
        guard let extra, let key = try? open(wrapKey(own, extra.pub, "slashclient-chat-rewrap-v1|\(extra.by)|\(own.device)"), ["iv": extra.iv, "ct": extra.ct], aad), key.count == 32 else { return nil }
        return key
    }

    static func openWithKey(_ text: String, _ key: Data, _ aad: String) -> String? { (try? open(SymmetricKey(data: key), parse(text), aad)).map { String(decoding: $0, as: UTF8.self) } }

    static func rewrap(_ key: Data, _ own: DeviceKey, _ to: PublicDevice, _ aad: String) throws -> ExtraWrap {
        let s = try seal(wrapKey(own, to.pub, "slashclient-chat-rewrap-v1|\(own.device)|\(to.device)"), key, aad)
        return ExtraWrap(by: own.device, pub: own.publicKey, iv: s.text("iv"), ct: s.text("ct"))
    }

    /// A short code of a device's key ("3FA2 91C0 77DE 0B14"), to compare on two devices.
    static func fingerprint(_ publicKey: String) -> String {
        let code = SHA256.hash(data: Data("slashclient-device|\(publicKey)".utf8)).prefix(8).map { String(format: "%02X", $0) }
        return stride(from: 0, to: 8, by: 2).map { code[$0] + code[$0 + 1] }.joined(separator: " ")
    }

    /// `aad` names the conversation, so the server cannot move the message to another one unnoticed.
    static func encrypt(_ text: String, _ own: DeviceKey, _ devices: [PublicDevice], _ aad: String) throws -> String {
        let key = bytes(32)
        var keys: Json = [:]
        for d in devices { keys[d.device] = try seal(wrapKey(own, d.pub, "slashclient-chat-v1|\(own.device)|\(d.device)"), key, aad) }
        var all = try seal(SymmetricKey(data: key), Data(text.utf8), aad)
        all["from"] = own.device
        all["pub"] = own.publicKey
        all["keys"] = keys
        return prefix + all.data.base64EncodedString()
    }

    // ---- pictures: the bytes with their own key, and that key in the message (chatImages.ts)

    static func sealImage(_ jpeg: Data, _ w: Int, _ h: Int) throws -> (Data, ImageKey) {
        let k = ImageKey(key: bytes(32), iv: bytes(12), type: "image/jpeg", w: w, h: h)
        return (try lock(SymmetricKey(data: k.key), jpeg, k.iv, Data()), k)
    }

    static func openImage(_ blob: Data, _ k: ImageKey) throws -> Data { try unlock(SymmetricKey(data: k.key), blob, k.iv, Data()) }

    static func keyText(_ k: ImageKey) -> String {
        String(decoding: (["v": 1, "key": k.key.base64EncodedString(), "iv": k.iv.base64EncodedString(), "type": k.type, "w": k.w, "h": k.h] as Json).data, as: UTF8.self)
    }

    static func parseKey(_ text: String) -> ImageKey? {
        let j = Json.of(Data(text.utf8))
        func side(_ name: String) -> Int { (1...16384).contains(j.int(name)) ? j.int(name) : 0 }
        guard j.int("v") == 1, let key = Data(base64Encoded: j.text("key")), key.count == 32, let iv = Data(base64Encoded: j.text("iv")), iv.count == 12, ["image/jpeg", "image/png"].contains(j.text("type")) else { return nil }
        return ImageKey(key: key, iv: iv, type: j.text("type"), w: side("w"), h: side("h"))
    }

    // ---- the key's backup, sealed with the chat password (chatBackup.ts)

    private static let common: Set = ["1234567890", "0123456789", "qwertyuiop", "password123", "haslo12345", "minecraft1", "minecraft123", "slashclient", "zaq12wsxcde", "1qaz2wsx3edc", "qwerty1234", "asdfghjkl1"]

    /// The same letters typed on another device give the same bytes.
    private static func nfkc(_ password: String) -> String { password.precomposedStringWithCompatibilityMapping }

    static func passwordProblem(_ password: String) -> String? {
        let pw = nfkc(password), lower = pw.lowercased(), long = pw.unicodeScalars.count
        let letters = Set("abcdefghijklmnopqrstuvwxyząćęłńóśźż".unicodeScalars), digits = Set("0123456789".unicodeScalars), all = Set(lower.unicodeScalars)
        if long < 10 { return "too_short" }
        if pw.utf16.count > 256 { return "too_long" }
        if common.contains(lower.filter { !$0.isWhitespace && !"!._-".contains($0) }) { return "too_common" }
        if all.count < 5 { return "too_simple" }
        let kinds = [!all.isDisjoint(with: letters), !all.isDisjoint(with: digits), !all.subtracting(letters).subtracting(digits).isEmpty].filter { $0 }.count
        return long < 14 && kinds < 2 ? "too_simple" : nil
    }

    private static func backupAad(_ account: String, _ device: String) -> String { "slashclient-chat-backup-v1|\(account)|\(device)" }

    /// Takes a second or so, so never on the screen's thread.
    static func sealBackup(_ key: DeviceKey, _ password: String, _ account: String, n: Int = 1 << 17) throws -> String {
        let salt = bytes(16), plain: Json = ["publicKey": key.publicKey, "privateKey": key.privateKey]
        var all = try seal(SymmetricKey(data: scrypt(Data(nfkc(password).utf8), salt, n, 8, 1)), plain.data, backupAad(account, key.device))
        for (name, value) in ["v": 1, "kdf": "scrypt", "N": n, "r": 8, "p": 1, "salt": salt.base64EncodedString(), "device": key.device] as Json { all[name] = value }
        return String(decoding: all.data, as: UTF8.self)
    }

    static func openBackup(_ blob: String, _ password: String, _ account: String) throws -> DeviceKey {
        let b = Json.of(Data(blob.utf8)), n = b.int("N"), r = b.int("r"), p = b.int("p")
        // the server's numbers are not trusted: a huge one would hang the phone
        guard b.int("v") == 1, b.text("kdf") == "scrypt", (1 << 14...1 << 20).contains(n), n & (n - 1) == 0, (1...32).contains(r), (1...16).contains(p), n * r * p <= 1 << 22, let salt = Data(base64Encoded: b.text("salt")) else { throw Refused(why: "bad_backup") }
        if password.isEmpty { throw Refused(why: "wrong_password") }
        let kek = try scrypt(Data(nfkc(password).utf8), salt, n, r, p)
        guard let plain = try? open(SymmetricKey(data: kek), b, backupAad(account, b.text("device"))) else { throw Refused(why: "wrong_password") }
        let k = Json.of(plain)
        return DeviceKey(device: b.text("device"), publicKey: k.text("publicKey"), privateKey: k.text("privateKey"))
    }

    /// RFC 7914; CryptoKit has none. 32 bytes.
    static func scrypt(_ password: Data, _ salt: Data, _ n: Int, _ r: Int, _ p: Int) throws -> Data {
        let key = SymmetricKey(data: password)
        func pbkdf2(_ salt: Data, _ size: Int) -> Data {
            var out = Data(), i: UInt32 = 0
            while out.count < size {
                i += 1
                out += Data(HMAC<SHA256>.authenticationCode(for: salt + withUnsafeBytes(of: i.bigEndian) { Data($0) }, using: key))
            }
            return Data(out.prefix(size))
        }
        var blocks = [UInt8](pbkdf2(salt, p * 128 * r))
        guard scrypt_mix(&blocks, UInt32(n), UInt32(r), UInt32(p)) else { throw Refused(why: "no_memory") }
        return pbkdf2(Data(blocks), 32)
    }
}
