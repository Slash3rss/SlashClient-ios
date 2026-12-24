import Foundation

struct Device: Identifiable, Equatable {
    let id, pub, name: String, createdAt, seenAt: Date, handover: String, own: Bool
    var code: String { ChatCrypto.fingerprint(pub) }
}

/// Which part of which message: `kind` is m (a friend) or g (a group), `field` text or image.
struct Ref { let kind: String, id: Int, field: String; func of(_ device: String) -> String { "\(device)|\(kind)\(id):\(field)" } }
struct Opened { let text: String, verified: Bool }

/// To whom the history is being handed over, with the key the player saw the code of.
struct Sharing: Codable, Equatable { let account, device, pub: String; var cursor = "m0", done = 0, own = false, backup = false }

/// The chat's history on more than one device, the same as on a PC (src/main/chatKeys.ts there): the player says yes to each
/// new device, and the one that can read the history wraps its keys for the new one; or a backup with a password.
@MainActor @Observable
final class ChatKeys {
    private struct Backup { let device, pub, blob: String, since: Date }
    private struct Server { let devices: [Device], backup: Backup?, past: Set<String>, perWrap, perPage, days: Int }

    @ObservationIgnored private unowned let social: Social
    @ObservationIgnored private var wraps: [String: ExtraWrap] = [:]
    @ObservationIgnored private var loaded: [String: Int] = [:]
    private var server: Server?
    private var backupKey: DeviceKey?
    /// How many messages were handed over so far, by device.
    private(set) var progress: [String: Int] = [:]
    private(set) var reading = false
    /// This phone was removed from the chat on another device.
    var revoked = false
    @ObservationIgnored private var sharer: Task<Void, Never>?
    @ObservationIgnored private var failures = 0
    @ObservationIgnored private var until = Date.distantPast

    init(_ social: Social) { self.social = social }

    func reset() {
        wraps = [:]
        loaded = [:]
        server = nil
        backupKey = nil
        revoked = false
        progress = [:]
        reading = false
    }

    // ---- what the pages show

    var supported: Bool { server != nil }
    var code: String { ChatCrypto.fingerprint(social.key.publicKey) }
    var devices: [Device] { server?.devices ?? [] }
    var backupSince: Date? { server?.backup?.since }
    var unlocked: Bool { backupKey != nil }
    /// New devices that wait for the player's yes.
    var pending: [Device] {
        guard let s = server else { return [] }
        let mine = shares.map(\.device), since = Date.now.addingTimeInterval(-86400 * Double(s.days))
        return s.devices.filter { !$0.own && $0.handover == "pending" && !mine.contains($0.id) && $0.createdAt > since }
    }

    // ---- opening messages

    /// The keys that may open a message here: this phone's, its older ones, and the backup's once opened.
    private var ring: [DeviceKey] { [social.key] + social.kept.retired + [backupKey].compactMap { $0 } }

    private func key(_ text: String, _ aad: String, _ ref: Ref) -> Data? {
        for k in ring { if let key = ChatCrypto.messageKey(text, k, aad, wraps[ref.of(k.device)]) { return key } }
        return nil
    }

    func open(_ text: String, _ aad: String, _ ref: Ref) -> String? { key(text, aad, ref).flatMap { ChatCrypto.openWithKey(text, $0, aad) } }

    /// The same, and whether it surely comes from `from`: sealed with a key of one of their devices, and handed over, if it was, by one of ours.
    func openVerified(_ text: String, _ aad: String, _ from: String, _ senders: Set<String>, _ ref: Ref) -> Opened? {
        let ring = ring, own = Set(ring.map(\.publicKey) + devices.map(\.pub) + [server?.backup?.pub].compactMap { $0 }).union(server?.past ?? [])
        for k in ring {
            let extra = wraps[ref.of(k.device)], direct = ChatCrypto.messageKey(text, k, aad)
            guard let key = direct ?? extra.flatMap({ ChatCrypto.messageKey(text, k, aad, $0) }) else { continue }
            guard let plain = ChatCrypto.openWithKey(text, key, aad) else { return nil }
            let sender = ChatCrypto.senderKey(text)
            return Opened(text: plain, verified: (senders.contains(sender) || from == social.me?.id && own.contains(sender)) && (direct != nil || own.contains(extra?.pub ?? "")))
        }
        return nil
    }

