import ImageIO
import UIKit

/// A screenshot or a clip the player made in the game.
struct Shot: Identifiable, Equatable {
    let file: URL, at: Date
    var clip: Bool { file.pathExtension.lowercased() == "avi" }
    var id: String { file.path }
}

enum Gallery {
    /// Screenshots (F2) and the mod's clips of a profile, the newest first.
    static func list(_ p: Profile) -> [Shot] {
        ["screenshots", "clips"].flatMap { (try? FileManager.default.contentsOfDirectory(at: p.dir.appending(path: $0), includingPropertiesForKeys: nil)) ?? [] }
            .filter { ["png", "jpg", "jpeg", "avi"].contains($0.pathExtension.lowercased()) }.map { Shot(file: $0, at: Worlds.changed($0)) }.sorted { $0.at > $1.at }
    }

    /// The picture, or a clip's first frame, no bigger than `width`; nil when it cannot be read.
    static func picture(_ s: Shot, _ width: Int) -> UIImage? {
        if s.clip { return Clip(s.file).flatMap { $0.frames.isEmpty ? nil : small($0.frame(0), width) } }
        return (try? Data(contentsOf: s.file, options: .mappedIfSafe)).flatMap { small($0, width) }
    }

    static func small(_ data: Data, _ width: Int) -> UIImage? {
        let how: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceShouldCacheImmediately: true, kCGImageSourceThumbnailMaxPixelSize: width]
        return CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateThumbnailAtIndex($0, 0, how as CFDictionary) }.map { UIImage(cgImage: $0) }
    }
}

/// A clip of the mod's: an AVI whose every frame is a whole JPEG (AviWriter.java in the mod). iOS does not play such files, so
/// the launcher shows the frames itself.
struct Clip {
    private let data: Data
    /// Where each frame is in the file.
    private(set) var frames: [Range<Int>] = []
    /// How long one frame stays on the screen, in seconds.
    private(set) var time = 0.033
    private(set) var width = 0, height = 0

    init?(_ file: URL) {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
        self.data = data
        guard tag(0) == "RIFF", tag(8) == "AVI " else { return nil }
        walk(12, data.count)
    }

    func frame(_ i: Int) -> Data { data.subdata(in: frames[i]) }

    private func tag(_ at: Int) -> String { at + 4 <= data.count ? String(decoding: data[at..<(at + 4)], as: UTF8.self) : "" }
    private func number(_ at: Int) -> Int { (0..<4).reduce(0) { $0 | Int(data[at + $1]) << (8 * $1) } }

    private mutating func walk(_ start: Int, _ end: Int) {
        var at = start
        while at + 8 <= end {
            let id = tag(at), size = number(at + 4), inside = at + 8
            if id == "LIST", inside + 4 <= end {
                if ["hdrl", "movi"].contains(tag(inside)) { walk(inside + 4, min(inside + size, end)) }
            } else if inside + size > end {
                return // the game closed while saving: what is whole still plays
            } else if id == "avih", size >= 4 {
                time = min(max(Double(number(inside)) / 1_000_000, 0.005), 1)
                if size >= 40 { width = number(inside + 32); height = number(inside + 36) }
            } else if id == "00dc", size > 0 {
                frames.append(inside..<(inside + size))
            }
            at = inside + size + (size & 1)
        }
    }

    /// These frames as a new clip beside `file`; they are whole pictures, so they are only copied and nothing is lost (clipTrim.ts on a PC).
    func trimmed(_ file: URL, _ part: ClosedRange<Int>) throws -> URL {
        let sizes = frames.indices.filter(part.contains).map { frames[$0].count }, files = FileManager.default
        // JPEG begins like this; what the mod did not write could be anything
        guard sizes.count > 1, width > 0, frame(part.lowerBound).starts(with: [0xFF, 0xD8]) else { throw Problem(t("Tego klipu nie da się przyciąć.", "This clip cannot be trimmed.")) }
        let need = sizes.reduce(50 << 20, +)
        if let room = Storage.room(), room < need { throw Problem(t("Za mało miejsca: potrzeba \(need >> 20) MB, a wolne jest \(room >> 20) MB.", "Not enough space: \(need >> 20) MB needed, \(room >> 20) MB free.")) }
        let base = file.deletingPathExtension().lastPathComponent.replacingOccurrences(of: "-trim\\d*$", with: "", options: .regularExpression) + "-trim", folder = file.deletingLastPathComponent()
        var new = folder.appending(path: base + ".avi"), n = 1
        while files.fileExists(atPath: new.path) { n += 1; new = folder.appending(path: base + "\(n).avi") }
        let stage = folder.appending(path: ".trim.part")
        guard files.createFile(atPath: stage.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        defer { try? files.removeItem(at: stage) }
        let out = try FileHandle(forWritingTo: stage)
        try out.write(contentsOf: head(sizes))
        var index = Data("idx1".utf8), at = 4 // from the name "movi"
        func add(_ all: Int...) { for n in all { index.append(Self.bytes(n, 4)) } }
        add(16 * sizes.count)
        for (i, size) in sizes.enumerated() {
            try autoreleasepool {
                try out.write(contentsOf: Data("00dc".utf8) + Self.bytes(size, 4))
                try out.write(contentsOf: frame(part.lowerBound + i) + Data(count: size & 1))
            }
            index.append(Data("00dc".utf8))
            add(0x10, at, size)
            at += 8 + size + (size & 1)
        }
        try out.write(contentsOf: index)
        try out.close()
        try files.moveItem(at: stage, to: new)
        return new
    }

    private static func bytes(_ n: Int, _ count: Int) -> Data { Data((0..<count).map { UInt8(truncatingIfNeeded: n >> (8 * $0)) }) }

    /// Laid out as the mod does it (its AviWriter.java).
    private func head(_ sizes: [Int]) -> Data {
        let n = sizes.count, most = sizes.max() ?? 0, rate = Int((1000 / time).rounded()), list = 4 + (8 + 56) + (8 + 40), about = 4 + (8 + 56) + (8 + list)
        let movi = sizes.reduce(4) { $0 + 8 + $1 + ($1 & 1) }
        var d = Data()
        func tag(_ s: String) { d.append(Data(s.utf8)) }
        func ints(_ all: Int...) { for n in all { d.append(Self.bytes(n, 4)) } }
        tag("RIFF"); ints(4 + (8 + about) + (8 + movi) + (8 + 16 * n)); tag("AVI ")
        tag("LIST"); ints(about); tag("hdrl")
        tag("avih"); ints(56, Int((time * 1_000_000).rounded()), min(Int(Int32.max), most * rate / 1000), 0, 0x10, n, 0, 1, most, width, height, 0, 0, 0, 0)
        tag("LIST"); ints(list); tag("strl")
        tag("strh"); ints(56); tag("vids"); tag("MJPG"); ints(0, 0, 0, 1000, rate, 0, n, most, -1, 0, 0)
        d.append(Self.bytes(width, 2)); d.append(Self.bytes(height, 2))
        tag("strf"); ints(40, 40, width, height); d.append(Self.bytes(1, 2)); d.append(Self.bytes(24, 2)); tag("MJPG"); ints(width * height * 3, 0, 0, 0, 0)
        tag("LIST"); ints(movi); tag("movi")
        return d
    }
}
