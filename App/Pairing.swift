import Foundation

/// The pairing file: with it an app may talk to this phone the way a computer it trusts does. It is as good as a password, so it
/// is never logged and goes only to our helper.
enum Pairing {
    // where StikJIT's guide puts it, so other tools can put it there too
    private static var file: URL { .documentsDirectory.appending(path: "StikJIT/pairingFile.plist") }

    static var saved: Data? { try? Data(contentsOf: file) }

    /// Keeps a copy of a file the player has picked.
    static func take(_ picked: URL) throws {
        let open = picked.startAccessingSecurityScopedResource()
        defer { if open { picked.stopAccessingSecurityScopedResource() } }
        try save(Data(contentsOf: picked))
    }

    static func save(_ data: Data) throws {
        guard let content = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] else {
            throw Problem(t("To nie jest plik parowania.", "This is not a pairing file."))
        }
        guard content["HostCertificate"] == nil else {
            throw Problem(t("To starszy rodzaj pliku parowania (lockdown). Potrzebny jest „remote pairing” (RPPairing).", "This is the older kind of pairing file (lockdown). A “remote pairing” (RPPairing) one is needed."))
        }
        var folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var only = URLResourceValues()
        only.isExcludedFromBackup = true
        try folder.setResourceValues(only)
    }
}
