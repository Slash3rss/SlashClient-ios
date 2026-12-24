import SwiftUI

/// How smoothly the phone draws the game. Our mod measures, the same way as on a PC, and leaves its results in the profile;
/// here they are only started, shown and shared.
struct Benchmark: Identifiable {
    let raw: Json, profile: String, mods: Set<String>
    var id: String { "\(profile) \(raw.int("at"))" }
    var full: Bool { raw.has("scene") }
    var fps: Json { raw.object("fps") ?? [:] }
    var settings: Json { raw.object("settings") ?? [:] }
    var scenes: [Json] { raw["scenes"] as? [Json] ?? [] }
    /// The processor is a part of one, the graphics chip already is in percent; 0 is a phone that does not say.
    var cpu: Int { Self.whole(raw, "cpu", 100) }
    var gpu: Int { Self.whole(raw, "gpu") }

    static func whole(_ j: Json, _ key: String, _ times: Double = 1) -> Int { Int((((j[key] as? NSNumber)?.doubleValue ?? 0) * times).rounded()) }

    /// What the mod needs to run the test by itself and close the game; for the scene it makes a world of its own.
    static func java(scene: Bool) -> [String] { ["-Dslashclient.benchmark=true", "-Dslashclient.benchmark.quit=true"] + (scene ? ["-Dslashclient.benchmark.scene=true"] : []) }

    /// Of every profile, the newest first.
    static func all() -> [Benchmark] {
        Profiles.visible().flatMap { p in
            let list = ["config/slashclient-benchmarks.json", QuickTest.results].flatMap { file in
                (try? JSONSerialization.jsonObject(with: (try? Data(contentsOf: p.dir.appending(path: file))) ?? Data())) as? [Json] ?? []
            }
            guard !list.isEmpty else { return [Benchmark]() }
            let mods = Set(Mods.list(p, .mods).filter(\.on).map(\.mod))
            return list.filter { $0.has("fps") }.map { Benchmark(raw: $0, profile: p.name, mods: mods) }
        }
        .sorted { $0.raw.int("at") > $1.raw.int("at") }
    }

    var quick: Bool { raw.yes("quick") }
    var kind: String { quick ? t("Szybki test", "Quick test") : full ? t("Pełny benchmark", "Full benchmark") : t("Własny świat", "Own world") + ": " + raw.text("world") }
    var average: Int { Self.whole(fps, "avg") }
    var low: Int { Self.whole(fps, "low1") }
    var numbers: String { "1% low: \(low) FPS · 0.1% low: \(Self.whole(fps, "low01")) FPS" + (quick ? "" : " · " + t("przycięcia: \(raw.int("stutters"))", "stutters: \(raw.int("stutters"))")) }
    var conditions: String {
        "Minecraft \(raw.text("version")) · \(settings.int("width"))×\(settings.int("height")) · " + t("mody: \(settings.int("mods")) · zasięg \(settings.int("renderDistance"))", "mods: \(settings.int("mods")) · distance \(settings.int("renderDistance"))")
    }

    static func scene(_ id: String) -> String {
        switch id {
        case "forest": t("Las", "Forest")
        case "panorama": t("Panorama", "Wide view")
        case "village": t("Wioska", "Village")
        case "water": t("Woda", "Water")
        case "entities": t("Stworzenia", "Creatures")
        case "particles": t("Cząsteczki", "Particles")
        case "night": t("Noc", "Night")
        default: id
        }
    }

    /// Against the one before it of the same test in the same profile; `all` are newest first.
    func change(_ all: [Benchmark]) -> String {
        let old = all.first { $0.raw.int("at") < raw.int("at") && $0.profile == profile && $0.kind == kind }
        guard let old, old.average > 0 else { return "" }
        return String(format: " (%+d%%)", Int((Double(average - old.average) * 100 / Double(old.average)).rounded()))
    }

