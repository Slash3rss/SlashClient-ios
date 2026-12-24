import Foundation

/// What one game was; the numbers in `stats` are from our mod.
struct Session: Codable, Identifiable, Equatable {
    struct Place: Codable, Equatable { let name: String; var ms: Int }

    let start: Int, profile: String, name: String, about: String
    var end: Int, ms = 0, shots = 0, clips = 0
    /// Servers and worlds with the time in each, 0 when it is not known; the longest first.
    var places: [Place] = []
    var stats: [String: Double] = [:]
    var id: Int { start }

    var day: String { Date(timeIntervalSince1970: Double(start) / 1000).formatted(date: .numeric, time: .shortened) }

    /// Only what happened: a quiet game has few lines.
    var lines: [String] {
        func n(_ key: String) -> Double { stats[key] ?? 0 }
        func whole(_ key: String) -> String { "\(Int(n(key)))" }
        func hearts(_ key: String) -> String { String(format: "%.1f ❤", n(key) / 2) }
        var out: [String] = []
        if n("players") + n("mobs") > 0 { out.append(t("Zabójstwa: gracze \(whole("players")), moby \(whole("mobs"))", "Kills: players \(whole("players")), mobs \(whole("mobs"))")) }
        if n("deaths") > 0 { out.append(t("Śmierci: ", "Deaths: ") + whole("deaths")) }
        if n("dealt") + n("taken") > 0 { out.append(t("Obrażenia: zadane \(hearts("dealt")), otrzymane \(hearts("taken"))", "Damage: dealt \(hearts("dealt")), taken \(hearts("taken"))")) }
        if n("mined") + n("placed") > 0 { out.append(t("Bloki: wykopane \(whole("mined")), postawione \(whole("placed"))", "Blocks: mined \(whole("mined")), placed \(whole("placed"))")) }
        if n("distance") >= 1 { out.append(t("Dystans: ", "Distance: ") + (n("distance") >= 1000 ? String(format: "%.1f km", n("distance") / 1000) : whole("distance") + " m")) }
        if n("messages") > 0 { out.append(t("Wiadomości: ", "Messages: ") + whole("messages")) }
        if n("frames") >= 100, n("avg") > 0 { out.append(t("Średnie FPS: \(whole("avg")) (najwolniejszy 1%: \(whole("low1")))", "Average FPS: \(whole("avg")) (slowest 1%: \(whole("low1")))")) }
        if shots > 0 { out.append(t("Zrzuty ekranu: ", "Screenshots: ") + "\(shots)") }
        if clips > 0 { out.append(t("Klipy: ", "Clips: ") + "\(clips)") }
        return out
    }

    var text: String {
        ([day + " · " + PlayTime.text(ms)] + places.map { $0.name + ($0.ms > 0 ? " · " + PlayTime.text($0.ms) : "") } + (lines.isEmpty ? [] : [""] + lines)).joined(separator: "\n")
    }
}

/// Summaries of games, as sessionSummary.ts of the launcher for a PC makes them. The game keeps a note while it runs, for iOS can
/// end it at any moment; the launcher makes the summary of it when it opens again.
enum Sessions {
    /// Shorter ones are a quick look or a crash at the start.
    private static let shortest = 30_000, most = 100
    nonisolated(unsafe) static var folder = URL.applicationSupportDirectory
    private static var note: URL { folder.appending(path: "session.json") }
    private static var kept: URL { folder.appending(path: "sessions.json") }

    static var shown: Bool {
        get { UserDefaults.standard.object(forKey: "summary") == nil || UserDefaults.standard.bool(forKey: "summary") }
        set { UserDefaults.standard.set(newValue, forKey: "summary") }
    }

    private static func read<T: Decodable>(_ file: URL) -> T? { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private static func millis(_ d: Date) -> Int { Int(d.timeIntervalSince1970 * 1000) }

    /// Without a profile for a benchmark, which is not a game.
    static func begin(_ p: Profile?, _ now: Date = .now) {
        try? FileManager.default.removeItem(at: note)
        guard let p else { return }
        try? JSONEncoder().encode(Session(start: millis(now), profile: p.key, name: p.name, about: "Minecraft " + p.version, end: millis(now))).write(to: note, options: .atomic)
    }

    /// `ms` more on the screen.
    static func tick(_ ms: Int, _ now: Date = .now) {
        guard var s: Session = read(note) else { return }
        s.ms += ms
        s.end = millis(now)
        try? JSONEncoder().encode(s).write(to: note, options: .atomic)
    }

    static func all() -> [Session] { read(kept) ?? [] }

    /// Once after every game, when it is gone; nil when there is nothing new to tell.
    static func finish() async -> Session? {
        guard var s: Session = read(note) else { return nil }
        defer { try? FileManager.default.removeItem(at: note) }
        guard s.ms >= shortest else { return nil }
        await collect(&s)
        try? JSONEncoder().encode(Array(([s] + all().filter { $0.start != s.start }).prefix(most))).write(to: kept, options: .atomic)
        return s
    }

    private static func collect(_ s: inout Session) async {
        let dir = Profiles.root.appending(path: s.profile), start = s.start, until = s.end + 60_000
        // left by another game when the mod was not in this one
        var mod = (try? Data(contentsOf: dir.appending(path: "config/slashclient-session.json"))).map(Json.of) ?? [:]
        if mod.int("v") != 1 || mod.int("startedAt") < start - 5000 { mod = [:] }
        var places = mod.list("places").filter { $0.int("ms") >= 1000 }.map { Session.Place(name: $0.text("name").isEmpty ? $0.text("address") : $0.text("name"), ms: $0.int("ms")) }
        let log = dir.appending(path: "logs/latest.log")
        if places.isEmpty, millis(Worlds.changed(log)) >= start, let text = try? String(contentsOf: log, encoding: .utf8) { places = (try? await Core.shared.call("joined", text)) ?? [] }
        if places.isEmpty {
            let saves = (try? FileManager.default.contentsOfDirectory(at: dir.appending(path: "saves"), includingPropertiesForKeys: nil)) ?? []
            places = saves.filter { (start...until).contains(millis(Worlds.changed($0.appending(path: "level.dat")))) }.map { Session.Place(name: $0.lastPathComponent, ms: 0) }
        }
        let length = s.end - start
        s.places = places.filter { !$0.name.isEmpty }.sorted { $0.ms > $1.ms }.prefix(12).map { Session.Place(name: String($0.name.prefix(80)), ms: min($0.ms, length)) }
        var stats: [String: Double] = [:]
        func take(_ from: Json?, _ keys: [String]) { for k in keys { if let n = (from?[k] as? NSNumber)?.doubleValue, n > 0, n.isFinite, n < 1e12 { stats[k] = n } } }
        take(mod, ["deaths", "messages"])
        take(mod.object("kills"), ["players", "mobs"])
        take(mod.object("damage"), ["dealt", "taken"])
        take(mod.object("blocks"), ["mined", "placed"])
        take(mod.object("fps"), ["avg", "low1", "frames"])
        let ways = mod.object("distance") ?? [:]
        stats["distance"] = ["walk", "sprint", "swim", "fly", "elytra", "ride"].reduce(0) { $0 + max(0, (ways[$1] as? NSNumber)?.doubleValue ?? 0) }
        s.stats = stats
        let new = Gallery.list(Profile(dir: dir, version: "", name: "")).filter { (start...until).contains(millis($0.at)) }
        s.clips = new.filter(\.clip).count
        s.shots = new.count - s.clips
    }
}
