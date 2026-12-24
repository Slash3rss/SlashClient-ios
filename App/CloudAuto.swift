import Network
import SwiftUI

/// Profiles whose copies on the account keep themselves up to date.
@MainActor enum CloudAuto {
    /// Those that did not fit or were refused; asked again only after the launcher starts anew.
    private static var refused: Set<String> = []
    private static var working = false

    /// Called when the launcher shows up.
    static func look() {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            // what the launcher asks for at its start goes first
            try? await Task.sleep(for: .seconds(5))
            let app = Launcher.shared
            guard !app.playing, !app.starting, app.progress == nil, Social.shared.signedIn, await freeInternet() else { return }
            if let said = await run(.shared) { app.message = said }
        }
    }

    /// Not mobile data, a hotspot or iOS's low data mode.
    private static func freeInternet() async -> Bool {
        let monitor = NWPathMonitor()
        defer { monitor.cancel() }
        for await path in monitor { return path.status == .satisfied && !path.isExpensive && !path.isConstrained }
        return false
    }

    /// Whether something the copy carries is newer than the copy. A deleted file changes its folder's time.
    nonisolated static func news(_ p: Profile, _ link: CloudLink) -> Bool {
        let files = FileManager.default, limit = link.sent.addingTimeInterval(1)
        func new(_ path: String) -> Bool {
            guard !Modpacks.left(path, link.skip), let about = try? files.attributesOfItem(atPath: p.dir.appending(path: path).path), let at = about[.modificationDate] as? Date else { return false }
            return at > limit
        }
        for name in Modpacks.content + Modpacks.config + ["options.txt", "servers.dat", "profile.json"] {
            if new(name) { return true }
            guard let all = files.enumerator(atPath: p.dir.appending(path: name).path) else { continue }
            for case let path as String in all where !path.split(separator: "/").contains(where: { $0.hasPrefix(".") }) && new(name + "/" + path) { return true }
        }
        return false
    }

    /// Sends those that are due. Without a connection it waits for the next time; gives what the player should know, or nil.
    static func run(_ s: Social) async -> String? {
        let all = Profiles.visible().filter { !refused.contains($0.key) }
        let due = await Task.detached { all.filter { p in CloudLink.of(p).map { $0.auto && !$0.id.isEmpty && !$0.clash && news(p, $0) } ?? false } }.value
        guard !due.isEmpty, let account = try? await s.call("GET", "/v1/cloud-profiles") else { return nil }
        let there = Set(account.list("profiles").map { $0.text("id") }), most = Int64(account.object("limits")?.int("maxBytes") ?? 0)
        var told: String?
        for p in due {
            guard var link = CloudLink.of(p) else { continue }
            // deleted from the account, here or elsewhere: it does not come back by itself
            if !there.contains(link.id) {
                link.auto = false
                try? link.save(p)
                continue
            }
            do { try await CloudLink.keep(p, there, most, on: s) } catch {
                let e = error as? SocialError
                if let e, e.code == "offline" || e.status == 429 || e.status >= 500 { return told }
                if e?.code == "cloud_conflict" {
                    // the player may have chosen something while it was going out
                    link = CloudLink.of(p) ?? link
                    link.clash = true
                    try? link.save(p)
                    told = t("Kopia profilu „\(p.name)” na koncie zmieniła się na innym urządzeniu, więc nie została zastąpiona. Zdecydujesz w „Konto i kody”.", "The copy of “\(p.name)” on your account was changed on another device, so it was not replaced. Decide under “Account and codes”.")
                } else {
                    refused.insert(p.key)
                    told = t("Nie udało się zapisać profilu „\(p.name)” na koncie. ", "The profile “\(p.name)” could not be kept on the account. ") + error.localizedDescription
                }
            }
        }
        return told
    }
}

/// What of a profile stays home when it goes to the account.
struct LeaveOut: View {
    @Environment(Launcher.self) private var app
    @Environment(\.dismiss) private var dismiss
    let profile: Profile, done: () -> Void
    @State private var skip: Set<String>
    @State private var all: [(folder: String, files: [(path: String, size: Int)])]?

    init(profile: Profile, done: @escaping () -> Void) {
        self.profile = profile
        self.done = done
        _skip = State(initialValue: CloudLink.of(profile)?.skip ?? [])
    }

    var body: some View {
        ZStack {
            Color.panel.ignoresSafeArea()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    Text(t("Co zapisać z „\(profile.name)”", "What to keep of “\(profile.name)”")).font(.outfit(18, bold: true)).accessibilityAddTraits(.isHeader)
                    Note(t("Wyłączone rzeczy zostają na telefonie i nie trafiają do kopii na koncie.", "What is off stays on the phone and does not go into the copy on the account."))
                    if all == nil { Note(t("Wczytuję…", "Loading…")) }
                    ForEach(all ?? [], id: \.folder) { part in folder(part.folder, part.files) }
                    Primary(t("Zapisz", "Save"), action: save)
                    Small(t("Anuluj", "Cancel"), .muted) { dismiss() }
                }
                .padding(20)
            }
        }
        .font(.outfit(15)).foregroundStyle(Color.ink).preferredColorScheme(Dress.shared.scheme)
        .task {
            let p = profile
            all = await Task.detached { Modpacks.choices(p) }.value
        }
    }

    @ViewBuilder private func folder(_ name: String, _ files: [(path: String, size: Int)]) -> some View {
        if !name.isEmpty { Switch(title: "\(label(name)) (\(Self.mb(files.reduce(0) { $0 + $1.size })))", on: kept(name)) }
        if !skip.contains(name) {
            ForEach(files, id: \.path) { one in
                Switch(title: label(one.path) + (one.size >= 100_000 ? " · " + Self.mb(one.size) : ""), on: kept(one.path)).padding(.leading, name.isEmpty ? 0 : 14)
            }
        }
    }

    private static func mb(_ size: Int) -> String { Int64(size).formatted(.byteCount(style: .file)) }

    private func kept(_ path: String) -> Binding<Bool> { Binding(get: { !skip.contains(path) }, set: { if $0 { skip.remove(path) } else { skip.insert(path) } }) }

    private func label(_ path: String) -> String {
        switch path {
        case "mods": t("Mody", "Mods")
        case "resourcepacks": t("Paczki zasobów", "Resource packs")
        case "shaderpacks": t("Shadery", "Shaders")
        case "config": t("Ustawienia modów", "Mods' settings")
        case "options.txt": t("Opcje gry", "The game's options")
        case "servers.dat": t("Lista serwerów", "The server list")
        default: String(path.split(separator: "/").last ?? "")
        }
    }

    private func save() {
        var link = CloudLink.of(profile) ?? CloudLink()
        link.skip = skip
        do { try link.save(profile) } catch { app.message = error.localizedDescription }
        dismiss()
        done()
    }
}
