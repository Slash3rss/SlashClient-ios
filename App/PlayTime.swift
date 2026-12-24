import UIKit

/// How long the game was played on each day: one small file per day, in the form the launcher for Android uses.
/// It needs no account, and a game that iOS ends without a word loses at most the last half a minute.
enum PlayTime {
    struct Played: Codable, Equatable { var name: String, ms = 0, games = 0 }

    nonisolated(unsafe) static var folder = URL.applicationSupportDirectory.appending(path: "playtime")

    private static let names: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// Counts from now until the app ends; the time the player is away does not count.
    @MainActor static func count(_ p: Profile) {
        add(p.key, 0, start: true, name: p.name)
        var last = Date.now
        RunLoop.main.add(Timer(timeInterval: 30, repeats: true) { _ in
            MainActor.assumeIsolated {
                let passed = Date.now.timeIntervalSince(last)
                last = .now
                // iOS stops the clock of an app in the background, so the first count after coming back would be too long
                if UIApplication.shared.applicationState == .active, passed < 45 {
                    add(p.key, Int(passed * 1000), start: false, name: p.name)
                    Sessions.tick(Int(passed * 1000))
                }
            }
        }, forMode: .common)
    }

    static func add(_ key: String, _ ms: Int, start: Bool, day: Date = .now, name: String? = nil) {
        let file = folder.appending(path: names.string(from: day) + ".json")
        var all = read(file), one = all[key] ?? Played(name: key)
        one.name = name ?? one.name
        one.ms += ms
        if start { one.games += 1 }
        all[key] = one
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(all).write(to: file, options: .atomic)
    }

    private static func read(_ file: URL) -> [String: Played] { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Played].self, from: $0) } ?? [:] }

    struct Sums: Equatable { var today = 0, week = 0, all = 0, streak = 0 }

    /// The last days, the newest at the end.
    static func last(_ n: Int, today: Date = .now) -> [(day: String, ms: Int)] {
        let days = perDay()
        return (0..<n).reversed().map { names.string(from: Calendar(identifier: .gregorian).date(byAdding: .day, value: -$0, to: today)!) }.map { ($0, days[$0] ?? 0) }
    }

    private static func perDay() -> [String: Int] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return Dictionary(files.filter { $0.pathExtension == "json" }.map { ($0.deletingPathExtension().lastPathComponent, read($0).values.reduce(0) { $0 + $1.ms }) }) { a, _ in a }
    }

    static func sums(today: Date = .now) -> Sums {
        let days = perDay(), calendar = Calendar(identifier: .gregorian)
        func ago(_ n: Int) -> String { names.string(from: calendar.date(byAdding: .day, value: -n, to: today)!) }
        // days in a row up to today, or up to yesterday while today's game is still ahead
        var n = days[ago(0)] == nil ? 1 : 0, streak = 0
        while days[ago(n)] != nil { n += 1; streak += 1 }
        return Sums(today: days[ago(0)] ?? 0, week: (0..<7).reduce(0) { $0 + (days[ago($1)] ?? 0) }, all: days.values.reduce(0, +), streak: streak)
    }

    /// Every profile ever played with its whole time, the most played first. A name is the last one it had.
    static func byProfile() -> [(key: String, played: Played)] {
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        var all: [String: Played] = [:]
        for (key, day) in files.flatMap({ Array(read($0)) }) {
            let before = all[key]
            all[key] = Played(name: day.name, ms: (before?.ms ?? 0) + day.ms, games: (before?.games ?? 0) + day.games)
        }
        return all.sorted { $0.value.ms > $1.value.ms }.map { (key: $0.key, played: $0.value) }
    }

    /// "2 h 05 min", "12 min", "40 s".
    static func text(_ ms: Int) -> String {
        let s = ms / 1000
        return s < 60 ? "\(s) s" : s < 3600 ? "\(s / 60) min" : "\(s / 3600) h " + String(format: "%02d min", s / 60 % 60)
    }
}
