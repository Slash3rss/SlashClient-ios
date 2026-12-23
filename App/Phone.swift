import Foundation
import os
import Security

/// The account, in the phone's Keychain.
enum Keychain {
    private static let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "account"]

    static func load() -> Account? {
        var found: CFTypeRef?
        let query = item.merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(Account.self, from: data)
    }

    static func save(_ account: Account) throws {
        SecItemDelete(item as CFDictionary)
        // only on this phone: not in a backup and not on the player's other devices
        let new = item.merging([kSecValueData: try JSONEncoder().encode(account), kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 }
        let status = SecItemAdd(new as CFDictionary, nil)
        guard status == errSecSuccess else { throw Problem(t("iPhone nie zapisał konta (\(status)).", "The iPhone did not save the account (\(status)).")) }
    }

    static func remove() { SecItemDelete(item as CFDictionary) }
}

// not in Apple's public headers, but in every iOS: what the system thinks of a process's signature
@_silgen_name("csops") private func csops(_ pid: pid_t, _ operation: UInt32, _ result: UnsafeMutableRawPointer, _ size: Int) -> Int32

/// What decides whether Java can run on this phone.
enum Phone {
    /// iOS lets an app run code it made itself (JIT) only after a debugger such as StikDebug was attached to it.
    /// shortcut: on iOS 26 and later this is needed but not enough, Java must also ask the debugger for its memory; check that once Java is in the app.
    static var debugged: Bool {
        var flags: UInt32 = 0
        return csops(getpid(), 0, &flags, MemoryLayout<UInt32>.size) == 0 && flags & 0x1000_0000 != 0
    }

    /// How much this app may still take, in MB. The game with our mod takes about 3100 on Android.
    static var memory: Int { os_proc_available_memory() >> 20 }
}
