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
            } else if id == "00dc", size > 0 {
                frames.append(inside..<(inside + size))
            }
            at = inside + size + (size & 1)
        }
    }
}
