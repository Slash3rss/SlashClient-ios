import SwiftUI

/// Which profile on the SlashClient account is this one's copy, and the version of it the phone knows. It lies in the profile's
/// folder. Only profiles sent from here have it: one downloaded from the account came without what only a PC needs, and sending
/// that back over the PC's copy would lose those things. Before the first time it is sent, `id` is empty and only the player's
/// choices are here.
struct CloudLink: Codable, Equatable {
    static let file = "cloud.json"
    var id = "", revision = 0
    /// Sent by itself when something in it changed (CloudAuto).
    var auto = false
    /// Files and folders the copy leaves out, like "mods/a.jar" or "config".
    var skip: Set<String> = []
    /// When it was last sent; files changed later are news.
    var sent = Date.distantPast
    /// Another device changed the copy, so the player has to say which one stays.
    var clash = false

    static func of(_ p: Profile) -> CloudLink? { (try? Data(contentsOf: p.dir.appending(path: file))).flatMap { try? JSONDecoder().decode(CloudLink.self, from: $0) } }
    func save(_ p: Profile) throws { try JSONEncoder().encode(self).write(to: p.dir.appending(path: Self.file), options: .atomic) }

    /// Puts a profile on the account, or a newer version of it over the one sent before. `there` are the ids of the profiles on it now.
    @MainActor static func keep(_ p: Profile, _ there: Set<String>, _ max: Int64, on social: Social = .shared, force: Bool = false) async throws {
        // one at a time: two copies on their way at once would look like another device's change
        while sending { try await Task.sleep(for: .milliseconds(200)) }
        sending = true
        defer { sending = false }
        let began = Date.now, skip = of(p)?.skip ?? []
        let file = try await Task.detached { try await Modpacks.save(p, worlds: false, without: skip, cloud: true) }.value
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let pack = try Data(contentsOf: file, options: .mappedIfSafe)
        try Shares.fits(pack, max)
        // a copy deleted from the account, or one on another account, is no longer this profile's
        var link = of(p) ?? CloudLink()
        if !there.contains(link.id) { (link.id, link.revision) = (UUID().uuidString.lowercased(), 0) }
        try link.save(p)
        let revision = try await social.keep(pack, p, link, force)
        // what the player chose while it was going out stays chosen
        var now = of(p) ?? link
        (now.id, now.revision, now.sent, now.clash) = (link.id, revision, began, false)
        try now.save(p)
    }
    @MainActor private static var sending = false
}

extension CloudLink {
    /// One from an older launcher has only the first two.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        revision = try c.decode(Int.self, forKey: .revision)
        auto = try c.decodeIfPresent(Bool.self, forKey: .auto) ?? false
        skip = try c.decodeIfPresent(Set<String>.self, forKey: .skip) ?? []
        sent = try c.decodeIfPresent(Date.self, forKey: .sent) ?? .distantPast
        clash = try c.decodeIfPresent(Bool.self, forKey: .clash) ?? false
    }
}

/// Profiles on the SlashClient account. They go out when tapped, or by themselves when the player wants that.
struct CloudCard: View {
    @Environment(Launcher.self) private var app
    let all: Json, changed: () -> Void
    @State private var busy = false
    @State private var dropped: (id: String, name: String)?
    @State private var clash: Profile?
    @State private var choosing: Profile?
    /// Grows when the player's choices, which lie in the profiles' folders, change.
    @State private var round = 0

