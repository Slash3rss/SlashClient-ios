import Network
import SwiftUI
import XCTest
@testable import SlashClient

/// The parts a computer without Xcode cannot check: core.js in iOS's own engine, and a whole download. Needs the internet.
private extension OurMod {
    /// Our mod as a file, for the tests that need some mod.
    static func trial() throws -> URL {
        let jar = URL.temporaryDirectory.appending(path: "slashclient-hud-26.3.jar")
        try write(XCTUnwrap(build("26.3")), "", to: jar, note: .temporaryDirectory.appending(path: "hud-note"))
        return jar
    }
}

@MainActor
final class AppTests: XCTestCase {
    func testCoreAnswersAndSaysProblemsInWords() async throws {
        let versions: [String] = try await Core.shared.call("versions")
        XCTAssertTrue(versions.contains("26.3"))
        do {
            let _: Plan = try await Core.shared.call("plan", "0.9")
            XCTFail("0.9 has no plan")
        } catch { XCTAssertTrue(error.localizedDescription.contains("0.9")) }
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
        XCTAssertNotNil(Storage.room())
        let install = Install(profile: Profiles.first("26.3"))
        var last = 0.0
        do { try await install.run { last = $0 } } catch { return XCTFail("\(String(reflecting: error)) at \(last), free: \(Storage.room() ?? -1)") }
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

    /// A server's address that only leads to the real one, and an address that leads nowhere.
    func testAsksForServerAddresses() async {
        func ask(_ name: String) async -> String? {
            await Task.detached {
                var answer = [CChar](repeating: 0, count: 300)
                return dns_srv(name, &answer, answer.count) ? String(cString: answer) : nil
            }.value
        }
        let found = await ask("_minecraft._tcp.skyup.pl") ?? ""
        XCTAssertNotNil(found.wholeMatch(of: /\d+ \d+ \d+ \S+\./), found)
        let started = Date(), none = await ask("_minecraft._tcp.example.com")
        XCTAssertNil(none)
        XCTAssertLessThan(Date().timeIntervalSince(started), 4)
    }

    /// A server asked as the game asks, one that hangs up in the middle, and the numbers of that talk.
    func testServerStatus() async throws {
        for n in [0, 1, 127, 128, 25565, -1] as [Int32] {
            var bytes = ServerStatus.number(n)[...]
            XCTAssertEqual(try ServerStatus.number(&bytes), n)
            XCTAssertTrue(bytes.isEmpty)
        }
        let json = Data(##"{"version":{"name":"§aPaper 26.3"},"players":{"online":7,"max":100},"favicon":"data:image/png;base64,QU\nJD","description":{"text":"§b§lSky§cUP\n","extra":["x",{"text":"y","color":"#0102fF","italic":true}]}}"##.utf8)
        let server = try NWListener(using: .tcp)
        server.newConnectionHandler = { c in
            c.start(queue: .main)
            c.receive(minimumIncompleteLength: 1, maximumLength: 1000) { _, _, _, _ in
                let answer = ServerStatus.packet([0] + ServerStatus.number(Int32(json.count)) + [UInt8](json))
                // in two pieces, as on a slow link
                c.send(content: Data(answer.prefix(9)), completion: .contentProcessed { _ in c.send(content: Data(answer.dropFirst(9)), isComplete: true, completion: .contentProcessed { _ in }) })
            }
        }
        server.start(queue: .main)
        defer { server.cancel() }
        for _ in 0..<50 where server.state != .ready { try await Task.sleep(for: .milliseconds(100)) }
        let port = try XCTUnwrap(server.port), status = try await ServerStatus.of("127.0.0.1:\(port.rawValue)")
        XCTAssertEqual([status.version, "\(status.players)", "\(status.most)"], ["Paper 26.3", "7", "100"])
        XCTAssertEqual(status.icon, Data("ABC".utf8))
        XCTAssertEqual(status.motd, [.init(text: "Sky", color: 0x55FFFF, bold: true), .init(text: "UP\n", color: 0xFF5555), .init(text: "x"), .init(text: "y", color: 0x0102FF, italic: true)])
        XCTAssertEqual(ServerStatus.flat("a §ab", .init()), [.init(text: "a "), .init(text: "b", color: 0x55FF55)])
        let real = try await ServerStatus.of("skyup.pl")
        XCTAssertGreaterThan(real.most, 0)
        XCTAssertFalse(real.motd.isEmpty)
    }

    func testQuilt() async throws {
        let plan: Plan = try await Core.shared.call("plan", "26.3", "quilt-")
        XCTAssertTrue(plan.launch.main.hasPrefix("org.quiltmc."), plan.launch.main)
        let old = Profiles.root
        Profiles.root = .temporaryDirectory.appending(path: UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: Profiles.root)
            Profiles.root = old
        }
        var p = try Profiles.create("Quilt", "26.3")
        let file = Profiles.root.appending(path: "own.jar"), zip = try ZipWriter(file)
        let said = #"{"schema_version":1,"quilt_loader":{"group":"a.b","id":"own","version":"1.2","metadata":{"name":"Own"},"depends":["quilt_loader",{"id":"a.b:lib","versions":">=1"},{"id":"maybe","optional":true}]}}"#
        try zip.put("quilt.mod.json", Data(said.utf8))
        try zip.close()
        // Fabric cannot run it
        XCTAssertThrowsError(try Mods.add(p, .mods, file))
        p.loader = "quilt"
        try Profiles.save(p)
        XCTAssertEqual(Profiles.all().map(\.loads), ["quilt-"])
        try Mods.add(p, .mods, file)
        let mod = try XCTUnwrap(Mods.list(p, .mods).first)
        XCTAssertEqual([mod.mod, mod.name, mod.version], ["own", "Own", "1.2"])
        XCTAssertEqual(Mods.needs(mod, "quilt"), ["quilt_loader", "lib"])
        let troubles = try await Mods.check(p)
        XCTAssertEqual(troubles.map(\.missing), ["lib"])
        XCTAssertEqual(try Profiles.duplicate(p, worlds: false).loader, "quilt")
    }

    func testVersionsAndLoaders() async throws {
        Versions.learn(["26.5-snapshot-1", "26.4.1", "1.21.6", "25w20a", "1.21.6-pre1", "1.21.5", "25w14a", "1.13", "18w10a"])
        XCTAssertEqual(["26.5-snapshot-1", "1.21.6-pre1", "25w20a", "25w14a", "18w10a", "1.21.5"].map(Versions.like), ["26.5", "1.21.6", "1.21.6", "1.21.5", "1.13", "1.21.5"])
        XCTAssertTrue(Versions.compare("1.21.10", "1.21.9") > 0 && Versions.compare("1.21", "1.21.0") == 0 && Versions.compare("26.1", "1.21.11") > 0)
        XCTAssertTrue(OurMod.within("1.21.4", "~1.21.4") && !OurMod.within("1.21.5", "~1.21.4") && OurMod.within("1.21.7", ">=1.21.6 <1.21.9") && !OurMod.within("1.21.9", ">=1.21.6 <1.21.9") && !OurMod.within("1.21.7-rc1", ">=1.21.6"))
        XCTAssertEqual(GameKind.of("26.3").map(\.id), ["", Profile.noHud, "neoforge", "forge", "quilt", Profile.vanilla])
        XCTAssertEqual(GameKind.of("1.12.2").map(\.id), [Profile.vanilla])
        XCTAssertEqual(GameKind.of("1.20.1").map(\.id), ["", Profile.noHud, "forge", "quilt", Profile.vanilla])
        XCTAssertEqual(LoaderSteps.calmed("a = 1\n  earlyWindowControl = true\n"), "a = 1\nearlyWindowControl = false\n")
        XCTAssertEqual(LoaderSteps.calmed(""), "earlyWindowControl = false\n")
        XCTAssertEqual(Game.straight("1.19.4", ["--quickPlayMultiplayer", "a.pl:25566"]), ["--server", "a.pl", "--port", "25566"])

        let kept = Profiles.root
        Profiles.root = .temporaryDirectory.appending(path: UUID().uuidString)
        defer { Profiles.root = kept }
        // every build of our mod can be put together, and Java finds its manifest first
        for (loader, builds) in OurMod.all {
            for (name, build) in builds {
                let jar = Profiles.root.appending(path: "\(loader)-\(name).jar")
                try OurMod.write((name, build), loader, to: jar, note: Profiles.root.appending(path: "note/\(loader)-\(name)"))
                let zip = try XCTUnwrap(Zip(jar))
                // a file's name comes 30 bytes after its start
                XCTAssertEqual(try Data(contentsOf: jar).dropFirst(30).prefix(20), Data("META-INF/MANIFEST.MF".utf8))
                XCTAssertEqual(zip.names.count, build.parts.count)
                XCTAssertTrue(zip.names.contains(loader == "fabric" ? "fabric.mod.json" : "META-INF/\(loader == "neoforge" ? "neoforge." : "")mods.toml") || zip.names.contains("META-INF/mods.toml"))
            }
        }

        // a mod for NeoForge stays out of Fabric, and goes to sleep when the profile changes to Forge
        var p = try Profiles.create("Neo", "1.21.4")
        let file = Profiles.root.appending(path: "own.jar"), writer = try ZipWriter(file)
        let said = "modLoader=\"javafml\"\n[[mods]]\nmodId=\"own\"\nversion = '1.2'\ndisplayName=\"Own\" # name\n[[dependencies.own]]\nmodId=\"lib\"\ntype=\"required\"\n[[dependencies.own]]\nmodId=\"maybe\"\ntype=\"optional\"\n"
        try writer.put("META-INF/neoforge.mods.toml", Data(said.utf8))
        try writer.close()
        XCTAssertThrowsError(try Mods.add(p, .mods, file))
        p = try Profiles.toKind(p, "neoforge").0
        XCTAssertEqual([p.loads, p.plays, p.loaderName], ["neoforge-", "1.21.4|neoforge", "NeoForge"])
        try Mods.add(p, .mods, file)
        let mod = try XCTUnwrap(Mods.list(p, .mods).first)
        XCTAssertEqual([mod.mod, mod.name, mod.version], ["own", "Own", "1.2"])
        XCTAssertEqual(Mods.needs(mod, "neoforge"), ["lib"])
        let (forge, off) = try Profiles.toKind(p, "forge")
        XCTAssertEqual(off, ["Own"])
        let bare = try Profiles.toHud(forge, false)
        XCTAssertTrue(forge.hud && !bare.hud && Profiles.all().contains { $0.name == "Neo" && $0.bare })
        XCTAssertEqual(Mods.list(forge, .mods).map(\.on), [false])
        // what its first start will need
        let plan = try await Install(profile: p).plan(), launch = plan.launch
        XCTAssertFalse(launch.steps?.isEmpty ?? true)
        XCTAssertEqual(launch.natives, "333")
        XCTAssertFalse(LoaderSteps.files(launch).isEmpty)
        // a note from before these loaders
        XCTAssertNil(try JSONDecoder().decode(Launch.self, from: Data(#"{"main":"a","classpath":[],"assets":"1"}"#.utf8)).steps)
    }

    func testServerList() async throws {
        let list: [Server] = try await Core.shared.call("servers")
        XCTAssertGreaterThan(list.count, 100)
        XCTAssertTrue(list.contains { $0.online && $0.players > 0 })
    }

    func testChosenFabric() async throws {
        let all: [String] = try await Core.shared.call("loaders", "26.3")
        XCTAssertTrue(all.contains("0.20.0"), "\(all)")
        let plan: Plan = try await Core.shared.call("plan", "26.3", "0.20.0")
        XCTAssertTrue(plan.launch.classpath.contains { $0.hasSuffix("fabric-loader-0.20.0.jar") })
        let old = Profiles.root
        Profiles.root = .temporaryDirectory.appending(path: UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: Profiles.root)
            Profiles.root = old
        }
        var p = try Profiles.create("Fabric", "26.3")
        p.loaderVersion = "0.20.0"
        try Profiles.save(p)
        XCTAssertEqual(Profiles.all().map(\.loaderVersion), ["0.20.0"])
        XCTAssertEqual(try Profiles.duplicate(p, worlds: false).loaderVersion, "0.20.0")
        p.loaderVersion = "../x"
        try Profiles.save(p)
        XCTAssertEqual(Profiles.all().first { $0.id == p.id }?.loaderVersion, "")
    }

    func testLastPlaceAndServerList() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), files = FileManager.default
        defer { try? files.removeItem(at: dir) }
        for name in ["logs", "saves/Swiat", "saves/SlashClient Benchmark"] { try files.createDirectory(at: dir.appending(path: name), withIntermediateDirectories: true) }
        XCTAssertNil(LastPlace.of(dir))
        let level = dir.appending(path: "saves/Swiat/level.dat"), log = dir.appending(path: "logs/latest.log")
        try Data().write(to: level)
        try Data().write(to: dir.appending(path: "saves/SlashClient Benchmark/level.dat"))
        XCTAssertEqual(LastPlace.of(dir), .world("Swiat"))
        try Data("""
        [23:59:50] [Render thread/INFO]: Connecting to skyup.pl, 25565
        [23:59:55] [Render thread/INFO]: [System] [CHAT] [23:59:55] [x]: Connecting to zly.pl, 25565
        [00:00:10] [Render thread/INFO]: Stopping!
        """.utf8).write(to: log)
        try files.setAttributes([.modificationDate: Date.now.addingTimeInterval(-100)], ofItemAtPath: level.path)
        XCTAssertEqual(LastPlace.of(dir), .server("skyup.pl"))
        XCTAssertEqual(LastPlace.server(dir)?.1.timeIntervalSinceNow ?? 0, -20, accuracy: 5)
        try files.setAttributes([.modificationDate: Date.now], ofItemAtPath: level.path)
        XCTAssertEqual(LastPlace.of(dir), .world("Swiat"))

        let one = try XCTUnwrap(ServerFile.adding("SkyUp", "skyup.pl", to: nil)), two = try XCTUnwrap(ServerFile.adding("Inny", "inny.pl:25570", to: one))
        XCTAssertEqual(ServerFile(two)?.servers.map(\.address), ["skyup.pl", "inny.pl:25570"])
        XCTAssertNil(try ServerFile.adding("Znowu", "SkyUp.pl:25565", to: two))
        XCTAssertThrowsError(try ServerFile.adding("x", "x.pl", to: two.dropLast(9)))
    }

    @MainActor func testFpsAndResolution() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/options.txt")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        XCTAssertEqual(Settings.fps(file), 60)
        try Settings.setFps(120, file)
        XCTAssertEqual(Settings.fps(file), 120)
        try Data("lang:pl_pl\nmaxFps:120\nfov:0.5\n".utf8).write(to: file)
        try Settings.setFps(30, file)
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "lang:pl_pl\nfov:0.5\nmaxFps:30\n")
        XCTAssertEqual(Settings.resolutions.first, 1)
        let screen = UIScreen.main
        for r in Settings.resolutions {
            let width = screen.bounds.width * screen.scale * r
            XCTAssertEqual(width, width.rounded(), accuracy: 0.001)
            XCTAssertGreaterThanOrEqual(r, 0.5)
        }
    }

    /// The second process runs, has its library and says in words what is missing. Only a phone can say yes.
    func testHelperSaysWhatIsMissing() async {
        let (answer, problem): ([String: Any]?, String?) = await withCheckedContinuation { done in
            helper_ask(["pid": Int(getpid()), "pairing": Data("nothing".utf8)]) { done.resume(returning: ($0, $1)) }
        }
        XCTAssertNil(problem)
        XCTAssertEqual(answer?["host"] as? Int, Int(getpid()))
        XCTAssertEqual(answer?["vpn"] as? Bool, true, "\(answer ?? [:])")
    }

    func testPairingFile() throws {
        XCTAssertThrowsError(try Pairing.save(Data("no".utf8)))
        func plist(_ content: [String: Any]) throws -> Data { try PropertyListSerialization.data(fromPropertyList: content, format: .xml, options: 0) }
        XCTAssertThrowsError(try Pairing.save(plist(["HostCertificate": "x"])))
        XCTAssertNil(Pairing.saved)
        let good = try plist(["identifier": "test"])
        try Pairing.save(good)
        defer { try? FileManager.default.removeItem(at: .documentsDirectory.appending(path: "StikJIT")) }
        XCTAssertEqual(Pairing.saved, good)
    }

    /// Copies of mods, going back to them, and the mode for slower phones.
    func testProfileOptions() async throws {
        let files = FileManager.default, dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
        var p = try Profiles.save(Profile(dir: dir, version: "26.3", name: "Minecraft 26.3", account: "1", weak: "light"))
        defer { try? files.removeItem(at: dir) }
        func put(_ path: String, _ text: String) throws {
            let to = dir.appending(path: path)
            try files.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: to, atomically: true, encoding: .utf8)
        }
        func read(_ path: String) -> String? { try? String(contentsOf: dir.appending(path: path), encoding: .utf8) }
        try put("mods/a.jar", "stary")
        try put("mods/slashclient-hud.jar", "nasz")
        try put("config/a.json", "{}")
        try put("saves/Swiat/level.dat", "swiat")
        let first = try Snapshots.make(p, "Pierwsza")
        p = try Profiles.toVersion(p, "26.4.1")
        XCTAssertEqual([p.name, p.version, p.account, p.weak], ["Minecraft 26.4.1", "26.4.1", "1", "light"])
        XCTAssertNil(read("mods/slashclient-hud.jar"))
        try put("mods/a.jar", "nowy")
        try put("mods/b.jar", "dodany")
        p = try Snapshots.restore(p, first)
        XCTAssertEqual([p.version, p.name], ["26.3", "Minecraft 26.3"])
        XCTAssertEqual([read("mods/a.jar"), read("mods/b.jar"), read("config/a.json"), read("saves/Swiat/level.dat")], ["stary", nil, "{}", "swiat"])
        // what was there before going back is a copy too, and only the last ones stay
        p = try Snapshots.restore(p, try XCTUnwrap(Snapshots.list(p).first { $0.id != first.id }))
        XCTAssertEqual([p.version, read("mods/a.jar"), read("mods/b.jar")], ["26.4.1", "nowy", "dodany"])
        for i in 0..<6 { try Snapshots.make(p, "\(i)") }
        XCTAssertEqual(Snapshots.list(p).map(\.label), ["5", "4", "3", "2", "1"])

        let install = Install(profile: p)
        try put("options.txt", "renderDistance:14\n")
        try await Weak.apply(install)
        XCTAssertEqual(read("options.txt")?.contains("renderDistance:8\n"), true)
        p.weak = ""
        try await Weak.apply(Install(profile: p))
        XCTAssertEqual(read("options.txt"), "renderDistance:14\n")
        XCTAssertEqual([Weak.memory(p, 4096), Weak.memory(Profile(dir: dir, version: "26.3", name: "", weak: "lighter"), 4096)], [4096, 2048])
    }

    /// What a profile can be, its memory and its picture, and which games there are.
    func testKindsOfProfiles() async throws {
        let kept = Profiles.root, icons = IconLibrary.folder
        Profiles.root = .temporaryDirectory.appending(path: UUID().uuidString)
        IconLibrary.folder = .temporaryDirectory.appending(path: UUID().uuidString)
        defer { Profiles.root = kept; IconLibrary.folder = icons }
        var p = try Profiles.create("A", "26.3")
        XCTAssertTrue(Install(profile: p).withHud)
        (p.loader, p.memory) = (Profile.noHud, 3072)
        p = try Profiles.setBlock(p, "diamond-ore")
        XCTAssertEqual(Profiles.all(), [p])
        XCTAssertEqual([p.iconName, p.loads, p.loaderName], ["block:diamond-ore", "", "Fabric"])
        XCTAssertEqual([Weak.memory(p, 2048), Weak.memory(try Profiles.create("B", "26.3"), 2048)], [3072, 2048])
        // our mod goes from the profile that does not want it
        let install = Install(profile: p)
        try FileManager.default.createDirectory(at: install.hud.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1]).write(to: install.hud)
        try install.putHud()
        XCTAssertFalse(FileManager.default.fileExists(atPath: install.hud.path))
        let copy = try Profiles.duplicate(p, worlds: false)
        XCTAssertEqual([copy.loader, copy.iconName, "\(copy.memory)"], [Profile.noHud, "block:diamond-ore", "3072"])
        // to a file and back, and one of the plain game
        p.loader = Profile.vanilla
        var neo = copy
        (neo.loader, neo.bare, neo.java) = ("neoforge", true, "-Xmx5g  -Dslash.a=1 -Xss2m")
        for one in [copy, neo, try Profiles.save(p)] {
            let file = try await Modpacks.save(one, worlds: false), back = try await Modpacks.install(file) { _ in }
            XCTAssertEqual([back.loader, back.iconName, back.version], [one.loader, "block:diamond-ore", "26.3"])
            XCTAssertEqual(["\(back.bare)", back.java], ["\(one.bare)", one.loader == "neoforge" ? "-Dslash.a=1 -Xss2m" : ""])
            XCTAssertEqual(back.loaderVersion.isEmpty, one.loader != "neoforge")
        }
        // a picture of the player's own wins, and a block puts it among the others
        try Profiles.setIcon(p, UIGraphicsImageRenderer(size: CGSize(width: 90, height: 60)).pngData { $0.fill(CGRect(x: 0, y: 0, width: 90, height: 60)) })
        XCTAssertEqual(p.iconName, "custom")
        XCTAssertEqual(try Profiles.setBlock(p, "").iconName, "")
        XCTAssertEqual(IconLibrary.list().count, 1)
        for block in Profile.blocks where !block.isEmpty { XCTAssertNotNil(UIImage(named: "block_" + block.replacingOccurrences(of: "-", with: "_")), block) }

        // both fonts with the signs are in the app
        for font in ["FontAwesome7Free-Solid", "FontAwesome7Brands-Regular"] { XCTAssertNotNil(UIFont(name: font, size: 12), font) }

        let versions: [String] = try await Core.shared.call("versions")
        XCTAssertTrue(["26.4-pre-3", "26.2", "1.21.4", "25w41a", "1.0"].allSatisfy(versions.contains))
        XCTAssertTrue(["26.3", "26.4", "26.4.1", "26.2", "1.21.4", "1.20.1"].allSatisfy(Install.modded) && !["26.4-pre-3", "1.19.4"].contains(where: Install.modded))
        XCTAssertTrue(Versions.snapshot("26.4-pre-3") && !Versions.snapshot("26.4.1"))
        let plain: Plan = try await Core.shared.call("plan", "26.4-pre-3", Profile.vanilla)
        XCTAssertEqual(plain.launch.main, "net.minecraft.client.main.Main")
    }

    /// Settings, servers and packs common to two profiles.
    func testSharedSettings() async throws {
        let kept = Profiles.root, files = FileManager.default
        Profiles.root = .temporaryDirectory.appending(path: UUID().uuidString)
        defer { Profiles.root = kept }
        func servers(_ list: [String]) -> Data {
            func text(_ s: String) -> Data { Data([UInt8(s.utf8.count >> 8), UInt8(s.utf8.count & 255)]) + Data(s.utf8) }
            var d = Data([10, 0, 0, 9])
            d.append(text("servers"))
            d.append(contentsOf: [10, 0, 0, 0, UInt8(list.count)] as [UInt8])
            for s in list {
                d.append(1)
                d.append(text("hidden"))
                d.append(contentsOf: [0, 8] as [UInt8])
                d.append(text("ip"))
                d.append(text(s))
                d.append(0)
            }
            d.append(0)
            return d
        }
        func put(_ p: Profile, _ name: String, _ data: Data) throws {
            let to = p.dir.appending(path: name)
            try files.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: to)
        }
        func text(_ p: Profile, _ name: String) -> String { (try? String(contentsOf: p.dir.appending(path: name), encoding: .utf8)) ?? "" }
        func addresses(_ p: Profile) throws -> [String] { try XCTUnwrap(ServerFile(Data(contentsOf: p.dir.appending(path: "servers.dat")))).servers.map(\.address) }

        var a = try Profiles.create("A", "26.3"), b = try Profiles.create("B", "26.4.1")
        a.shared = true
        b.shared = true
        (a, b) = (try Profiles.save(a), try Profiles.save(b))
        try put(a, "options.txt", Data("fov:0.5\nresourcePacks:[\"a\"]\n".utf8))
        try put(b, "options.txt", Data("fov:0.1\nresourcePacks:[\"b\"]\nnew:1\n".utf8))
        try put(a, "servers.dat", servers(["skyup.pl"]))
        try put(b, "servers.dat", servers(["inny.pl", "SkyUp.pl:25565"]))
        try await Sync.before(a)
        try await Sync.before(b)
        XCTAssertEqual(Set(text(b, "options.txt").split(separator: "\n")), ["fov:0.5", "resourcePacks:[\"b\"]", "new:1"])
        XCTAssertEqual(try addresses(b), ["skyup.pl", "inny.pl"])
        // changed in one, seen in the other at its next start; one cut short changes nothing
        try put(b, "options.txt", Data("fov:0.9\nresourcePacks:[\"b\"]\n".utf8))
        try await Sync.before(a)
        XCTAssertTrue(text(a, "options.txt").contains("fov:0.9\n"))
        XCTAssertTrue(text(a, "options.txt").contains("resourcePacks:[\"a\"]\n"))
        XCTAssertEqual(try addresses(a), ["skyup.pl", "inny.pl"])
        try put(b, "servers.dat", servers(["x.pl"]).dropLast(4))
        try await Sync.before(a)
        XCTAssertEqual(try addresses(a), ["skyup.pl", "inny.pl"])

        try put(a, "resourcepacks/Moja.zip", Data([1]))
        try SharedPacks.join(a)
        try SharedPacks.join(a)
        a.packs = true
        XCTAssertEqual(try files.contentsOfDirectory(atPath: SharedPacks.of(a).dir.appending(path: "resourcepacks").path), ["Moja.zip"])
        XCTAssertEqual(text(a, "resourcepacks/Moja.zip"), "\u{1}")
        XCTAssertEqual(Profiles.all().count, 2)
    }

    func testOfflineAccount() throws {
        // what Java's UUID.nameUUIDFromBytes gives, so worlds and servers know the player from a PC
        XCTAssertEqual(try Account.offline("Notch").uuid, "b50ad385-829d-3141-a216-7e7d7539ba7f")
        XCTAssertThrowsError(try Account.offline("Zażółć"))
        XCTAssertThrowsError(try Account.offline("ab"))
    }

    func testBenchmarkResults() throws {
        let kept = Profiles.root
        Profiles.root = .temporaryDirectory.appending(path: UUID().uuidString)
        defer { Profiles.root = kept }
        let p = try Profiles.create("Test", "26.3"), folder = p.dir.appending(path: "config")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func one(_ at: Int, _ fps: Double) -> Json {
            ["at": at, "version": "26.3", "world": "Moj sekret", "scene": "v1", "frames": 6000, "stutters": 3, "cpu": 0.42, "gpu": 95.4, "fps": ["avg": fps, "low1": 48.2, "low01": 40.0] as Json,
             "scenes": [["id": "forest", "avg": 60.4, "low1": 50.0] as Json], "settings": ["width": 2622, "height": 1206, "renderDistance": 8, "mods": 5] as Json, "hardware": ["gpu": "Apple A19 GPU", "java": "25.0.5.1-internal (x)"] as Json]
        }
        try JSONSerialization.data(withJSONObject: [one(1000, 40), one(2000, 60)]).write(to: folder.appending(path: "slashclient-benchmarks.json"))
        let all = Benchmark.all(), new = try XCTUnwrap(all.first)
        XCTAssertEqual([all.count, new.average, new.low, new.cpu, new.gpu], [2, 60, 48, 42, 95])
        XCTAssertEqual(new.change(all), " (+50%)")
        XCTAssertEqual(new.payload.object("device")?.text("java"), "25.0.5.1 (x)")
        XCTAssertFalse(String(decoding: new.payload.data, as: UTF8.self).contains("sekret"))
        // the launcher's own test: its world, and what it makes of the frames
        for v in ["1.21.4", "26.1", "26.3"] {
            var other = p
            other.version = v
            try QuickTest.prepare(other)
            XCTAssertTrue(FileManager.default.fileExists(atPath: p.dir.appending(path: "saves/\(QuickTest.world)/level.dat").path), v)
        }
        try FileManager.default.removeItem(at: p.dir.appending(path: "saves/\(QuickTest.world)/slashclient-benchmark"))
        XCTAssertThrowsError(try QuickTest.prepare(p)) // now it is the player's own
        var at = (0...198).map { Double($0) / 100 }
        at.append(at[198] + 0.1)
        let fps = try XCTUnwrap(QuickTest.fps(at))
        XCTAssertEqual([Benchmark.whole(fps, "avg"), Benchmark.whole(fps, "low1"), Benchmark.whole(fps, "low01")], [96, 10, 10])
        XCTAssertNil(QuickTest.fps([]))
    }

    func testProfiles() throws {
        let kept = Profiles.root, chosen = UserDefaults.standard.string(forKey: "profile")
        Profiles.root = .temporaryDirectory.appending(path: UUID().uuidString)
        defer { Profiles.root = kept; UserDefaults.standard.set(chosen, forKey: "profile") }
        // a new player, and one from before there were profiles
        XCTAssertEqual(Profiles.current().name, "Minecraft 26.3")
        let world = Profiles.root.appending(path: "Minecraft 26.3/saves/Swiat/level.dat")
        try FileManager.default.createDirectory(at: world.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1]).write(to: world)
        XCTAssertEqual(Profiles.all().map(\.key), ["Minecraft 26.3"])
        let new = try Profiles.create("  Testowy ", "26.4.1")
        Profiles.choose(new)
        XCTAssertEqual(Profiles.current(), new)
        XCTAssertEqual([new.key, new.name], ["Profile/1", "Testowy"])
        // removing keeps the worlds, only erasing does not
        let old = Profiles.all()[0]
        try Profiles.delete(old)
        XCTAssertEqual(Profiles.visible(), [new])
        XCTAssertTrue(FileManager.default.fileExists(atPath: world.path))
        try Profiles.delete(old, false)
        try Profiles.rename(old, "Stary")
        XCTAssertEqual(Profiles.visible().map(\.name), ["Stary", "Testowy"])
        try Profiles.erase(old)
        XCTAssertFalse(FileManager.default.fileExists(atPath: world.path))
        XCTAssertEqual(Profiles.all(), [new])
    }

    /// The real Modrinth: a mod with one it needs, for the version we play.
    func testAccounts() throws {
        let one = Account(name: "A", uuid: "1", token: "t", refresh: "r", expiresAt: 5), two = Account(name: "B", uuid: "2", token: "t", refresh: "r", expiresAt: 5)
        // what the app saved before it could hold a few
        var all = Accounts(saved: try JSONEncoder().encode(one))
        XCTAssertEqual(all.chosen, one)
        all.put(two)
        XCTAssertEqual(all.chosen, one)
        all.uuid = "2"
        all.put(Account(name: "B", uuid: "2", token: "new", refresh: "r", expiresAt: 6))
        XCTAssertEqual(Accounts(saved: try JSONEncoder().encode(all)), all)
        XCTAssertEqual(all.chosen?.token, "new")
        XCTAssertEqual(all.all.count, 2)
        all.all.removeAll { $0.uuid == "2" }
        XCTAssertEqual(all.chosen, one)
        XCTAssertEqual(Accounts(saved: Data("?".utf8)), Accounts())
    }

    @MainActor func testSkins() async throws {
        func drawn(_ size: CGSize, _ parts: [(UIColor, CGRect)]) -> Data {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).pngData { c in for (color, box) in parts { color.setFill(); c.fill(box) } }
        }
        func dot(_ image: CGImage, _ x: Int, _ y: Int) -> [UInt8] {
            let c = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            c.draw(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1))!, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return Array(UnsafeBufferPointer(start: c.data!.bindMemory(to: UInt8.self, capacity: 4), count: 4))
        }
        let red: [UInt8] = [255, 0, 0, 255], blue: [UInt8] = [0, 0, 255, 255]
        // old: all black with a red front of the leg's left edge; the other leg has it on its right
        let old = try Skin(drawn(CGSize(width: 64, height: 32), [(.black, CGRect(x: 0, y: 0, width: 64, height: 32)), (.red, CGRect(x: 4, y: 20, width: 1, height: 12)), (.blue, CGRect(x: 8, y: 8, width: 8, height: 8))]))
        XCTAssertEqual([old.picture.width, old.picture.height], [64, 64])
        XCTAssertEqual(dot(old.picture, 4, 20), red)
        XCTAssertEqual(dot(old.picture, 16 + 7, 52), red)
        XCTAssertEqual(dot(old.picture, 40, 8)[3], 0, "a solid hat is no hat")
        XCTAssertEqual(dot(try XCTUnwrap(old.head.cgImage), 3, 3), blue)
        XCTAssertFalse(old.slim)
        XCTAssertTrue(try Skin(drawn(CGSize(width: 64, height: 64), [(.red, CGRect(x: 8, y: 8, width: 8, height: 8))])).slim)
        XCTAssertThrowsError(try Skin(drawn(CGSize(width: 32, height: 32), [])))
        XCTAssertThrowsError(try Skin(Data("no".utf8)))

        let usual = Skins.folder
        Skins.folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: Skins.folder); Skins.folder = usual }
        try Skins.keep(old, "Mine")
        try Skins.keep(old, "Other")
        XCTAssertEqual(Skins.kept().map(\.name), ["Mine"])
        try Skins.rename(Skins.kept()[0].id, " New ")
        XCTAssertEqual(Skins.kept().map(\.name), ["New"])
        try Skins.forget(Skins.kept()[0])
        XCTAssertTrue(Skins.kept().isEmpty)

        // from Mojang, seen from both sides
        let notch = try await Skins.current("069a79f4-44e9-4726-a5be-fca90e38aaf5")
        let skin = try XCTUnwrap(notch), cape = drawn(CGSize(width: 64, height: 32), [(.purple, CGRect(x: 0, y: 0, width: 64, height: 32))])
        let view = HStack { SkinView(skin: skin); SkinView(skin: skin, cape: UIImage(data: cape)?.cgImage, back: true) }.frame(width: 400, height: 320).background(Color.back)
        try XCTUnwrap(ImageRenderer(content: view).uiImage?.pngData()).write(to: URL.documentsDirectory.appending(path: "skin.png"))
    }

    func testProfileCopyAndPicture() throws {
        let usual = Profiles.root, files = FileManager.default
        Profiles.root = files.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: Profiles.root); Profiles.root = usual }
        let p = Profiles.first("26.3")
        for (path, text) in [("mods/a.jar", "a"), ("saves/W/level.dat", "w"), ("options.txt", "o"), ("backups/x.zip", "b")] {
            let file = p.dir.appending(path: path)
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        XCTAssertThrowsError(try Profiles.setIcon(p, Data("no".utf8)))
        try Profiles.setIcon(p, UIGraphicsImageRenderer(size: CGSize(width: 900, height: 600)).pngData { $0.fill(CGRect(x: 0, y: 0, width: 900, height: 600)) })
        XCTAssertEqual(UIImage(contentsOfFile: p.icon.path)?.size.width, 256)
        let bare = try Profiles.duplicate(p, worlds: false), whole = try Profiles.duplicate(p, worlds: true)
        func has(_ p: Profile, _ path: String) -> Bool { files.fileExists(atPath: p.dir.appending(path: path).path) }
        XCTAssertEqual(["mods/a.jar", "saves/W/level.dat", "options.txt", "backups/x.zip", ".slashclient/icon.png"].map { has(bare, $0) }, [true, false, true, false, true])
        XCTAssertTrue(has(whole, "saves/W/level.dat"))
        XCTAssertTrue(has(p, "saves/W/level.dat"))
        XCTAssertEqual(Set([p.name, bare.name, whole.name]).count, 3)
        XCTAssertEqual(whole.version, "26.3")
        _ = try Profiles.setBlock(p, "")
        XCTAssertFalse(has(p, ".slashclient/icon.png"))
    }

    func testMods() async throws {
        let p = Profile(dir: .temporaryDirectory.appending(path: UUID().uuidString), version: "26.3", name: "Test")
        defer { try? FileManager.default.removeItem(at: p.dir) }
        let hud = try OurMod.trial()
        XCTAssertEqual(Mods.describe(hud, .mods, "x")?.name.isEmpty, false)
        XCTAssertThrowsError(try Mods.add(p, .mods, hud))
        XCTAssertThrowsError(try Mods.add(p, .shaders, hud))
        let found: [Found] = try await Core.shared.call("search", "mod menu", "mods", "26.3", "0")
        XCTAssertTrue(found.contains { $0.project == "mOgUt4GM" })
        let named = try await Mods.named(["cf:238222", "AANobbMI"])
        XCTAssertEqual(named.map(\.project), ["cf:238222", "AANobbMI"])
        XCTAssertEqual(named.last?.title, "Sodium")
        try await Mods.install(p, .mods, "mOgUt4GM")
        let list = Mods.list(p, .mods)
        print("MODS:", list.map { "\($0.mod) \($0.version)" })
        XCTAssertGreaterThan(list.count, 1)
        XCTAssertTrue(Mods.projects(p).contains("mOgUt4GM"))
        let menu = try XCTUnwrap(list.first { $0.mod == "modmenu" })
        try Mods.turn(menu, false)
        XCTAssertEqual(Mods.list(p, .mods).first { $0.mod == "modmenu" }?.on, false)
        // again: in the same place, and still off
        try await Mods.install(p, .mods, "mOgUt4GM")
        XCTAssertEqual(Mods.list(p, .mods).map(\.id), list.map(\.id))
        XCTAssertEqual(Mods.list(p, .mods).first { $0.mod == "modmenu" }?.on, false)
        // a missing one that is there and off is only switched on
        let left = try await Mods.addMissing(p, ["modmenu"])
        XCTAssertEqual(left, [])
        XCTAssertEqual(Mods.list(p, .mods).first { $0.mod == "modmenu" }?.on, true)
        _ = try await Mods.updates(p, .mods)
        for m in Mods.list(p, .mods) { try Mods.delete(m) }
        XCTAssertTrue(Mods.projects(p).isEmpty)
    }

    /// Without them the launcher would show Apple's letters and empty squares, and say nothing.
    func testDatapacksAndChosenVersions() async throws {
        let p = Profile(dir: .temporaryDirectory.appending(path: UUID().uuidString), version: "26.3", name: "Test")
        defer { try? FileManager.default.removeItem(at: p.dir) }
        let all: [Build] = try await Core.shared.call("versionsOf", "mOgUt4GM", "mods", "26.3")
        let last = try XCTUnwrap(all.last)
        try await Mods.install(p, .mods, "mOgUt4GM", chosen: last.id)
        XCTAssertTrue(Mods.projects(p).contains("mOgUt4GM"))
        let found: [Found] = try await Core.shared.call("search", "", "datapacks", "26.3", "0")
        let pack = try XCTUnwrap(found.first), world = Mods.within(p, p.dir.appending(path: "saves/Swiat"))
        try await Mods.install(world, .datapacks, pack.project)
        print("DATAPACK:", Mods.list(world, .datapacks).map(\.name))
        XCTAssertEqual(Mods.list(world, .datapacks).count, 1)
        XCTAssertEqual(Mods.projects(world), [pack.project])
    }

    func testModpack() async throws {
        let kept = Profiles.root
        Profiles.root = .temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: Profiles.root); Profiles.root = kept }
        // the most popular one that runs here
        let found: [Found] = try await Core.shared.call("search", "", "modpacks", "", "0")
        let first = try XCTUnwrap(found.first), files: [Extra] = try await Core.shared.call("pick", first.project, "modpacks", "", "[]", "")
        let file = try await Install.fetch(files[0].url, files[0].sha1)
        var last = 0.0
        let made = try await Modpacks.install(file) { last = $0 }
        print("MODPACK:", first.title, made.name, made.version, Mods.list(made, .mods).count, "mods", Mods.projects(made).count, "known")
        XCTAssertEqual(last, 1, accuracy: 0.001)
        XCTAssertEqual(Profiles.all(), [made])
        XCTAssertGreaterThan(Mods.list(made, .mods).count, 3)
        XCTAssertFalse(Mods.projects(made).isEmpty)
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: made.dir.appending(path: "mods").path).contains { $0.hasPrefix("fabric-api-") })
        XCTAssertFalse(FileManager.default.fileExists(atPath: Profiles.stage.path))
        // no pack at all: nothing changes
        let hud = try OurMod.trial()
        await XCTAssertThrowsErrorAsync(try await Modpacks.install(hud) { _ in })
        XCTAssertEqual(Profiles.all(), [made])
    }

    /// Another version of a pack in the same profile: what is the player's stays, and a broken one changes nothing.
    func testModpackUpdate() async throws {
        let kept = Profiles.root, files = FileManager.default
        Profiles.root = .temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: Profiles.root, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: Profiles.root); Profiles.root = kept }
        func zip(_ name: String, _ parts: [(String, Data)]) throws -> URL {
            let to = Profiles.root.appending(path: name), zip = try ZipWriter(to)
            for (path, data) in parts { try zip.put(path, data) }
            try zip.close()
            return to
        }
        func mod(_ id: String, _ version: String, needs: String = "java") throws -> Data {
            let about = "{\"id\": \"\(id)\", \"name\": \"\(id)\", \"version\": \"\(version)\", \"depends\": {\"\(needs)\": \"*\"}}"
            return try Data(contentsOf: zip("mod.jar", [("fabric.mod.json", Data(about.utf8))]))
        }
        let index = Data("{\"name\": \"Paczka\", \"dependencies\": {\"minecraft\": \"26.3\", \"fabric-loader\": \"0.20.1\"}, \"files\": []}".utf8)
        let old = try zip("old.mrpack", [("modrinth.index.json", index), ("overrides/mods/a-1.jar", mod("a", "1")), ("overrides/mods/b-1.jar", mod("b", "1", needs: "a")), ("overrides/mods/gone.jar", mod("gone", "1")), ("overrides/config/a.json", Data("1".utf8)), ("overrides/options.txt", Data("fov:0\n".utf8))])
        let new = try zip("new.mrpack", [("modrinth.index.json", index), ("overrides/mods/a-2.jar", mod("a", "2")), ("overrides/mods/b-2.jar", mod("b", "2", needs: "a")), ("overrides/config/a.json", Data("2".utf8)), ("overrides/options.txt", Data("fov:0\n".utf8)), ("overrides/modpack.json", Data("x".utf8))])
        let from = { (id: String) in PackOrigin(project: "p", title: "Paczka", id: id, number: id, at: id, files: []) }
        let p = try await Modpacks.install(old, from("1")) { _ in }
        XCTAssertEqual(Modpacks.origin(p)?.files, ["mods/a-1.jar", "mods/b-1.jar", "mods/gone.jar"])
        let mods = Mods.list(p, .mods)
        XCTAssertEqual(Mods.dependent(mods, mods.filter { $0.mod == "a" }, "").map(\.mod), ["b"])
        // what the player did since
        try Mods.turn(mods.first { $0.mod == "b" }!, false)
        try mod("own", "1").write(to: p.dir.appending(path: "mods/own.jar"))
        try "fov:1\n".write(to: p.dir.appending(path: "options.txt"), atomically: true, encoding: .utf8)
        // one that cannot be read changes nothing
        await XCTAssertThrowsErrorAsync(try await Modpacks.update(p, Profiles.root.appending(path: "mod.jar"), from("x")) { _ in })
        XCTAssertEqual(Mods.list(p, .mods).count, 4)
        let now = try await Modpacks.update(p, new, from("2")) { _ in }
        XCTAssertEqual(Mods.list(now, .mods).map { "\($0.id) \($0.on)" }, ["a-2.jar true", "b-2.jar false", "own.jar true"])
        XCTAssertEqual(try String(contentsOf: now.dir.appending(path: "config/a.json"), encoding: .utf8), "2")
        XCTAssertEqual(try String(contentsOf: now.dir.appending(path: "options.txt"), encoding: .utf8), "fov:1\n")
        XCTAssertEqual(Modpacks.origin(now)?.id, "2")
        XCTAssertEqual(Snapshots.list(now).count, 1)
        // a file the player got alone
        let data = try mod("reka", "1"), file = Profiles.root.appending(path: "Pobrany (1).jar")
        try data.write(to: file)
        try Hands.save(now, [Hand(project: "cf:7", title: "Reka", name: "reka.jar", page: "", folder: "mods", sha1: Install.sha1(file))])
        XCTAssertEqual(try Mods.byHand(now, [old]), 0)
        XCTAssertEqual(try Mods.byHand(now, [file]), 1)
        XCTAssertTrue(Hands.of(now).isEmpty)
        XCTAssertTrue(Mods.projects(now).contains("cf:7"))
    }

    /// Files of settings, the code of the HUD and keys.
    func testProfileTools() async throws {
        let files = FileManager.default, dir = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let p = try Profiles.save(Profile(dir: dir, version: "26.3", name: "Test", java: "-XX:+UseZGC"))
        defer { try? files.removeItem(at: dir) }
        try files.createDirectory(at: dir.appending(path: "config/a"), withIntermediateDirectories: true)
        let file = dir.appending(path: "config/a/b.json")
        try (Data([0xEF, 0xBB, 0xBF]) + Data("{\r\n}".utf8)).write(to: file)
        XCTAssertEqual(ConfigFiles.list(p).map(\.path), ["a/b.json"])
        let read = try ConfigFiles.read(p, "a/b.json")
        XCTAssertEqual(read.text, "{\n}")
        let saved = try ConfigFiles.write(p, read, "{\n1}")
        XCTAssertEqual(try Data(contentsOf: file), Data([0xEF, 0xBB, 0xBF]) + Data("{\r\n1}".utf8))
        XCTAssertThrowsError(try ConfigFiles.write(p, read, "x")) { XCTAssertTrue($0 is ConfigFiles.Changed) }
        try ConfigFiles.back(p, saved.path)
        XCTAssertEqual(try ConfigFiles.read(p, "a/b.json").text, "{\n}")
        try ConfigFiles.defaults(p, "a/b.json")
        XCTAssertEqual(ConfigFiles.list(p).map(\.path), ["a/b.json.bak"])
        for path in ["../profile.json", "", "a/../../profile.json"] { XCTAssertThrowsError(try ConfigFiles.read(p, path)) }

        XCTAssertThrowsError(try HudCode.copy(p))
        let hud = dir.appending(path: "config/slashclient-hud.json")
        try Data("{\"modules\": {}, \"autoTool\": false, \"a\": 1}".utf8).write(to: hud)
        // what the launcher for a PC writes for {"modules":{"fps":{}},"autoTool":true}
        try HudCode.paste(p, "SCHUD1:q1bKzU8pzUktVrKqVkorAFG1tTpKiaUl-SH5-TlKViVFpam1AA")
        let now = Json.of(try Data(contentsOf: hud))
        XCTAssertNotNil(now.object("modules")?["fps"])
        XCTAssertEqual(now["autoTool"] as? Bool, false)
        XCTAssertNotNil(try HudCode.decode(HudCode.copy(p))["modules"])
        XCTAssertThrowsError(try HudCode.paste(p, "SCHUD1:abc"))
        let java = try await JavaArgs.of(p.java + " -jar", p)
        XCTAssertEqual([java.args.last, java.wrong.first], ["-XX:+UseZGC", "-jar"])
    }

    /// The summary of a game, and a part cut out of a clip.
    func testSessionsAndTrimming() async throws {
        let files = FileManager.default, kept = Profiles.root, folder = Sessions.folder
        Profiles.root = .temporaryDirectory.appending(path: UUID().uuidString)
        Sessions.folder = Profiles.root
        defer { try? files.removeItem(at: Profiles.root); Profiles.root = kept; Sessions.folder = folder }
        let p = try Profiles.create("Gra", "26.3")
        Sessions.begin(p)
        Sessions.tick(20_000)
        let short = await Sessions.finish()
        XCTAssertNil(short)
        Sessions.begin(p)
        Sessions.tick(90_000, .now.addingTimeInterval(90))
        try files.createDirectory(at: p.dir.appending(path: "config"), withIntermediateDirectories: true)
        let mod: Json = ["v": 1, "startedAt": Int(Date.now.timeIntervalSince1970 * 1000), "deaths": 2, "blocks": ["mined": 5], "distance": ["walk": 1200.5, "fly": 300], "places": [["name": "skyup.pl", "ms": 60000]] as [Json]]
        try mod.data.write(to: p.dir.appending(path: "config/slashclient-session.json"))
        let made = await Sessions.finish(), s = try XCTUnwrap(made)
        XCTAssertEqual(s.places, [Session.Place(name: "skyup.pl", ms: 60000)])
        XCTAssertEqual([s.stats["deaths"], s.stats["mined"], s.stats["distance"]], [2, 5, 1500.5])
        XCTAssertEqual(s.lines.count, 3)
        XCTAssertEqual(Sessions.all(), [s])
        let again = await Sessions.finish()
        XCTAssertNil(again)

        let clip = p.dir.appending(path: "clips/a.avi")
        try files.createDirectory(at: clip.deletingLastPathComponent(), withIntermediateDirectories: true)
        // frames of different, also odd, sizes
        func part(_ name: String, _ data: Data) -> Data { Data(name.utf8) + withUnsafeBytes(of: UInt32(data.count).littleEndian) { Data($0) } + data + Data(count: data.count & 1) }
        var head = Data(count: 56)
        head.replaceSubrange(0..<4, with: withUnsafeBytes(of: UInt32(50_000).littleEndian) { Data($0) })
        head[32] = 8; head[36] = 6
        var frames = Data("movi".utf8)
        for i in 0..<6 { frames.append(part("00dc", Data([0xFF, 0xD8]) + Data(repeating: UInt8(i), count: 3 + i))) }
        var about = Data("hdrl".utf8), all = Data("AVI ".utf8)
        about.append(part("avih", head))
        all.append(part("LIST", about))
        all.append(part("LIST", frames))
        try part("RIFF", all).write(to: clip)
        let whole = try XCTUnwrap(Clip(clip)), cut = try whole.trimmed(clip, 2...4), new = try XCTUnwrap(Clip(cut))
        XCTAssertEqual(cut.lastPathComponent, "a-trim.avi")
        XCTAssertEqual(new.frames.indices.map(new.frame), [2, 3, 4].map(whole.frame))
        XCTAssertEqual([new.width, new.height], [8, 6])
        XCTAssertEqual(new.time, 0.05, accuracy: 0.0001)
        XCTAssertThrowsError(try whole.trimmed(clip, 1...1))
    }

    func testProfileToAFile() async throws {
        let kept = Profiles.root, files = FileManager.default
        Profiles.root = .temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: Profiles.root); Profiles.root = kept }
        let p = try Profiles.create("Żółw/1", "26.3")
        func put(_ path: String, _ text: String) throws {
            let file = p.dir.appending(path: path)
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        for (path, text) in [("mods/moj.jar", "mod"), ("mods/off.jar.disabled", "x"), ("mods/slashclient-hud.jar", "x"), ("config/a/b.json", "{}"), ("saves/Świat/level.dat", "świat"), ("saves/Świat/session.lock", "x"), ("options.txt", "fov:1\npreferredGraphicsBackend:vulkan\n")] { try put(path, text) }
        let small = try await Modpacks.save(p, worlds: false), bare = Set(try XCTUnwrap(Zip(small)).names)
        XCTAssertEqual(bare, ["overrides/mods/moj.jar", "overrides/config/a/b.json", "overrides/options.txt", "slashclient.profile.json", "modrinth.index.json"])
        // what goes to other people
        try put("config/klucz.json", "{\"token\": \"abcdefgh\"}")
        XCTAssertEqual(Shares.risky(p, options: true), ["config/klucz.json": ["token"]])
        let given = try await Modpacks.save(p, worlds: false, options: false, servers: false, without: ["config/klucz.json"])
        XCTAssertEqual(Set(try XCTUnwrap(Zip(given)).names), ["overrides/mods/moj.jar", "overrides/config/a/b.json", "slashclient.profile.json", "modrinth.index.json"])
        let file = try await Modpacks.save(p, worlds: true)
        XCTAssertEqual(file.lastPathComponent, "Żółw_1.mrpack")
        let made = try await Modpacks.install(file) { _ in }
        XCTAssertEqual(made.name, "Żółw/1 2")
        XCTAssertEqual(try String(contentsOf: made.dir.appending(path: "saves/Świat/level.dat"), encoding: .utf8), "świat")
        XCTAssertEqual(try String(contentsOf: made.dir.appending(path: "mods/moj.jar"), encoding: .utf8), "mod")
        XCTAssertEqual(try String(contentsOf: made.dir.appending(path: "options.txt"), encoding: .utf8), "fov:1\n")
    }

    func testCodes() throws {
        XCTAssertEqual(["abcd-efgh", " ABCDEFGH ", "Mój profil „X” w SlashClient: ABCD-EFGH", "ABCD-EFG0", "nic"].map(Shares.code), ["ABCDEFGH", "ABCDEFGH", "ABCDEFGH", nil, nil])
        XCTAssertEqual(Shares.shown("ABCDEFGH"), "ABCD-EFGH")
        XCTAssertEqual(["{\"password\": \"tajne123\"}", "api_key = abcdef", "https://discord.com/api/webhooks/1/ab"].map { Shares.secrets($0) }, [["password"], ["api_key"], ["webhook URL"]])
        XCTAssertEqual(["{\"tokenCount\": \"12345\"}", "password = none", "fov: 90.5", "token: true"].map { Shares.secrets($0) }, [[], [], [], []])
    }

    func testStorageAndLog() throws {
        let files = FileManager.default, shared = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: shared) }
        for path in ["libraries/a.jar", "libraries/old.jar", "assets/objects/aa/1", "versions/26.3/ready", "swiat.txt"] {
            try files.createDirectory(at: shared.appending(path: path).deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("x".utf8).write(to: shared.appending(path: path))
        }
        XCTAssertEqual(Set(Storage.unneeded(["libraries/a.jar", "versions/26.3/ready"], in: shared).map(\.file.lastPathComponent)), ["old.jar", "1"])
        XCTAssertEqual(Bugs.clean("--accessToken eyJhbGc.abc-1.x_y, accessToken: abc -Dslashclient.bridgeKey=qwe ok"), "--accessToken [token], accessToken: [token] -Dslashclient.bridgeKey=[token] ok")
    }

    private func XCTAssertThrowsErrorAsync(_ work: @autoclosure () async throws -> Profile) async {
        do { _ = try await work(); XCTFail("no error") } catch {}
    }

    func testWorlds() throws {
        let files = FileManager.default, p = Profile(dir: .temporaryDirectory.appending(path: UUID().uuidString), version: "26.3", name: "Test")
        defer { try? files.removeItem(at: p.dir) }
        let world = p.dir.appending(path: "saves/Świat Zażółć"), region = world.appending(path: "region/r.0.0.mca")
        // bigger than the steps it is unpacked in, and hard to squeeze
        let big = Data((0..<1_500_000).map { UInt8(truncatingIfNeeded: ($0 &* 2_654_435_761) >> 13) })
        try files.createDirectory(at: region.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("stary".utf8).write(to: world.appending(path: "level.dat"))
        try big.write(to: region)
        try Data([1]).write(to: world.appending(path: "session.lock"))
        try Worlds.backup(p, world)
        let copy = try XCTUnwrap(Worlds.backups(p).first)
        XCTAssertEqual(copy.world, "Świat Zażółć")
        // the player goes on, and then wants the old one back
        try Data("nowy".utf8).write(to: world.appending(path: "level.dat"))
        XCTAssertEqual(try Worlds.restore(p, copy, instead: false), "Świat Zażółć (2)")
        XCTAssertEqual(try String(contentsOf: world.appending(path: "level.dat"), encoding: .utf8), "nowy")
        XCTAssertEqual(try Worlds.restore(p, copy, instead: true), "Świat Zażółć")
        XCTAssertEqual(try String(contentsOf: world.appending(path: "level.dat"), encoding: .utf8), "stary")
        XCTAssertEqual(try Data(contentsOf: region), big)
        XCTAssertFalse(files.fileExists(atPath: world.appending(path: "session.lock").path))
        XCTAssertEqual(try Set(Worlds.list(p).map { try String(contentsOf: $0.appending(path: "level.dat"), encoding: .utf8) + $0.lastPathComponent.suffix(3) }).count, 3)
        // a file that is damaged or no world leaves nothing behind
        var bad = try Data(contentsOf: copy.file)
        bad[bad.count / 2] ^= 0xFF
        let broken = p.dir.appending(path: "zly.zip")
        try bad.write(to: broken)
        XCTAssertThrowsError(try Worlds.add(p, broken))
        XCTAssertThrowsError(try Worlds.add(p, OurMod.trial()))
        XCTAssertEqual(Worlds.list(p).count, 3)
        XCTAssertFalse(files.fileExists(atPath: p.dir.appending(path: "world.part").path))
        XCTAssertEqual(try Worlds.add(p, Worlds.export(world)), "Świat Zażółć (3)")
    }

    func testGallery() throws {
        let p = Profile(dir: .temporaryDirectory.appending(path: UUID().uuidString), version: "26.3", name: "Test")
        defer { try? FileManager.default.removeItem(at: p.dir) }
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 320, height: 180)).image { UIColor.red.setFill(); $0.fill(CGRect(x: 0, y: 0, width: 320, height: 180)) }
        let jpeg = picture.jpegData(compressionQuality: 0.8)!
        func number(_ n: Int) -> Data { withUnsafeBytes(of: UInt32(n).littleEndian) { Data($0) } }
        func part(_ tag: String, _ data: Data) -> Data { Data(tag.utf8) + number(data.count) + data + Data(count: data.count & 1) }
        let head = part("LIST", Data("hdrl".utf8) + part("avih", number(50_000) + Data(count: 52)))
        let frames = part("LIST", Data("movi".utf8) + part("00dc", jpeg) + part("00dc", jpeg))
        for folder in ["clips", "screenshots"] { try FileManager.default.createDirectory(at: p.dir.appending(path: folder), withIntermediateDirectories: true) }
        // cut in the middle of a third frame, as when the game closes while saving
        try (part("RIFF", Data("AVI ".utf8) + head + frames) + Data("00dc".utf8)).write(to: p.dir.appending(path: "clips/a.avi"))
        try picture.pngData()!.write(to: p.dir.appending(path: "screenshots/b.png"))
        try Data([1]).write(to: p.dir.appending(path: "screenshots/c.txt"))
        let list = Gallery.list(p)
        XCTAssertEqual(Set(list.map(\.clip)), [true, false])
        for s in list { XCTAssertEqual(Gallery.picture(s, 100)?.size.width, 100) }
        let clip = try XCTUnwrap(Clip(p.dir.appending(path: "clips/a.avi")))
        XCTAssertEqual(clip.frames.count, 2)
        XCTAssertEqual(clip.time, 0.05, accuracy: 0.001)
    }

    func testFonts() {
        for name in ["Outfit-Medium", "Outfit-Bold", "FontAwesome7Free-Solid"] { XCTAssertEqual(UIFont(name: name, size: 12)?.fontName, name) }
        for name in ["grass", "logo", "logo_christmas", "logo_halloween", "logo_independence", "logo_newyear"] { XCTAssertNotNil(UIImage(named: name), name) }
        func look(_ day: String) -> String? { Season.of(ISO8601DateFormatter().date(from: day + "T12:00:00Z")!)?.logo }
        XCTAssertEqual(["2026-12-05", "2026-12-24", "2027-01-01", "2026-10-31", "2026-11-11"].map(look), [nil, "logo_christmas", "logo_newyear", "logo_halloween", "logo_independence"])
    }

    func testThemes() throws {
        XCTAssertEqual(Set(Themes.all.map(\.id)).count, 9)
        for hex: UInt32 in [0x8B5CF6, 0x10B981, 0xF59E0B, 0xFFFFFF, 0x3B82F6] { XCTAssertGreaterThanOrEqual(Shade(hex).readable.contrast, 4.5) }
        for text in ["#8b5cf6", "#10b981", "#000000", "#ffffff", "#808080", "#ff0001"] {
            let color = try XCTUnwrap(Shade(text)), (h, s, l) = color.hsl, b = color.hsb
            XCTAssertEqual([color.hex, Shade(h: h, s: s, l: l).hex, Shade(hue: b[0], saturation: b[1], brightness: b[2]).hex], [text, text, text])
        }
        XCTAssertNil(Shade("#12345") ?? Shade("3b82f6") ?? Shade("#3b82f6\n"))
        // a holiday's look covers the theme, one put on by hand covers that of the day, and the admin can take both away
        let eve = ISO8601DateFormatter().date(from: "2026-12-24T12:00:00Z")!
        func worn(_ picked: String, seasonal: Bool = true, on: Bool = true, picks: Bool = true) -> String { Themes.worn(eve, "light", Themes.accent, seasonal: seasonal, picked: picked, on: on, picks: picks).logo }
        XCTAssertEqual([worn(""), worn("halloween"), worn("halloween", picks: false), worn("halloween", on: false), worn("", seasonal: false)], ["logo_christmas", "logo_halloween", "logo_christmas", "logo", "logo"])
        XCTAssertTrue(Themes.of("light", "").paper.light)
        XCTAssertFalse(Themes.of("new one", "not a colour").paper.light)
    }

    func testPlayTime() {
        let kept = PlayTime.folder
        PlayTime.folder = .temporaryDirectory.appending(path: UUID().uuidString)
        defer { PlayTime.folder = kept }
        XCTAssertEqual(PlayTime.sums(), PlayTime.Sums())
        func ago(_ days: Double) -> Date { Date(timeIntervalSince1970: 1_800_000_000 - days * 86400) }
        for day in [1.0, 2, 4, 10] { PlayTime.add("Minecraft 26.3", 60_000, start: true, day: ago(day)) }
        PlayTime.add("Minecraft 26.3", 30_000, start: false, day: ago(1))
        XCTAssertEqual(PlayTime.sums(today: ago(0)), PlayTime.Sums(today: 0, week: 210_000, all: 270_000, streak: 2))
        PlayTime.add("Minecraft 26.4.1", 5_000, start: true, day: ago(0))
        XCTAssertEqual(PlayTime.sums(today: ago(0)), PlayTime.Sums(today: 5_000, week: 215_000, all: 275_000, streak: 3))
        XCTAssertEqual(PlayTime.byProfile().map(\.played.ms), [270_000, 5_000])
        XCTAssertEqual(PlayTime.byProfile().map(\.played.games), [4, 1])
        XCTAssertEqual([PlayTime.text(40_000), PlayTime.text(720_000), PlayTime.text(7_500_000)], ["40 s", "12 min", "2 h 05 min"])
    }

    // ---- touch buttons

    func testOwnButtons() throws {
        let look = ButtonLook.saved
        defer { UserDefaults.standard.removeObject(forKey: "buttons"); ButtonLook.saved = look }
        UserDefaults.standard.removeObject(forKey: "buttons")
        XCTAssertEqual(GameButton.rest(GameButton.saved).count, 19)
        let editor = ButtonEditor(), window = UIWindow(frame: CGRect(x: 0, y: 0, width: 874, height: 402))
        window.rootViewController = editor
        window.isHidden = false
        window.layoutIfNeeded()
        // "Jump" goes to the middle, and a new button lands where the finger was
        let jump = editor.buttons[0].centre(in: editor.view)
        editor.down(jump)
        editor.move(CGPoint(x: jump.x - 30, y: jump.y - 30))
        editor.move(CGPoint(x: 500, y: 250))
        editor.up(CGPoint(x: 500, y: 250))
        editor.add(59, "Zrzut", CGPoint(x: 300, y: 300))
        editor.remove(1)
        ButtonLook.saved = ButtonLook(shape: .rounded, style: .coloured, colour: .purple, opacity: 80)
        editor.set(1) { $0.size = 80 }
        try picture(window, "przyciski-edytor.png")
        // the game has them the same
        let game = Notes(), (touch, _) = controls(game), moved = GameButton.saved[0].centre(in: touch)
        XCTAssertEqual(GameButton.saved, editor.buttons)
        XCTAssertEqual(GameButton.rest(GameButton.saved).count, 19)
        touch.down(1, moved)
        XCTAssertEqual(game.take(), ["key 44 down"])
        touch.up(1, click: true)
        let shot = GameButton.saved.last!.centre(in: touch)
        _ = game.take()
        touch.down(1, shot)
        XCTAssertEqual(game.take(), ["key 59 down"])
        touch.up(1, click: true)
    }


    /// Writes down what the game would get.
    private final class Notes: GameInput {
        var world = true
        var field: (top: CGFloat, height: CGFloat)?
        var said: [String] = []
        func key(_ code: Int, _ down: Bool) { said.append("key \(code) \(down ? "down" : "up")") }
        func button(_ number: Int, _ down: Bool) { said.append("mouse \(number) \(down ? "down" : "up")") }
        func at(_ point: CGPoint) { said.append("at \(Int(point.x)) \(Int(point.y))") }
        func turn(_ dx: CGFloat, _ dy: CGFloat) { said.append("turn \(Int(dx)) \(Int(dy))") }
        func wheel(_ steps: Int) { said.append("wheel \(steps)") }
        func keyboard(_ show: Bool) { said.append("keyboard \(show)") }
        func take() -> [String] { defer { said = [] }; return said }
    }

    /// An iPhone 17 on its side, with the camera's room on both sides.
    private func controls(_ game: Notes, cursor: Bool = false) -> (TouchControls, UIWindow) {
        UserDefaults.standard.set(cursor, forKey: "touchpad")
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 874, height: 402)), host = UIViewController()
        window.rootViewController = host
        window.isHidden = false
        host.additionalSafeAreaInsets = UIEdgeInsets(top: 0, left: 62 - window.safeAreaInsets.left, bottom: 0, right: 62 - window.safeAreaInsets.right)
        host.view.backgroundColor = .systemTeal
        let controls = TouchControls(game: game) { 0 }
        controls.frame = CGRect(x: 0, y: 0, width: 874, height: 402)
        host.view.addSubview(controls)
        controls.watch()
        window.layoutIfNeeded()
        return (controls, window)
    }

    private func wait(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

    private func picture(_ view: UIView, _ name: String) throws {
        let image = UIGraphicsImageRenderer(bounds: view.bounds).image { view.layer.render(in: $0.cgContext) }
        try image.pngData()!.write(to: .documentsDirectory.appending(path: name))
    }

    func testButtonsInAWorld() throws {
        let game = Notes(), (touch, window) = controls(game)
        // the left side walks, and a second finger looks around at the same time
        touch.down(1, CGPoint(x: 200, y: 250))
        touch.move(1, CGPoint(x: 200, y: 200))
        touch.down(2, CGPoint(x: 500, y: 200))
        touch.move(2, CGPoint(x: 520, y: 200))
        XCTAssertEqual(game.take(), ["key 26 down", "turn 60 0"])
        // how hot the phone is, in its own corner
        touch.watch(.serious)
        XCTAssertTrue(touch.subviews.contains { !$0.isHidden && ($0 as? UILabel)?.text == ProcessInfo.ThermalState.serious.label.text })
        try picture(window, "przyciski-swiat.png")
        touch.up(1, click: true)
        touch.up(2, click: true)
        XCTAssertEqual(game.take(), ["key 26 up"])
        // a short tap uses
        touch.down(1, CGPoint(x: 500, y: 200))
        touch.up(1, click: true)
        wait(0.2)
        XCTAssertEqual(game.take(), ["mouse 3 down", "mouse 3 up"])
        // holding breaks
        touch.down(1, CGPoint(x: 500, y: 200))
        wait(0.5)
        XCTAssertEqual(game.take(), ["mouse 1 down"])
        touch.up(1, click: true)
        XCTAssertEqual(game.take(), ["mouse 1 up"])
        // the middle of the hotbar
        touch.down(1, CGPoint(x: 437, y: 390))
        touch.up(1, click: true)
        XCTAssertEqual(game.take(), ["key 34 down", "key 34 up"])
        // sneaking stays on, and a menu that opens lets go of it
        let sneak = CGPoint(x: 62 + 0.835 * 750, y: 0.86 * 402)
        touch.down(1, sneak)
        touch.up(1, click: true)
        XCTAssertEqual(game.take(), ["key 225 down"])
        game.world = false
        touch.watch()
        XCTAssertEqual(game.take(), ["key 225 up"])
    }

    func testCursorInMenus() throws {
        let game = Notes()
        game.world = false
        let (touch, window) = controls(game, cursor: true)
        defer { UserDefaults.standard.removeObject(forKey: "touchpad") }
        // a tap clicks where the arrow is, not where the finger is
        touch.down(1, CGPoint(x: 700, y: 300))
        touch.up(1, click: true)
        XCTAssertEqual(game.take(), ["at 437 201", "mouse 1 down", "mouse 1 up"])
        // a swipe moves the arrow and does not click
        touch.down(1, CGPoint(x: 700, y: 300))
        touch.move(1, CGPoint(x: 680, y: 300))
        touch.up(1, click: true)
        let moved = game.take()
        XCTAssertEqual(moved.count, 1)
        XCTAssertNotEqual(moved, ["at 437 201"])
        try picture(touch, "przyciski-kursor.png")
        // a tap with a second finger is the right button, once
        touch.down(1, CGPoint(x: 600, y: 300))
        touch.down(2, CGPoint(x: 700, y: 300))
        touch.up(2, click: true)
        touch.up(1, click: true)
        XCTAssertEqual(Array(game.take().dropFirst()), ["mouse 3 down", "mouse 3 up"])
        // two fingers scroll
        touch.down(1, CGPoint(x: 600, y: 200))
        touch.down(2, CGPoint(x: 700, y: 200))
        touch.move(1, CGPoint(x: 600, y: 246))
        touch.up(1, click: true)
        touch.up(2, click: true)
        XCTAssertEqual(game.take(), ["wheel 2"])
        // holding drags
        touch.down(1, CGPoint(x: 600, y: 200))
        wait(0.5)
        XCTAssertEqual(game.take().last, "mouse 1 down")
        touch.up(1, click: true)
        XCTAssertEqual(game.take(), ["mouse 1 up"])
        // the button on the right edge goes back to tapping
        touch.down(1, CGPoint(x: 848, y: 115))
        touch.up(1, click: true)
        touch.down(1, CGPoint(x: 400, y: 100))
        touch.up(1, click: true)
        XCTAssertEqual(game.take(), ["at 400 100", "at 400 100", "mouse 1 down", "mouse 1 up"])
    }

    /// The real SDL and its window, without the game: what the buttons ask and send must reach it.
    func testButtonsReachSDL() throws {
        let sdl = try XCTUnwrap(dlopen(Bundle.main.bundleURL.appending(path: "natives/libSDL3.dylib").path, RTLD_NOW | RTLD_GLOBAL), String(cString: dlerror()))
        func function<T>(_ name: String, _ type: T.Type) throws -> T { unsafeBitCast(try XCTUnwrap(dlsym(sdl, name), name), to: type) }
        let problem = try function("SDL_GetError", (@convention(c) () -> UnsafePointer<CChar>).self)
        try function("SDL_SetMainReady", (@convention(c) () -> Void).self)()
        XCTAssertTrue(try function("SDL_Init", (@convention(c) (UInt32) -> Bool).self)(0x20), String(cString: problem()))
        let window = try XCTUnwrap(try function("SDL_CreateWindow", (@convention(c) (UnsafePointer<CChar>, Int32, Int32, UInt64) -> OpaquePointer?).self)("t", 874, 402, 0), String(cString: problem()))
        let hold = try function("SDL_SetWindowRelativeMouseMode", (@convention(c) (OpaquePointer, Bool) -> Bool).self)
        let keys = try function("SDL_GetKeyboardState", (@convention(c) (UnsafeMutablePointer<Int32>?) -> UnsafePointer<Bool>).self)(nil)
        let mouse = try function("SDL_GetMouseState", (@convention(c) (UnsafeMutablePointer<Float>?, UnsafeMutablePointer<Float>?) -> UInt32).self)
        let moved = try function("SDL_GetRelativeMouseState", (@convention(c) (UnsafeMutablePointer<Float>?, UnsafeMutablePointer<Float>?) -> UInt32).self)
        input_open(sdl)
        XCTAssertFalse(input_world())
        input_move(100, 50, false)
        var x: Float = 0, y: Float = 0
        _ = mouse(&x, &y)
        XCTAssertEqual([x, y], [100, 50])
        XCTAssertTrue(hold(window, true), String(cString: problem()))
        XCTAssertTrue(input_world())
        _ = moved(&x, &y)
        input_move(30, -9, true)
        input_button(1, true)
        XCTAssertEqual(moved(&x, &y), 1)
        XCTAssertEqual([x, y], [30, -9])
        input_button(1, false)
        XCTAssertEqual(mouse(nil, nil), 0)
        input_key(Int32(Key.w), true)
        XCTAssertTrue(keys[Key.w])
        input_key(Int32(Key.w), false)
        XCTAssertFalse(keys[Key.w])
        XCTAssertTrue(hold(window, false))
        XCTAssertFalse(input_world())
        // a text field: none, then one that waits, and no keyboard before the buttons ask for it
        var top: Int32 = 0, height: Int32 = 0
        XCTAssertFalse(input_field(&top, &height))
        XCTAssertTrue(try function("SDL_StartTextInput", (@convention(c) (OpaquePointer) -> Bool).self)(window))
        XCTAssertTrue(input_field(&top, &height))
        let controller = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).compactMap(\.rootViewController).first { NSStringFromClass(type(of: $0)) == "SDL_uikitviewcontroller" })
        XCTAssertTrue(controller.prefersStatusBarHidden)
        let field = try XCTUnwrap(controller.view.subviews.first { $0 is UITextField })
        XCTAssertFalse(field.isFirstResponder)
        input_keyboard(true)
        XCTAssertTrue(field.isFirstResponder)
        input_keyboard(false)
        XCTAssertFalse(field.isFirstResponder)
        // while the player is out of the app, the game waits where it asks for events
        try function("SDL_SetiOSEventPump", (@convention(c) (Bool) -> Void).self)(true)
        let pump = try function("SDL_PumpEvents", (@convention(c) () -> Void).self), left = Date()
        input_away(true)
        Timer.scheduledTimer(withTimeInterval: 0.4, repeats: false) { _ in input_away(false) }
        pump()
        XCTAssertGreaterThan(Date().timeIntervalSince(left), 0.35)
        try function("SDL_DestroyWindow", (@convention(c) (OpaquePointer) -> Void).self)(window)
        try function("SDL_Quit", (@convention(c) () -> Void).self)()
    }

    func testMorePanel() throws {
        let game = Notes(), (touch, window) = controls(game)
        touch.down(1, CGPoint(x: 62 + 0.945 * 750, y: 0.27 * 402))
        touch.up(1, click: true)
        window.layoutIfNeeded()
        try picture(window, "przyciski-wiecej.png")
        // the first cell: advancements
        touch.down(1, CGPoint(x: 70 + 62, y: 201 - 88 + 22))
        touch.up(1, click: true)
        // longer than the key is held, also on a busy computer
        wait(1.5)
        XCTAssertEqual(game.take(), ["key 15 down", "key 15 up"])
    }

    func testButtonsInMenus() throws {
        let game = Notes()
        game.world = false
        let (touch, window) = controls(game)
        try picture(window, "przyciski-menu.png")
        touch.down(1, CGPoint(x: 400, y: 100))
        touch.up(1, click: true)
        XCTAssertEqual(game.take(), ["at 400 100", "at 400 100", "mouse 1 down", "mouse 1 up"])
        // a swipe scrolls and does not click
        touch.down(1, CGPoint(x: 400, y: 100))
        touch.move(1, CGPoint(x: 400, y: 146))
        touch.up(1, click: true)
        XCTAssertEqual(game.take(), ["at 400 100", "wheel 2"])
        // the keyboard comes only for a tap in the field, and goes with it
        game.field = (300, 20)
        touch.down(1, CGPoint(x: 400, y: 310))
        touch.up(1, click: true)
        wait(0.3)
        XCTAssertEqual(game.take().last, "keyboard true")
        game.field = nil
        touch.watch()
        XCTAssertEqual(game.take(), ["keyboard false"])
        // Esc, the first of the keys on the edge
        touch.down(1, CGPoint(x: 26, y: 35))
        touch.up(1, click: true)
        XCTAssertEqual(game.take(), ["key 41 down", "key 41 up"])
    }
}