    /// The devices, the backup and what was handed over to this phone, asked again; an older server has none of it.
    func refresh() async throws {
        guard social.me != nil else { return }
        let j: Json
        do { j = try await social.call("GET", "/v1/chat-keys") } catch let e as SocialError where e.status == 404 {
            server = nil
            return
        }
        let own = social.key.device, limits = j.object("limits") ?? [:]
        func most(_ name: String, _ usual: Int) -> Int { limits.int(name) > 0 ? limits.int(name) : usual }
        func at(_ j: Json, _ name: String) -> Date { Date(timeIntervalSince1970: Double(j.int(name)) / 1000) }
        server = Server(
            devices: j.list("devices").map { Device(id: $0.text("device"), pub: $0.text("pub"), name: $0.text("name"), createdAt: at($0, "createdAt"), seenAt: at($0, "lastSeen"), handover: $0.text("handover"), own: $0.text("device") == own) },
            backup: j.object("backup").map { Backup(device: $0.text("device"), pub: $0.text("pub"), blob: $0.text("blob"), since: at($0, "createdAt")) },
            past: Set(j["past"] as? [String] ?? []), perWrap: most("wrapsPerRequest", 200), perPage: most("historyPerRequest", 200), days: most("handoverDays", 30))
        if backupKey != nil, server?.backup?.device != backupKey?.device { backupKey = nil }
        let before = wraps.count
        try await loadWraps(own)
        if let backupKey { try await loadWraps(backupKey.device) }
        if wraps.count != before { await social.openAgain() }
        resume()
    }

    private func loadWraps(_ device: String) async throws {
        var after = loaded[device] ?? 0
        while true {
            let res: Json
            do { res = try await social.call("GET", "/v1/chat-keys/wraps?device=\(device)&after=\(after)") } catch let e as SocialError where e.status == 404 { return }
            for w in res.list("wraps") {
                wraps[Ref(kind: w.text("kind"), id: w.int("id"), field: w.text("field")).of(device)] = ExtraWrap(by: w.text("by"), pub: w.text("pub"), iv: w.text("iv"), ct: w.text("ct"))
                after = max(after, w.int("seq"))
            }
            loaded[device] = after
            if !res.has("next") { return }
        }
    }

    // ---- handing the history over

    private var shares: [Sharing] { social.kept.shares.filter { $0.account == social.me?.id } }

    private func save(_ s: Sharing, remove: Bool = false) {
        social.kept.shares.removeAll { $0.account == s.account && $0.device == s.device }
        if !remove { social.kept.shares.append(s) }
    }

    private func share(_ device: String, _ pub: String, own: Bool = false, backup: Bool = false) {
        guard let me = social.me?.id else { return }
        save(Sharing(account: me, device: device, pub: pub, own: own, backup: backup))
        reading = shares.contains(where: \.own)
        resume()
    }

    /// One after another; what did not finish goes on after the next refresh.
    private func resume() {
        guard sharer == nil else { return }
        sharer = Task {
            while server != nil, let next = shares.first {
                do { try await shareTo(next) } catch let e as SocialError where e.status == 404 { save(next, remove: true) } catch { break }
            }
            reading = shares.contains(where: \.own)
            sharer = nil
        }
    }

    private func shareTo(_ target: Sharing) async throws {
        guard let s = server else { return }
        let own = social.key, to = PublicDevice(device: target.device, pub: target.pub)
        var now = target, cursor: String? = target.cursor
        while let at = cursor {
            let page = try await social.call("GET", "/v1/chat-keys/history?after=\(at)&limit=\(s.perPage)&for=\(to.device)")
            var out: [(Ref, ExtraWrap)] = []
            for item in page.list("items") {
                for field in ["text", "image"] {
                    let text = item.text(field), from = item.text("from")
                    if text.isEmpty || ChatCrypto.envelopeDevices(text).contains(to.device) { continue }
                    let aad = item.text("kind") == "g" ? "group:\(item.text("group"))|\(from)" : "\(from)|\(item.text("to"))", ref = Ref(kind: item.text("kind"), id: item.int("id"), field: field)
                    // a message that is not surely its sender's is not passed on as theirs
                    if ref.kind == "m" {
                        let senders = try await social.sendersOrNone(from)
                        if openVerified(text, aad, from, senders, ref)?.verified != true { continue }
                    }
                    if let k = key(text, aad, ref) { out.append((ref, try ChatCrypto.rewrap(k, own, to, aad))) }
                }
            }
            for start in stride(from: 0, to: out.count, by: s.perWrap) {
                let part = out[start..<min(start + s.perWrap, out.count)]
                let list: [Json] = part.map { ref, w in ["kind": ref.kind, "id": ref.id, "field": ref.field, "by": w.by, "pub": w.pub, "iv": w.iv, "ct": w.ct] }
                _ = try await social.call("POST", "/v1/chat-keys/wraps", ["device": to.device, "wraps": list])
                if to.device == own.device { for (ref, w) in part { wraps[ref.of(own.device)] = w } }
            }
            now.done += out.count
            progress[to.device] = now.done
            cursor = page.has("next") ? page.text("next") : nil
            if let cursor {
                now.cursor = cursor
                save(now)
            }
            if to.device == own.device, !out.isEmpty { await social.openAgain() }
        }
        save(target, remove: true)
        progress[to.device] = nil
        if !target.backup { _ = try await social.call("POST", "/v1/chat-keys/devices/\(to.device)", ["handover": "done"]) }
    }

    // ---- what the player decides

