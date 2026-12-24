import Foundation

/// A world as it was at `at`, in a zip.
struct Backup: Identifiable, Equatable {
    let file: URL, world: String, at: Date, size: Int
    var id: String { file.lastPathComponent }
}

/// The player's worlds as zip files, to keep or to move to a PC and back.
enum Worlds {
    private static let files = FileManager.default
    private static func saves(_ p: Profile) -> URL { p.dir.appending(path: "saves") }
    private static func level(_ world: URL) -> URL { world.appending(path: "level.dat") }

    /// The one played last is the first.
    static func list(_ p: Profile) -> [URL] {
        ((try? files.contentsOfDirectory(at: saves(p), includingPropertiesForKeys: nil)) ?? []).filter { files.fileExists(atPath: level($0).path) }
            .map { ($0, changed(level($0))) }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    static func changed(_ file: URL) -> Date { (try? files.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date ?? .distantPast }

    /// Writes the world to a zip, in a folder of its name.
    static func pack(_ world: URL, to file: URL) throws {
        var trouble: NSError?, inside: Error?
        // iOS makes the zip itself when a folder is about to be sent somewhere
        NSFileCoordinator().coordinate(readingItemAt: world, options: .forUploading, error: &trouble) { zip in
            do { try files.copyItem(at: zip, to: file) } catch { inside = error }
        }
        if let problem = trouble ?? inside { throw problem }
        // shortcut: a zip over 4 GB cannot be read back, read zip64 when players have such worlds
        guard Zip(file)?.names.contains(where: { $0.hasSuffix("/level.dat") }) == true else {
            try? files.removeItem(at: file)
            throw Problem(t("Nie udało się zapisać tego świata. Może być za duży (ponad 4 GB).", "This world could not be saved. It may be too big (over 4 GB)."))
        }
    }

    /// A zip to share; iOS clears that folder by itself.
    static func export(_ world: URL) throws -> URL {
        let folder = files.temporaryDirectory.appending(path: "export")
        try? files.removeItem(at: folder)
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: world.lastPathComponent + ".zip")
        try pack(world, to: file)
        return file
    }

    /// Copies of worlds in the profile; the game's own "make a backup" puts them in the same folder, named the same way.
    static func backups(_ p: Profile) -> [Backup] {
        ((try? files.contentsOfDirectory(at: p.dir.appending(path: "backups"), includingPropertiesForKeys: [.fileSizeKey])) ?? []).filter { $0.pathExtension == "zip" }.map { file in
            let name = file.deletingPathExtension().lastPathComponent
            return Backup(file: file, world: name.replacingOccurrences(of: #"^\d{4}(-\d\d){2}_\d\d(-\d\d){2}_"#, with: "", options: .regularExpression), at: changed(file), size: (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        .sorted { $0.at > $1.at }
    }

    static func backup(_ p: Profile, _ world: URL) throws {
        let folder = p.dir.appending(path: "backups"), part = folder.appending(path: "world.part"), time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        // one that was cut short
        try? files.removeItem(at: part)
        defer { try? files.removeItem(at: part) }
        try pack(world, to: part)
        try files.moveItem(at: part, to: folder.appending(path: "\(time.string(from: .now))_\(world.lastPathComponent).zip"))
    }

    /// Brings a copy back as one more world, or with `instead` under the name of the world it was made of. That one is never
    /// lost: it stays in the list under a new name. Returns the name of the world brought back.
    static func restore(_ p: Profile, _ b: Backup, instead: Bool) throws -> String {
        let name = try add(p, b.file), now = saves(p).appending(path: b.world)
        guard instead, name != b.world, files.fileExists(atPath: now.path) else { return name }
        let kept = saves(p).appending(path: free(p, b.world + t(" (sprzed przywrócenia)", " (before restoring)")))
        try files.moveItem(at: now, to: kept)
        do { try files.moveItem(at: saves(p).appending(path: name), to: now) } catch {
            try? files.moveItem(at: kept, to: now)
            throw error
        }
        return b.world
    }

    private static func free(_ p: Profile, _ wanted: String) -> String {
        var name = wanted, i = 1
        while files.fileExists(atPath: saves(p).appending(path: name).path) {
            i += 1
            name = "\(wanted) (\(i))"
        }
        return name
    }

    /// Adds the world from a zip under a free name; a world already here is never written over. Returns the name.
    static func add(_ p: Profile, _ picked: URL) throws -> String {
        let open = picked.startAccessingSecurityScopedResource()
        defer { if open { picked.stopAccessingSecurityScopedResource() } }
        guard let zip = Zip(picked), let level = zip.names.filter({ $0 == "level.dat" || $0.hasSuffix("/level.dat") }).min(by: { $0.count < $1.count }) else {
            throw Problem(t("W tym pliku nie ma świata Minecrafta.", "There is no Minecraft world in this file."))
        }
        let inside = String(level.dropLast("level.dat".count))
        let wanted = (inside.split(separator: "/").last.map(String.init) ?? picked.deletingPathExtension().lastPathComponent)
            .precomposedStringWithCanonicalMapping.replacingOccurrences(of: #"[^\p{L}\p{N} ._()-]"#, with: "_", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        let name = free(p, wanted.isEmpty ? t("Świat", "World") : wanted), part = p.dir.appending(path: "world.part")
        try? files.removeItem(at: part)
        defer { try? files.removeItem(at: part) }
        try files.createDirectory(at: part, withIntermediateDirectories: true)
        let wantedFiles = zip.names.filter { $0.hasPrefix(inside) && !$0.hasSuffix("/") && !$0.hasSuffix("session.lock") }
        let need = wantedFiles.reduce(100 << 20) { $0 + zip.size($1) }, room = try part.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage ?? 0
        guard Int64(need) < room else { throw Problem(t("Za mało miejsca: potrzeba \(need >> 20) MB, a wolne jest \(room >> 20) MB.", "Not enough space: \(need >> 20) MB needed, \(room >> 20) MB free.")) }
        for file in wantedFiles {
            let path = String(file.dropFirst(inside.count))
            // a file must not land outside the world
            guard !path.split(separator: "/", omittingEmptySubsequences: false).contains(where: { $0 == ".." || $0.isEmpty }) else { throw Zip.damaged }
            try zip.extract(file, to: part.appending(path: path))
        }
        try files.createDirectory(at: saves(p), withIntermediateDirectories: true)
        try files.moveItem(at: part, to: saves(p).appending(path: name))
        return name
    }
}
