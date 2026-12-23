import XCTest
@testable import SlashClient

/// The parts a computer without Xcode cannot check: core.js in iOS's own engine, and a whole download. Needs the internet.
@MainActor
final class AppTests: XCTestCase {
    func testCoreAnswersAndSaysProblemsInWords() async throws {
        let versions: [String] = try await Core.shared.call("versions")
        XCTAssertTrue(versions.contains("26.3"))
        do {
            let _: Plan = try await Core.shared.call("plan", "1.8.9")
            XCTFail("1.8.9 has no plan")
        } catch { XCTAssertTrue(error.localizedDescription.contains("1.8.9")) }
    }

    func testInstallsTheGameWithOurMod() async throws {
        let install = Install(version: "26.3")
        var last = 0.0
        try await install.run { last = $0 }
        XCTAssertEqual(last, 1, accuracy: 0.001)
        XCTAssertTrue(install.ready)
        XCTAssertTrue(FileManager.default.fileExists(atPath: install.dir.appending(path: "mods/slashclient-hud.jar").path))
        // a second time there is nothing left to download, and a mod of the player's own stays
        let own = install.dir.appending(path: "mods/moj-mod.jar")
        try Data([1]).write(to: own)
        try await install.run { _ in XCTFail("downloaded again") }
        XCTAssertTrue(FileManager.default.fileExists(atPath: own.path))
    }
}
