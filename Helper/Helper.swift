import Foundation

/// A second process of this app. An app that turns JIT on for itself would wait for itself forever, so this one is to do it.
/// For now it only says that it runs.
@objc(Helper) final class Helper: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let given = (context.inputItems.first as? NSExtensionItem)?.userInfo
        let answer = NSExtensionItem()
        answer.userInfo = ["pid": Int(getpid()), "host": given?["pid"] ?? 0]
        context.completeRequest(returningItems: [answer])
    }
}