    /// What would help: the PC launcher's advice (benchTips.ts).
    var tips: [String] {
        var tips: [String] = []
        if Double(low) < Double(average) * 0.45 || Double(raw.int("stutters")) > Double(raw.int("frames")) * 0.02 {
            tips.append(t("Gra często się przycina: 1% low (\(low) FPS) jest dużo niżej niż średnia.", "The game stutters often: the 1% low (\(low) FPS) is far below the average."))
        }
        let distance = settings.int("renderDistance")
        if gpu >= 90 {
            tips.append(t("Układ graficzny pracuje na \(gpu)%: to on ogranicza FPS. Zmniejsz zasięg renderowania.", "The graphics chip works at \(gpu)%: it limits the FPS. Lower the render distance."))
        } else if (1..<55).contains(gpu), average < 55 {
            tips.append(t("Układ graficzny czeka (\(gpu)%): ogranicza procesor. Pomoże mniejszy zasięg symulacji.", "The graphics chip waits (\(gpu)%): the processor limits the FPS. A shorter simulation distance helps."))
        } else if average < 60, distance > 8 {
            tips.append(t("Zasięg renderowania \(distance) przy niskim FPS: spróbuj 6–8.", "Render distance \(distance) at low FPS: try 6–8."))
        }
        let missing = [("sodium", "Sodium"), ("lithium", "Lithium"), ("ferritecore", "FerriteCore"), ("entityculling", "Entity Culling")].filter { !mods.contains($0.0) }.map(\.1)
        if !missing.isEmpty { tips.append(t("Brakuje modów, które zwykle dają najwięcej FPS: ", "Mods that usually give the most FPS are missing: ") + missing.joined(separator: ", ") + ".") }
        return tips.isEmpty ? [t("Wygląda dobrze: równe klatki i nic wyraźnie nie hamuje gry.", "Looks good: steady frames and nothing clearly holds the game back.")] : tips
    }