    /// `device` is as the player saw it: a key that changed since is asked about again, never shared with.
    func decide(_ device: Device, _ yes: Bool) async throws {
        guard let d = server?.devices.first(where: { $0.id == device.id && !$0.own }) else { throw refused("not_found") }
        if yes, d.pub != device.pub { throw refused("changed") }
        _ = try await social.call("POST", "/v1/chat-keys/devices/\(d.id)", ["handover": yes ? "sharing" : "declined"])
        if yes { share(d.id, d.pub) }
        try await refresh()
    }

    /// Nothing new is encrypted for it; what it read stays on it.
    func revoke(_ device: Device) async throws {
        _ = try await social.call("DELETE", "/v1/chat-keys/devices/\(device.id)")
        if let s = shares.first(where: { $0.device == device.id }) { save(s, remove: true) }
        try await refresh()
    }

    private func saveBackup(_ key: DeviceKey, _ password: String) async throws {
        guard let me = social.me?.id else { throw SocialError("offline") }
        let blob = try await away { try ChatCrypto.sealBackup(key, password, me) }
        _ = try await social.call("POST", "/v1/chat-keys/backup", ["device": key.device, "pub": key.publicKey, "blob": blob])
    }

    private func forgetBackupShares() { for s in shares where s.backup { save(s, remove: true) } }

    func setBackup(_ password: String) async throws {
        if let why = ChatCrypto.passwordProblem(password) { throw refused(why) }
        let key = ChatCrypto.newKey()
        try await saveBackup(key, password)
        forgetBackupShares()
        backupKey = key
        share(key.device, key.publicKey, backup: true)
        try await refresh()
    }

    func changeBackup(_ current: String, _ next: String) async throws {
        if let why = ChatCrypto.passwordProblem(next) { throw refused(why) }
        try await saveBackup(unlockKey(current), next)
        try await refresh()
    }

    func removeBackup() async throws {
        _ = try await social.call("DELETE", "/v1/chat-keys/backup")
        forgetBackupShares()
        backupKey = nil
        try await refresh()
    }

    /// The history opens with the backup's key, and is then wrapped for this phone's own, so the password is not needed again.
    func unlock(_ password: String) async throws {
        let key = try await unlockKey(password)
        backupKey = key
        try await loadWraps(key.device)
        await social.openAgain()
        share(social.key.device, social.key.publicKey, own: true)
    }

    /// Wrong passwords in a row make the next try wait: it only slows someone who holds this phone.
    private func unlockKey(_ password: String) async throws -> DeviceKey {
        guard let b = server?.backup, let me = social.me?.id else { throw refused("not_found") }
        let wait = Int(until.timeIntervalSinceNow) + 1
        if until > .now { throw Problem(t("Za dużo prób. Spróbuj ponownie za \(wait) s.", "Too many tries. Try again in \(wait) s.")) }
        let key: DeviceKey
        do { key = try await away { try ChatCrypto.openBackup(b.blob, password, me) } } catch let e as ChatCrypto.Refused {
            if e.why == "wrong_password" {
                failures += 1
                if failures >= 5 { until = .now.addingTimeInterval(min(300, 15 * Double(1 << min(failures - 5, 5)))) }
            }
            throw refused(e.why)
        }
        // the sealed key must be the one new messages are wrapped for
        guard key.device == b.device, key.publicKey == b.pub else { throw refused("bad_backup") }
        failures = 0
        return key
    }

    /// Off the screen's thread: working a key out of a password takes a second.
    private func away<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T { try await Task.detached(operation: work).value }

    private func refused(_ why: String) -> Problem {
        let text = switch why {
        case "wrong_password": t("To nie jest hasło czatu. Spróbuj jeszcze raz.", "That is not the chat password. Try again.")
        case "too_short": t("Hasło czatu musi mieć co najmniej 10 znaków.", "The chat password must have at least 10 characters.")
        case "too_long": t("Hasło czatu jest za długie.", "The chat password is too long.")
        case "too_simple": t("Hasło czatu jest zbyt proste – dodaj cyfry lub inne znaki albo je wydłuż.", "The chat password is too simple – add digits or other characters, or make it longer.")
        case "too_common": t("To hasło jest zbyt popularne. Wymyśl inne.", "That password is too common. Think of another one.")
        case "changed": t("Klucz tego urządzenia zmienił się. Sprawdź kod jeszcze raz.", "That device's key changed. Check the code again.")
        case "no_memory": t("Telefon ma teraz za mało wolnej pamięci. Zamknij grę i spróbuj ponownie.", "The phone is short of memory now. Close the game and try again.")
        case "not_found": t("Tego już nie ma. Otwórz stronę jeszcze raz.", "This is gone. Open the page again.")
        default: t("Kopia klucza na serwerze nie pasuje do konta. Nie użyto jej.", "The key backup on the server does not match the account. It was not used.")
        }
        return Problem(text)
    }
}
