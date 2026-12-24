import Foundation
import StikJIT

/// A second process of this app, which turns JIT on for the first: an app that did it for itself would wait for itself forever.
/// Gets `pid` and `pairing` (the pairing file). Answers when the app has let the debugger go, or with `problem`, and `vpn` when
/// the phone cannot be reached, which is what a VPN that is off looks like.
@objc(Helper) final class Helper: NSObject, NSExtensionRequestHandling {
    // the library waits in place and must not do two things at once
    private static let queue = DispatchQueue(label: "pl.slashclient.jit")

    func beginRequest(with context: NSExtensionContext) {
        let given = (context.inputItems.first as? NSExtensionItem)?.userInfo
        let pid = given?["pid"] as? Int ?? 0, pairing = given?["pairing"] as? Data ?? Data()
        Self.queue.async {
            let answer = NSExtensionItem()
            answer.userInfo = Self.turnOn(Int32(pid), pairing)
            context.completeRequest(returningItems: [answer])
        }
    }

    private static func turnOn(_ pid: Int32, _ pairing: Data) -> [String: Any] {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        // whoever has this file can control the phone, so it does not stay here
        defer { try? FileManager.default.removeItem(at: file) }
        let paths = DDIPaths.default(in: URL.libraryDirectory.appending(path: "StikJIT"))
        do {
            try pairing.write(to: file, options: .completeFileProtectionUntilFirstUserAuthentication)
            // Java always asks the script for its memory, also on phones where attaching alone would do
            try StikJIT.enableJIT(targetPID: pid, pairingFile: file, ddiPaths: paths, script: .universal, forceScript: true)
            return ["host": Int(pid)]
        } catch {
            var answer: [String: Any] = ["host": Int(pid), "problem": error.localizedDescription]
            if case StikJITError.deviceNotReady = error, case .unreachable = StikJIT.prepareDevice(pairingFile: file, paths: paths) { answer["vpn"] = true }
            return answer
        }
    }
}
