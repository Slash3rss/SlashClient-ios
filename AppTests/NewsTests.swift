import SwiftUI
import XCTest
@testable import SlashClient

/// The skin editor, textures of a pack, what a copy on the account leaves out, the download limit, payments and offline skins.
@MainActor
final class NewsTests: XCTestCase {
    private let red = SkinPaint.dot("#ff0000"), blue = SkinPaint.dot("#0000ff")

    func testDrawingASkin() throws {
        func covered(_ p: SkinPaint, _ inside: Bool? = nil) -> [Int] {
            p.sides.filter { inside == nil || $0.outer != inside }.flatMap { s in (0..<(s.w * s.h)).map { (s.y + $0 / s.w) * 64 + s.x + $0 % s.w } }
        }
        var p = SkinPaint(nil)
        XCTAssertEqual(covered(p).count, 3264)
        XCTAssertEqual(Set(covered(p)).count, 3264, "sides do not overlap")
        XCTAssertEqual(p.pixels.filter { $0 != 0 }.count, 1632)
        p.slim = true
        XCTAssertEqual(Set(covered(p)).count, 3136)
        p.slim = false
        XCTAssertFalse(p.changed)

        // a line leaves no holes, and fill stays on the face
        p.begin()
        p.line(8, 8, 15, 8, red)
        XCTAssertEqual((8..<16).filter { p.pixels[8 * 64 + $0] == red }.count, 8)
        p.begin()
        p.fill(8, 9, blue)
        XCTAssertEqual(p.pixels.filter { $0 == blue }.count, 56)
        XCTAssertEqual([p.colour(8, 8), p.colour(8, 9), p.colour(63, 0)], ["#ff0000", "#0000ff", nil])
        p.back()
        XCTAssertFalse(p.pixels.contains(blue))
        p.again()
        XCTAssertTrue(p.pixels.contains(blue))
        p.back()
        p.back()
        XCTAssertFalse(p.changed)
        XCTAssertFalse(p.canUndo)

        // clothes only: the body stays, and so does what is on no side
        p.layer = .outer
        p.begin()
        p.line(8, 8, 8, 8, red)
        p.line(24, 0, 24, 0, red)
        XCTAssertFalse(p.changed)
        p.line(40, 8, 40, 8, red)
        XCTAssertTrue(p.changed)
        p.drop()
        XCTAssertFalse(p.changed)

        // a saved skin opens the same
        p.line(40, 8, 47, 15, red)
        p.slim = true
        let skin = try p.skin(), again = SkinPaint(skin)
        XCTAssertTrue(skin.slim)
        XCTAssertLessThan(skin.png.count, Skin.most)
        XCTAssertEqual(again.pixels, p.pixels)
        XCTAssertFalse(again.changed)
    }

    func testTexturesOfAPack() throws {
        func zip(_ files: [String: String]) throws -> Zip {
            let file = URL.temporaryDirectory.appending(path: UUID().uuidString), out = try ZipWriter(file)
            for (name, text) in files { try out.put(name, Data(text.utf8)) }
            try out.close()
            defer { try? FileManager.default.removeItem(at: file) }
            return try XCTUnwrap(Zip(file))
        }
        let t = "assets/minecraft/textures/"
        let game = try zip([t + "block/stone.png": "s", t + "block/dirt.png": "d", t + "block/oak_planks.png": "o", t + "item/apple.png": "a", t + "block/andesite.png": "n"])
        let pack = try zip([
            "Pack/pack.mcmeta": "{}", "Pack/" + t + "blocks/planks_oak.png": "old", "Pack/" + t + "block/oak_planks.png": "new", "Pack/" + t + "block/dirt.png": "d", "Pack/" + t + "item/apple.png": "x",
            "Pack/" + t + "block/andesite.png": "y", "Pack/" + t + "block/unknown.png": "z", "Pack/" + t + "gui/widgets.png": "g", "Pack/assets/minecraft/sounds/a.ogg": "o",
        ])
        let got = Textures.compare(pack, game)
        // the same picture is no change, and the well-known go first
        XCTAssertEqual(got.all.map(\.name), ["block/oak_planks", "item/apple", "block/andesite"])
        XCTAssertEqual(got.all.first?.pack, Data("new".utf8))
        XCTAssertEqual([got.blocks, got.items], [3, 1])
        XCTAssertEqual(got.other, ["gui", "sounds"])
    }

