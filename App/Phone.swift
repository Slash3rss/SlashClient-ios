import Foundation
import os
import Security
import UIKit

/// The account, in the phone's Keychain.
enum Keychain {
    private static let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "account"]

    static func load() -> Accounts {
        var found: CFTypeRef?
        let query = item.merging([kSecReturnData: true]) { $1 }
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return Accounts() }
        return Accounts(saved: data)
    }

    static func save(_ accounts: Accounts) throws {
        guard !accounts.all.isEmpty else { SecItemDelete(item as CFDictionary); return }
        // only on this phone: not in a backup and not on the player's other devices
        let new: [CFString: Any] = [kSecValueData: try JSONEncoder().encode(accounts), kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(item as CFDictionary, new as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(item.merging(new) { $1 } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw Problem(t("iPhone nie zapisał konta (\(status)).", "The iPhone did not save the account (\(status)).")) }
    }
}

// not in Apple's public headers, but in every iOS: what the system thinks of a process's signature
@_silgen_name("csops") private func csops(_ pid: pid_t, _ operation: UInt32, _ result: UnsafeMutableRawPointer, _ size: Int) -> Int32

/// JIT did not turn on; StikDebug may still manage.
struct JITProblem: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// What decides whether Java can run on this phone.
enum Phone {
    /// iOS lets an app run code it made itself (JIT) only after a debugger such as StikDebug was attached to it.
    /// From iOS 26 on this is needed but not enough, which is what `testJIT` is for.
    static var debugged: Bool { signature & 0x1000_0000 != 0 }

    private static var signature: UInt32 {
        var flags: UInt32 = 0
        return csops(getpid(), 0, &flags, MemoryLayout<UInt32>.size) == 0 ? flags : 0
    }

    /// The player's choice after our own way has failed, until the app is closed.
    @MainActor static var useStikDebug = false

    /// Has our helper turn JIT on, then does `work` off the main thread while the helper's script listens. nil from it: not listening yet.
    @MainActor private static func withJIT(_ work: @escaping @Sendable () -> String?) async throws -> String {
        if useStikDebug { return try await withStikDebug(work) }
        guard signature & 4 != 0 else { throw JITProblem(t("Aplikacja jest podpisana tak, że iOS nie pozwoli włączyć JIT. Zainstaluj ją jeszcze raz przez iloader.", "The app is signed in a way that keeps iOS from turning JIT on. Install it again with iloader.")) }
        guard let pairing = Pairing.saved else { throw JITProblem(t("Brakuje pliku parowania. Wybierz go w „Telefon i JIT”.", "The pairing file is missing. Pick it under “Phone and JIT”.")) }
        let helper = Task { () -> String? in
            await withCheckedContinuation { done in
                helper_ask(["pid": Int(getpid()), "pairing": pairing]) { answer, problem in
                    if answer?["vpn"] as? Bool == true {
                        done.resume(returning: t("Telefon nie odpowiada. Włącz VPN (Clash Mi albo LocalDevVPN) i spróbuj jeszcze raz.", "The phone does not answer. Turn the VPN on (Clash Mi or LocalDevVPN) and try again."))
                    } else {
                        done.resume(returning: problem ?? answer?["problem"] as? String)
                    }
                }
            }
        }
        var ended = false, problem: String?
        Task {
            problem = await helper.value
            ended = true
        }
        // after the phone was restarted the helper first downloads Apple's developer files
        for _ in 0..<600 {
            try await Task.sleep(for: .seconds(0.3))
            if ended { throw JITProblem(problem ?? t("JIT się nie włączył.", "JIT did not turn on.")) }
            guard debugged else { continue }
            testRunning = true
            defer { testRunning = false }
            if let result = await offMain(work) { return result }
        }
        throw JITProblem(t("Włączanie JIT trwa za długo.", "Turning JIT on takes too long."))
    }

    /// How much this app may still take, in MB. The game with our mod takes about 3100 on Android.
    static var memory: Int { os_proc_available_memory() >> 20 }

    /// Has StikDebug attach to this app, then does `work` off the main thread. nil from it: no script was listening yet.
    /// shortcut: always asks through the script, so a phone where attaching alone is enough (before iOS 26, some iPads) says no; tell them apart when Java runs on those.
    @MainActor private static func withStikDebug(_ work: @escaping @Sendable () -> String?) async throws -> String {
        var link = URLComponents(string: "stikdebug://enable-jit")!
        // the tool that signs the app changes its id, so it is read here and not written down
        link.queryItems = [URLQueryItem(name: "bundle-id", value: Bundle.main.bundleIdentifier), URLQueryItem(name: "pid", value: "\(getpid())"), URLQueryItem(name: "script-name", value: "universal.js")]
        guard await UIApplication.shared.open(link.url!) else { throw Problem(t("Najpierw zainstaluj StikDebug.", "Install StikDebug first.")) }
        // counts only the time this app is running, not the time the player spends in StikDebug
        for _ in 0..<120 {
            try await Task.sleep(for: .seconds(0.5))
            guard debugged else { continue }
            testRunning = true
            defer { testRunning = false }
            if let result = await offMain(work) { return result }
        }
        throw Problem(t("StikDebug nie odpowiedział. Sprawdź, czy ma sparowany telefon i czy VPN jest włączony.", "StikDebug did not answer. Check that it has this phone paired and that the VPN is on."))
    }

    /// Still true after a start when the phone closed the app in the middle of the test.
    static var testRunning: Bool {
        get { UserDefaults.standard.bool(forKey: "testRunning") }
        // the app may be gone a moment later, so it is written at once
        set { UserDefaults.standard.set(newValue, forKey: "testRunning"); UserDefaults.standard.synchronize() }
    }

    /// Java wants a deeper stack than the threads of Swift's tasks have.
    private static func offMain(_ work: @escaping @Sendable () -> String?) async -> String? {
        await withCheckedContinuation { done in
            let thread = Thread { done.resume(returning: work()) }
            thread.stackSize = 8 << 20
            thread.start()
        }
    }

    /// Runs code the app made itself, the way Java would: StikDebug prepares the memory and leaves, then the code is written and run.
    @MainActor static func testJIT() async throws -> String { try await withJIT(tryCode) }

    @MainActor static func testJava() async throws -> String {
        try mayStartJava()
        return try await withJIT { listening() ? tryJava(asks: true) : nil }
    }

    /// For the game, which starts Java on the main thread right after this. `testRunning` then stays on until Java runs.
    @MainActor static func readyForJava() async throws {
        try mayStartJava()
        _ = try await withJIT { listening() ? "" : nil }
        testRunning = true
    }

    private static func mayStartJava() throws {
        // iOS keeps Java in the app until the app is closed, and it can be started only once
        guard !javaStarted else { throw Problem(t("Zamknij aplikację i otwórz ją jeszcze raz.", "Close the app and open it again.")) }
    }

    /// Without the script listening Java would take the app down.
    @Sendable private static func listening() -> Bool {
        var answered = false
        return jit_prepare(Int(getpagesize()), &answered) != nil && answered
    }

    nonisolated(unsafe) private static var javaStarted = false

    @Sendable static func tryJava(asks: Bool) -> String {
        if let problem = startJava(asks: asks, ["-Djava.class.path=\(javaHome)/proba.jar", "-Xmx512m"]) { return problem }
        var answer = [CChar](repeating: 0, count: 500)
        let status = java_try(&answer, answer.count)
        return status == 0 ? String(cString: answer) : t("nie działa (\(status))", "does not work (\(status))")
    }

    private static let javaHome = Bundle.main.bundleURL.appending(path: "java").path

    /// nil: Java runs, and belongs to the thread that called this.
    static func startJava(asks: Bool, _ options: [String]) -> String? {
        javaStarted = true
        var answer = [CChar](repeating: 0, count: 500)
        var list = options.map { strdup($0) }
        let status = java_start(javaHome, URL.documentsDirectory.path, asks, &list, Int32(list.count), &answer, answer.count)
        return status == 0 ? nil : t("nie działa (\(status)) ", "does not work (\(status)) ") + String(cString: answer)
    }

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
