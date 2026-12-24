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

    /// Only a real phone can say whether iOS allows it; here: the code itself is right, and without StikDebug the app stays open.
    func testRunsItsOwnCodeAndSurvivesWithoutStikDebug() {
        var answered = true
        XCTAssertNil(jit_prepare(1 << 20, &answered))
        XCTAssertFalse(answered)
        jit_detach()
        let size = 1 << 20
        let code = mmap(nil, size, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANON, -1, 0)!
        XCTAssertNotEqual(code, MAP_FAILED)
        XCTAssertEqual(mprotect(code, size, PROT_READ | PROT_EXEC), 0)
        XCTAssertEqual(jit_run(code, size), 0)
    }

    /// The same Java as on a phone, only marked as one for the simulator, where it needs no StikDebug.
    func testRunsJava() async {
        let answer = await Task.detached { Phone.tryJava(asks: false) }.value
        let log = (try? String(contentsOf: .documentsDirectory.appending(path: "java.log"), encoding: .utf8)) ?? ""
        XCTAssertTrue(answer.hasPrefix("Java 25"), answer + "\n" + log)
        print("PROBA:", answer)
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
        // the game itself starts from this folder later, and would refuse such a mod
        defer { try? FileManager.default.removeItem(at: own) }
        try await install.run { _ in XCTFail("downloaded again") }
        XCTAssertTrue(FileManager.default.fileExists(atPath: own.path))
    }
}