    func testWhatACopyLeavesOut() async throws {
        let files = FileManager.default, p = Profile(dir: .temporaryDirectory.appending(path: UUID().uuidString), version: "26.3", name: "Mój")
        defer { try? files.removeItem(at: p.dir) }
        for (path, text) in ["mods/a.jar": "a", "mods/b.jar": "b", "mods/off.jar.disabled": "c", "config/x/y.json": "{}", "config/z.json": "{}", "options.txt": "fov:1", "saves/World/level.dat": "w"] {
            let file = p.dir.appending(path: path)
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        XCTAssertTrue(Modpacks.left("config/x/y.json", ["config/x"]))
        XCTAssertFalse(Modpacks.left("config/xy.json", ["config/x"]))
        let choices = Modpacks.choices(p)
        XCTAssertEqual(choices.map(\.folder), ["mods", "config", ""])
        XCTAssertEqual(choices.first?.files.map(\.path), ["mods/a.jar", "mods/b.jar"])

        let pack = try await Modpacks.save(p, worlds: false, without: ["mods/a.jar", "config/x"], cloud: true)
        defer { try? files.removeItem(at: pack.deletingLastPathComponent()) }
        let zip = try XCTUnwrap(Zip(pack))
        XCTAssertEqual(Set(zip.names.filter { $0.hasPrefix("overrides/") }), ["overrides/mods/b.jar", "overrides/config/z.json", "overrides/options.txt"])
        XCTAssertEqual(zip.read("slashclient.profile.json").map(Json.of)?["cloudSkip"] as? [String], ["config/x", "mods/a.jar"])

        // one from an older launcher
        XCTAssertEqual(try JSONDecoder().decode(CloudLink.self, from: Data(#"{"id":"a","revision":3}"#.utf8)), CloudLink(id: "a", revision: 3))
        var link = CloudLink(id: "a", revision: 1, auto: true, skip: ["config"], sent: .now.addingTimeInterval(5))
        try link.save(p)
        XCTAssertEqual(CloudLink.of(p)?.skip, ["config"])
        XCTAssertFalse(CloudAuto.news(p, link))
        link.sent = .now.addingTimeInterval(-60)
        XCTAssertTrue(CloudAuto.news(p, link))
        // changed only in what stays home, and in worlds
        link.sent = .now.addingTimeInterval(5)
        for path in ["config/z.json", "saves/World/level.dat"] { try files.setAttributes([.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: p.dir.appending(path: path).path) }
        XCTAssertFalse(CloudAuto.news(p, link))
        try files.setAttributes([.modificationDate: Date.now.addingTimeInterval(60)], ofItemAtPath: p.dir.appending(path: "mods/b.jar").path)
        XCTAssertTrue(CloudAuto.news(p, link))
    }

    func testDownloadLimit() async throws {
        var meter = Limit.Meter(), now = 100.0
        XCTAssertEqual(meter.wait(1 << 20, at: now, rate: 0), 0)
        for _ in 0..<160 { now += meter.wait(64 << 10, at: now, rate: 1_048_576) }
        XCTAssertEqual(now - 100, 9.75, accuracy: 0.01)

        // the slow way gives the same file, and takes as long as it should
        let was = UserDefaults.standard.double(forKey: Limit.key)
        UserDefaults.standard.set(0.5, forKey: Limit.key)
        defer { UserDefaults.standard.set(was, forKey: Limit.key) }
        let plan: Plan = try await Core.shared.call("plan", "26.3")
        let one = try XCTUnwrap(plan.files.first { (1_000_000...3_000_000).contains($0.size ?? 0) }), size = Double(one.size ?? 0)
        let began = Date.now, file = try await Install.fetch(one.url, one.sha1)
        try FileManager.default.removeItem(at: file)
        XCTAssertGreaterThan(-began.timeIntervalSinceNow, size / 524_288 - 0.5)
        let task = Task { try await Install.fetch(one.url, one.sha1) }
        try await Task.sleep(for: .milliseconds(500))
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("a cancelled download went on")
        } catch {}
    }

    func testPaymentsInWords() {
        let one = Payment(["id": "p", "at": 0, "amount": 1999, "currency": "pln", "tierName": "VIP", "tierNameEn": "VIP", "kind": "one_time", "days": 30, "provider": "stripe", "method": "blik", "status": "partially_refunded", "refundedAmount": 500,
                           "receipt": "x", "refund": ["status": "rejected", "answer": "Nie"] as Json, "period": ["from": 0, "to": NSNull()] as Json] as Json)
        XCTAssertTrue(one.amount.contains("19") && one.amount.contains("99"), one.amount)
        XCTAssertTrue(one.what.hasPrefix("VIP · ") && one.what.contains("30"), one.what)
        XCTAssertEqual(one.how, "Stripe · BLIK")
        XCTAssertTrue(one.status.contains("5"), one.status)
        XCTAssertTrue(one.refund.hasSuffix(": Nie"), one.refund)
        XCTAssertTrue(one.receipt)
        XCTAssertFalse(one.refundable)
        let same = Payment(["provider": "paypal", "method": "paypal", "status": "refunded", "refund": ["status": "refunded"] as Json] as Json)
        XCTAssertEqual([same.how, same.refund, same.period], ["PayPal", "", ""])
    }

    func testOfflineSkins() throws {
        let usual = OfflineSkins.file
        OfflineSkins.file = .temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: OfflineSkins.file); OfflineSkins.file = usual }
        XCTAssertEqual(OfflineSkins.known(), [])
        try Data(#"{"skins":[{"name":"Ala","hash":"0123456789abcdef","slim":true},{"name":"Ola","hash":"../etc -Dx"}]}"#.utf8).write(to: OfflineSkins.file)
        XCTAssertEqual(OfflineSkins.known().map(\.name), ["Ala"])
        XCTAssertEqual(OfflineSkins.of(OfflineSkins.known(), "ALA")?.slim, true)
        XCTAssertEqual(OfflineSkins.java(nil), [])
    }

    /// The screens the pictures of the pages do not reach, drawn in a window as on a phone and kept with the other pictures.
    func testNewScreensAreDrawn() async throws {
        let app = Launcher.shared, scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        func shot(_ name: String, _ view: some View, wait: Double, upright: Bool = false) async throws {
            let window = UIWindow(windowScene: scene)
            if upright { window.frame = CGRect(x: 0, y: 0, width: 402, height: 874) }
            window.rootViewController = UIHostingController(rootView: view.environment(app))
            window.makeKeyAndVisible()
            defer { window.isHidden = true }
            try await Task.sleep(for: .seconds(wait))
            let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in window.drawHierarchy(in: window.bounds, afterScreenUpdates: true) }
            try XCTUnwrap(picture.pngData()).write(to: .documentsDirectory.appending(path: "nowe-\(name).png"))
        }
        let notch = try await Skins.current("069a79f4-44e9-4726-a5be-fca90e38aaf5"), p = app.profile
        try await shot("edytor", SkinEditor(from: notch, name: "Notch") { _, _ in }, wait: 2)
        try await shot("edytor-pion", SkinEditor(from: notch, name: "Notch") { _, _ in }, wait: 2, upright: true)
        let found: [Found] = try await Core.shared.call("search", "faithful 32x", Kind.packs.rawValue, "26.3", "0")
        let pack = try XCTUnwrap(found.first)
        XCTAssertFalse(pack.author.isEmpty)
        try await shot("opis", Details(found: pack, kind: .packs, profile: p, added: false, add: {}, versions: {}), wait: 8)
        // the game is here from the tests before
        let textures = try await Textures.preview(pack.project, "26.3")
        XCTAssertEqual(textures.all.count, 24)
        XCTAssertEqual(textures.all.first?.name, "block/grass_block_side")
        try await shot("pomijane", LeaveOut(profile: p) {}, wait: 2)
        try await shot("platnosci", Payments(), wait: 2)
    }
}
