import SwiftUI

/// What takes space on the phone, and what of it can go because the launcher would simply download it again.
struct Storage: Sendable {
    var game: Int64 = 0, worlds: Int64 = 0, mods: Int64 = 0, copies: Int64 = 0, pictures: Int64 = 0, other: Int64 = 0, free: Int64 = 0
    var unused: [URL] = [], spare: Int64 = 0

    static func size(_ url: URL) -> Int64 { files(url).reduce(0) { $0 + $1.size } }

    private static func files(_ url: URL) -> [(file: URL, size: Int64)] {
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey]
        guard let all = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) else { return [] }
        return all.compactMap { one in
            guard let file = one as? URL, let v = try? file.resourceValues(forKeys: keys), v.isRegularFile == true else { return nil }
            return (file, Int64(v.totalFileAllocatedSize ?? 0))
        }
    }

    /// Free space; nil when iOS does not say, and then a download simply tries.
    static func room() -> Int64? {
        let v = try? URL.documentsDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        return [v?.volumeAvailableCapacityForImportantUsage, v?.volumeAvailableCapacity.map(Int64.init)].compactMap { $0 }.max().flatMap { $0 > 0 ? $0 : nil }
    }

    static func look() async -> Storage {
        var s = Storage()
        // removed profiles too: their worlds are still here
        let profiles = Profiles.all()
        func every(_ folders: String...) -> Int64 { profiles.reduce(0) { sum, p in folders.reduce(sum) { $0 + size(p.dir.appending(path: $1)) } } }
        s.game = size(Install.shared)
        s.worlds = every("saves")
        s.mods = every("mods", "resourcepacks", "shaderpacks")
        s.copies = every("backups")
        s.pictures = every("screenshots", "clips")
        s.other = max(0, size(Profiles.root) - s.worlds - s.mods - s.copies - s.pictures)
        s.free = room() ?? 0
        if let keep = await needed(profiles) {
            for (file, size) in unneeded(keep) {
                s.unused.append(file)
                s.spare += size
            }
        }
        return s
    }

    /// The downloaded files the profiles' versions use; nil when that cannot be learned now, and then nothing is spare.
    private static func needed(_ profiles: [Profile]) async -> Set<String>? {
        var keep: Set<String> = []
        var seen: Set<String> = []
        for p in profiles where !p.deleted {
            let install = Install(profile: p)
            guard seen.insert(install.mark).inserted else { continue }
            // one that was never downloaded whole has nothing here to lose but time
            guard let launch = install.launch else { continue }
            guard let plan: Plan = try? await install.plan(), let index = try? String(contentsOf: Install.shared.appending(path: plan.index), encoding: .utf8),
                  let sounds: [GameFile] = try? await Core.shared.call("objects", index) else { return nil }
            // what it starts with now stays too: a newer Quilt can be out already
            keep.formUnion((plan.files + sounds).map(\.path) + [install.mark] + launch.classpath + LoaderSteps.files(launch) + (launch.unpack ?? []).map(\.path))
        }
        return keep
    }

    /// Looks only where nothing but downloaded files can be, so a world, a mod or a setting is never among them.
    static func unneeded(_ keep: Set<String>, in shared: URL = Install.shared) -> [(file: URL, size: Int64)] {
        let root = shared.resolvingSymlinksInPath().path + "/"
        return ["assets/indexes", "assets/objects", "libraries", "versions"].flatMap { files(shared.appending(path: $0)) }
            .filter { let path = $0.file.resolvingSymlinksInPath().path; return path.hasPrefix(root) && !keep.contains(String(path.dropFirst(root.count))) }
    }
}

struct StoragePage: View {
    @Environment(Launcher.self) private var app
    @State private var s: Storage?
    @State private var clearing = false

    var body: some View {
        Page(title: t("Miejsce w telefonie", "Space on the phone"), back: { app.screen = .settings }) {
            if let s {
                Card {
                    Line(what: t("Gra z Fabricem i Quiltem", "The game with Fabric and Quilt"), value: text(s.game))
                    Line(what: t("Światy", "Worlds"), value: text(s.worlds))
                    Line(what: t("Kopie światów", "Copies of worlds"), value: text(s.copies))
                    Line(what: t("Mody i paczki", "Mods and packs"), value: text(s.mods))
                    Line(what: t("Zrzuty i klipy", "Screenshots and clips"), value: text(s.pictures))
                    Line(what: t("Ustawienia i logi", "Settings and logs"), value: text(s.other))
                    Line(what: t("Wolne w telefonie", "Free on the phone"), value: text(s.free))
                }
                Card {
                    Heading(sign: Sign.delete, title: t("Niepotrzebne pliki gry", "Unneeded game files"))
                    if s.unused.isEmpty { Note(t("Nie ma czego usuwać.", "There is nothing to delete.")) } else {
                        Note(t("Pliki wersji, których nie używa żaden profil. Światy, mody i ustawienia zostają.", "Files of versions no profile uses. Worlds, mods and settings stay."))
                        Primary(t("Zwolnij \(text(s.spare))", "Free \(text(s.spare))")) { clearing = true }.disabled(app.progress != nil || app.starting)
                    }
                }
                Note(t("Kopie światów usuniesz na stronie „Światy”, a zrzuty w „Galerii”.", "Copies of worlds are deleted on the “Worlds” page, and screenshots in the “Gallery”."))
            } else { ProgressView().frame(maxWidth: .infinity).padding(40) }
        }
        .task { s = await Self.look() }
        .alert(t("Usunąć niepotrzebne pliki gry?", "Delete unneeded game files?"), isPresented: $clearing) {
            Button(t("Usuń", "Delete"), role: .destructive) {
                guard let old = s else { return }
                s = nil
                Task {
                    for file in old.unused { try? FileManager.default.removeItem(at: file) }
                    s = await Self.look()
                }
            }
            Button(t("Anuluj", "Cancel"), role: .cancel) {}
        } message: { Text(t("Gdy znów wybierzesz taką wersję gry, launcher pobierze je jeszcze raz.", "When you choose such a version again, the launcher downloads them again.")) }
    }

    /// Thousands of small files: aside, so the page does not stop.
    private static func look() async -> Storage { await Task.detached { await Storage.look() }.value }
    private func text(_ bytes: Int64) -> String { bytes.formatted(.byteCount(style: .file)) }
}