    var text: String {
        ["SlashClient Benchmark · \(full || quick ? kind : t("Własny świat", "Own world")) · \(Bugs.model)", "\(average) FPS · \(numbers)", scenes.map { "\(Self.scene($0.text("id"))) \(Self.whole($0, "avg"))" }.joined(separator: " · "), conditions]
            .filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// What the server keeps for a link, as the PC launcher sends it (benchShare.ts): never the player, the profile or the world's name.
    var payload: Json {
        let hardware = raw.object("hardware") ?? [:], memory = Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824
        var device: Json = ["os": "iOS \(UIDevice.current.systemVersion), \(Bugs.model)", "threads": ProcessInfo.processInfo.processorCount, "ramGb": Int(memory.rounded(.up))]
        for k in ["cpu", "gpu"] where !hardware.text(k).isEmpty { device[k] = hardware.text(k) }
        if !hardware.text("java").isEmpty { device["java"] = hardware.text("java").replacingOccurrences(of: #"^(\d+(?:\.\d+)*)[^ ]*"#, with: "$1", options: .regularExpression) }
        var j: Json = [
            "kind": full ? "scene" : "world", "version": raw.text("version"), "at": raw.int("at"), "frames": raw.int("frames"), "stutters": raw.int("stutters"),
            "fps": ["avg": average, "low1": low, "low01": Self.whole(fps, "low01")] as Json,
            "scenes": scenes.map { ["id": $0.text("id"), "avg": $0["avg"] ?? 0, "low1": $0["low1"] ?? 0] as Json },
            "device": device,
        ]
        j["settings"] = ["renderDistance": settings.int("renderDistance"), "width": settings.int("width"), "height": settings.int("height"), "vsync": false, "fullscreen": true, "mods": settings.int("mods"), "memoryMb": settings.int("memoryMb")] as Json
        if cpu > 0 { j["cpuUse"] = cpu }
        if gpu > 0 { j["gpuUse"] = gpu }
        return j
    }
}

struct BenchmarkPage: View {
    @Environment(Launcher.self) private var app
    @State private var results: [Benchmark] = []
    @State private var links: [String: URL] = [:]
    @State private var worlds: [String] = []

    var body: some View {
        Page(title: "Benchmark") {
            Card {
                Heading(sign: Sign.benchmark, title: t("Sprawdź, ile FPS wyciąga telefon", "See how many FPS the phone reaches"))
                Note(t("Taki sam jak na komputerze: kamera przelatuje przez las, wioskę, wodę, noc i inne sceny, a każda ma swój wynik. Pierwszy raz trwa dłużej, bo gra tworzy świat. Nie dotykaj ekranu. Na koniec aplikacja się zamknie; otwórz ją, żeby zobaczyć wynik.", "The same as on a computer: the camera flies through a forest, a village, water, the night and other scenes, and each has its own result. The first time takes longer, because the game makes the world. Do not touch the screen. At the end the app closes; open it to see the result."))
                Note(t("Limit FPS wyłącza się tylko na czas testu, ale więcej, niż pokazuje ekran telefonu, nie będzie.", "The FPS limit is off only for the test, but there will be no more than the phone's screen shows."))
                Text(t("Profil: \(app.profile.name)", "Profile: \(app.profile.name)")).font(.outfit(15, bold: true))
                // the test is a part of our mod
                let able = Install(profile: app.profile).withHud
                if !able { Note(t("Ten profil jest bez moda SlashClient, a to on robi test. Wybierz inny profil.", "This profile is without the SlashClient mod, which does the test. Choose another profile."), .gold) }
                Primary(t("Pełny benchmark", "Full benchmark")) { app.benchmark(nil) }.disabled(!able)
                if QuickTest.plays(app.profile.version) { Item(sign: Sign.fps, title: t("Szybki test", "Quick test"), note: t("Minuta w jednym miejscu, kamera się obraca. Działa też bez naszego moda.", "A minute in one place, the camera turns. Works without our mod too.")) { app.quickTest() } }
                if able, !worlds.isEmpty {
                    Menu {
                        ForEach(worlds, id: \.self) { w in Button(w) { app.benchmark(w) } }
                    } label: { Text(t("Własny świat (pół minuty)", "Own world (half a minute)")).font(.outfit(14, bold: true)).frame(minHeight: 44).contentShape(.rect) }
                }
            }
            .disabled(app.starting || app.progress != nil)
            ForEach(results) { r in card(r, newest: r.id == results.first?.id) }
        }
        .onAppear {
            results = Benchmark.all()
            worlds = Worlds.list(app.profile).map(\.lastPathComponent).filter { $0 != QuickTest.world }
        }
    }

    private func card(_ r: Benchmark, newest: Bool) -> some View {
        Card {
            Text(r.kind).font(.outfit(13)).foregroundStyle(Color.muted)
            Text("\(r.average) FPS" + r.change(results)).font(.outfit(26, bold: true)).foregroundStyle(app.look.light)
            Text(r.numbers).font(.outfit(14, bold: true))
            let most = r.scenes.map { Benchmark.whole($0, "avg") }.max() ?? 0
            ForEach(r.scenes.indices, id: \.self) { i in part(r.scenes[i], most) }
            if newest, !r.quick { ForEach(r.tips, id: \.self) { Note("• " + $0, .ink) } }
            if r.cpu > 0 || r.gpu > 0 { Note(t("Obciążenie: ", "Load: ") + [r.cpu > 0 ? "CPU \(r.cpu)%" : "", r.gpu > 0 ? "GPU \(r.gpu)%" : ""].filter { !$0.isEmpty }.joined(separator: " · ")) }
            Note(r.conditions)
            Note("\(r.profile) · " + Date(timeIntervalSince1970: Double(r.raw.int("at")) / 1000).formatted(date: .abbreviated, time: .shortened))
            HStack(spacing: 16) {
                ShareLink(item: r.text) { Label { Text(t("Wyślij tekst", "Send as text")) } icon: { Icon(sign: Sign.share, color: .ink) } }.frame(minHeight: 44)
                if let link = links[r.id] {
                    ShareLink(item: link) { Text(t("Wyślij link", "Send the link")) }.frame(minHeight: 44)
                } else if !r.quick {
                    // the page has the result and the phone's model, never the nick
                    Small(t("Zrób link", "Make a link")) { app.talk { links[r.id] = try await Social.shared.shareBenchmark(r.payload) } }
                }
            }
            .font(.outfit(14, bold: true))
        }
    }

    private func part(_ s: Json, _ most: Int) -> some View {
        VStack(spacing: 4) {
            HStack {
                Text(Benchmark.scene(s.text("id")))
                Spacer()
                Text("\(Benchmark.whole(s, "avg")) FPS · 1% low \(Benchmark.whole(s, "low1"))").foregroundStyle(Color.muted)
            }
            .font(.outfit(13))
            if most > 0 { ProgressView(value: Double(Benchmark.whole(s, "avg")), total: Double(most)).tint(app.look.accent) }
        }
        .accessibilityElement(children: .combine)
    }
}