    var body: some View {
        let limits = all.object("limits") ?? [:], list = all.list("profiles"), there = Set(list.map { $0.text("id") })
        VStack(alignment: .leading, spacing: 12) {
            Card {
                Heading(sign: Sign.cloud, title: t("Na koncie: \(list.count) z \(limits.int("maxProfiles"))", "On the account: \(list.count) of \(limits.int("maxProfiles"))"))
                if limits.int("quotaBytes") > 0 { Note(t("Zajęte: ", "Used: ") + Int64(limits.int("used")).formatted(.byteCount(style: .file)) + t(" z ", " of ") + Int64(limits.int("quotaBytes")).formatted(.byteCount(style: .file))) }
                Note(t("Pobranie zawsze tworzy nowy profil, a Twoje zostają bez zmian.", "A download always makes a new profile, and yours stay as they are."))
                ForEach(Array(list.enumerated()), id: \.offset) { _, c in one(c) }
            }
            Card {
                Heading(sign: Sign.export, title: t("Zapisz na koncie", "Keep on the account"))
                Note(t("Mody, ich ustawienia, opcje gry i lista serwerów. Światy zostają na telefonie.", "Mods, their settings, the game's options and the server list. Worlds stay on the phone."))
                if busy { Note(t("Pakuję i wysyłam…", "Packing and sending…"), app.look.light) }
                ForEach(Profiles.visible()) { p in mine(p, there) }.id(round)
            }
        }
        .sheet(item: $choosing) { p in LeaveOut(profile: p) { round += 1 } }
        .alert(t("Usunąć z konta?", "Delete from the account?"), isPresented: Binding($dropped), presenting: dropped) { d in
            Button(t("Usuń", "Delete"), role: .destructive) {
                app.talk {
                    _ = try await Social.shared.call("DELETE", "/v1/cloud-profiles/" + d.id)
                    changed()
                }
            }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { d in Text(t("„\(d.name)”: profile na telefonie i na komputerze zostają. Kopii na koncie nie da się przywrócić.", "“\(d.name)”: profiles on the phone and on a PC stay. The copy on the account cannot be brought back.")) }
        .alert(t("Zastąpić kopię na koncie?", "Replace the copy on the account?"), isPresented: Binding($clash), presenting: clash) { p in
            Button(t("Zastąp", "Replace"), role: .destructive) { keep(p, true) }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { p in Text(t("Kopia profilu „\(p.name)” zmieniła się na innym urządzeniu. Jeśli ją zastąpisz, tamte zmiany znikną z konta. Możesz ją najpierw pobrać jako nowy profil.", "The copy of “\(p.name)” was changed on another device. If you replace it, those changes are gone from the account. You can first download it as a new profile.")) }
    }

    @ViewBuilder private func mine(_ p: Profile, _ there: Set<String>) -> some View {
        let link = CloudLink.of(p) ?? CloudLink(), on = there.contains(link.id)
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.outfit(15, bold: true)).lineLimit(1)
                Text("Minecraft \(p.version)" + (link.skip.isEmpty ? "" : t(" · pomijane: \(link.skip.count)", " · left out: \(link.skip.count)"))).font(.outfit(13)).foregroundStyle(Color.muted)
                if on, link.clash { Text(t("Kopia zmieniła się na innym urządzeniu.", "The copy was changed on another device.")).font(.outfit(13)).foregroundStyle(Color.gold) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Tool(sign: Sign.configs, name: t("Co pomijać: \(p.name)", "What to leave out: \(p.name)")) { choosing = p }
            Small(on ? t("Zaktualizuj", "Update") : t("Zapisz", "Keep")) { keep(p, false) }.disabled(busy)
        }
        if on {
            Switch(title: t("Zapisuj zmiany sam, przez Wi-Fi", "Keep changes by itself, over Wi-Fi"), on: Binding(get: { link.auto }, set: { new in
                app.talk {
                    var now = CloudLink.of(p) ?? link
                    now.auto = new
                    try now.save(p)
                    round += 1
                }
            }))
        }
    }

    private func one(_ c: Json) -> some View {
        let name = c.text("name"), id = c.text("id"), fits = app.versions.contains(c.text("gameVersion")) && ["fabric", "quilt", "vanilla"].contains(c.text("loader"))
        return HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.outfit(15, bold: true)).lineLimit(1)
                Text(["Minecraft \(c.text("gameVersion")) \(c.text("loader").capitalized)", c.text("device"), c.int("size") > 0 ? Int64(c.int("size")).formatted(.byteCount(style: .file)) : "", ago(Date(timeIntervalSince1970: Double(c.int("updatedAt")) / 1000))].filter { !$0.isEmpty }.joined(separator: " · ")).font(.outfit(13)).foregroundStyle(Color.muted)
                if !fits { Text(t("Tej wersji nie da się jeszcze uruchomić na iPhonie.", "This version cannot run on an iPhone yet.")).font(.outfit(13)).foregroundStyle(Color.gold) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if fits { Tool(sign: Sign.take, name: t("Pobierz: \(name)", "Get: \(name)"), color: app.look.light) { Task { await app.unpack { try await Social.shared.fromAccount(id) } } }.disabled(app.progress != nil) }
            Tool(sign: Sign.delete, name: t("Usuń z konta: \(name)", "Delete from the account: \(name)")) { dropped = (id, name) }
        }
    }

    private func keep(_ p: Profile, _ force: Bool) {
        busy = true
        let there = Set(all.list("profiles").map { $0.text("id") }), most = Int64(all.object("limits")?.int("maxBytes") ?? 0)
        app.talk {
            defer { busy = false }
            do {
                try await CloudLink.keep(p, there, most, force: force)
                app.message = t("Profil „\(p.name)” jest na koncie. Pobierzesz go na komputerze i na innym telefonie.", "The profile “\(p.name)” is on your account. You can get it on a PC and on another phone.")
            } catch let e as SocialError where e.code == "cloud_conflict" { clash = p }
            changed()
        }
    }
}
