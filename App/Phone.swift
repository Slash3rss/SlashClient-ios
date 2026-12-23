import Foundation
import os
import Security
import UIKit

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
    /// From iOS 26 on this is needed but not enough, which is what `testJIT` is for.
    static var debugged: Bool {
        var flags: UInt32 = 0
        return csops(getpid(), 0, &flags, MemoryLayout<UInt32>.size) == 0 && flags & 0x1000_0000 != 0
    }

    /// How much this app may still take, in MB. The game with our mod takes about 3100 on Android.
    static var memory: Int { os_proc_available_memory() >> 20 }

    /// Runs code the app made itself, the way Java would: StikDebug prepares the memory and leaves, then the code is written and run.
    /// shortcut: always asks through the script, so a phone where attaching alone is enough (before iOS 26, some iPads) says no; tell them apart when Java runs on those.
    @MainActor static func testJIT() async throws -> String {
        var link = URLComponents(string: "stikdebug://enable-jit")!
        // the tool that signs the app changes its id, so it is read here and not written down
        link.queryItems = [URLQueryItem(name: "bundle-id", value: Bundle.main.bundleIdentifier), URLQueryItem(name: "pid", value: "\(getpid())"), URLQueryItem(name: "script-name", value: "universal.js")]
        guard await UIApplication.shared.open(link.url!) else { throw Problem(t("Najpierw zainstaluj StikDebug.", "Install StikDebug first.")) }
        // counts only the time this app is running, not the time the player spends in StikDebug
        for _ in 0..<120 {
            try await Task.sleep(for: .seconds(0.5))
            guard debugged else { continue }
            jitTestRunning = true
            defer { jitTestRunning = false }
            if let result = await Task.detached(operation: tryCode).value { return result }
        }
        throw Problem(t("StikDebug nie odpowiedział. Sprawdź, czy ma sparowany telefon i czy VPN jest włączony.", "StikDebug did not answer. Check that it has this phone paired and that the VPN is on."))
    }

    /// Still true after a start when the phone closed the app in the middle of the test.
    static var jitTestRunning: Bool {
        get { UserDefaults.standard.bool(forKey: "jitTestRunning") }
        // the app may be gone a moment later, so it is written at once
        set { UserDefaults.standard.set(newValue, forKey: "jitTestRunning"); UserDefaults.standard.synchronize() }
    }

    /// nil when no script was listening yet.
    @Sendable private static func tryCode() -> String? {
        let size = 64 << 20 // about what Java needs for its code
        let start = Date()
        var answered = false
        let code = jit_prepare(size, &answered)
        guard answered else { return nil }
        let seconds = Date().timeIntervalSince(start).formatted(.number.precision(.fractionLength(1)))
        jit_detach()
        guard let code else { return t("nie działa: StikDebug nie dał pamięci", "does not work: StikDebug gave no memory") }
        switch jit_run(code, size) {
        case 0: return t("działa (64 MB w \(seconds) s)", "works (64 MB in \(seconds) s)")
        case 1: return t("nie działa: pamięci nie da się zapisać", "does not work: the memory cannot be written")
        default: return t("nie działa: zły wynik", "does not work: wrong answer")
        }
    }
}
