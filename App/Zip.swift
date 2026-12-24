import Compression
import Foundation
import zlib

/// Reads files out of a zip, which every mod and pack is. iOS has no such thing of its own.
struct Zip {
    private let data: Data
    private struct Entry { let method, packed, size, sum, at: Int }
    private let entries: [String: Entry]

    var names: some Collection<String> { entries.keys }

    /// nil: not a zip.
    init?(_ file: URL) {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe), data.count > 21 else { return nil }
        self.data = data
        // the list of files is described at the very end, before a comment of up to 64 KB
        guard let end = (max(0, data.count - 65_557)...(data.count - 22)).reversed().first(where: { Self.number(data, $0, 4) == 0x0605_4b50 }),
              let count = Self.number(data, end + 10, 2), count < 0xFFFF, var at = Self.number(data, end + 16, 4) else { return nil }
        var found: [String: Entry] = [:]
        for _ in 0..<count {
            guard Self.number(data, at, 4) == 0x0201_4b50, let method = Self.number(data, at + 10, 2), let sum = Self.number(data, at + 16, 4), let packed = Self.number(data, at + 20, 4), let size = Self.number(data, at + 24, 4),
                  let name = Self.number(data, at + 28, 2), let extra = Self.number(data, at + 30, 2), let comment = Self.number(data, at + 32, 2), let place = Self.number(data, at + 42, 4),
                  at + 46 + name <= data.count else { return nil }
            found[String(decoding: data[(at + 46)..<(at + 46 + name)], as: UTF8.self).replacingOccurrences(of: "\\", with: "/")] = Entry(method: method, packed: packed, size: size, sum: sum, at: place)
            at += 46 + name + extra + comment
        }
        entries = found
    }

    private static func number(_ data: Data, _ at: Int, _ bytes: Int) -> Int? {
        guard at >= 0, at + bytes <= data.count else { return nil }
        return (0..<bytes).reduce(0) { $0 | Int(data[at + $1]) << (8 * $1) }
    }

    static var damaged: Problem { Problem(t("Ten plik ZIP jest uszkodzony.", "This ZIP file is damaged.")) }

    func size(_ name: String) -> Int { entries[name]?.size ?? 0 }

    /// Where the packed file is.
    private func contents(_ e: Entry) -> Range<Int>? {
        guard Self.number(data, e.at, 4) == 0x0403_4b50, let name = Self.number(data, e.at + 26, 2), let extra = Self.number(data, e.at + 28, 2) else { return nil }
        let start = e.at + 30 + name + extra
        return start + e.packed <= data.count ? start..<(start + e.packed) : nil
    }

    /// Writes one file, of any size, and the folders it needs.
    func extract(_ name: String, to file: URL) throws {
        guard let e = entries[name], let place = contents(e), e.method == 0 || e.method == 8 else { throw Self.damaged }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard FileManager.default.createFile(atPath: file.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let out = try FileHandle(forWritingTo: file)
        defer { try? out.close() }
        var sum = crc32(0, nil, 0), size = 0
        func write(_ part: Data) throws {
            size += part.count
            // never more than the zip says, which is what the free space was checked for
            guard size <= e.size else { throw Self.damaged }
            sum = part.withUnsafeBytes { crc32(sum, $0.bindMemory(to: UInt8.self).baseAddress, UInt32(part.count)) }
            try out.write(contentsOf: part)
        }
        let step = 1 << 18
        let filter = try OutputFilter(.decompress, using: .zlib) { if let part = $0 { try write(part) } }
        for at in stride(from: place.lowerBound, to: place.upperBound, by: step) {
            let part = data.subdata(in: at..<min(at + step, place.upperBound))
            do { if e.method == 0 { try write(part) } else { try filter.write(part) } } catch is FilterError { throw Self.damaged }
        }
        do { if e.method == 8 { try filter.finalize() } } catch is FilterError { throw Self.damaged }
        guard size == e.size, sum == e.sum else { throw Self.damaged }
    }

    /// nil without such a file, or when it is damaged or over 8 MB, which none of those we read is.
    func read(_ name: String) -> Data? {
        guard let e = entries[name], e.size <= 8 << 20, let place = contents(e) else { return nil }
        let packed = data.subdata(in: place)
        if e.method == 0 { return packed }
        guard e.method == 8, e.size > 0 else { return e.size == 0 ? Data() : nil }
        var out = Data(count: e.size)
        let got = out.withUnsafeMutableBytes { to in
            packed.withUnsafeBytes { compression_decode_buffer(to.bindMemory(to: UInt8.self).baseAddress!, e.size, $0.bindMemory(to: UInt8.self).baseAddress!, e.packed, nil, COMPRESSION_ZLIB) }
        }
        return got == e.size ? out : nil
    }
}

/// Writes a zip. Files go in as they are, for what is big here (mods, worlds, pictures) is packed already.
final class ZipWriter {
    private let out: FileHandle
    private var list = Data(), at = 0, count = 0

    init(_ file: URL) throws {
        guard FileManager.default.createFile(atPath: file.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        out = try FileHandle(forWritingTo: file)
    }

    private static func number(_ n: Int, _ bytes: Int) -> Data { Data((0..<bytes).map { UInt8(truncatingIfNeeded: n >> (8 * $0)) }) }

    func put(_ name: String, _ data: Data) throws {
        let title = Data(name.utf8)
        // shortcut: no zip64, so up to 4 GB and 65 thousand files, write it when players have such worlds
        guard at + data.count + title.count + 100 < 0xFFFF_FFFF, count < 0xFFFE else { throw Problem(t("Za dużo plików na jeden plik ZIP (ponad 4 GB). Zapisz profil bez światów.", "Too much for one ZIP file (over 4 GB). Save the profile without worlds.")) }
        var sum = crc32(0, nil, 0)
        data.withUnsafeBytes { if let from = $0.bindMemory(to: UInt8.self).baseAddress { sum = crc32(sum, from, UInt32(data.count)) } }
        // names in UTF-8, no packing, 1 January 1980
        let about = Self.number(20, 2) + Self.number(0x0800, 2) + Self.number(0, 2) + Self.number(0, 2) + Self.number(0x21, 2) + Self.number(Int(sum), 4) + Self.number(data.count, 4) + Self.number(data.count, 4) + Self.number(title.count, 2) + Self.number(0, 2)
        try out.write(contentsOf: Self.number(0x0403_4b50, 4) + about + title)
        try out.write(contentsOf: data)
        list += Self.number(0x0201_4b50, 4) + Self.number(20, 2) + about + Self.number(0, 2) + Self.number(0, 2) + Self.number(0, 2) + Self.number(0, 4) + Self.number(at, 4) + title
        at += 30 + title.count + data.count
        count += 1
    }

    func close() throws {
        try out.write(contentsOf: list + Self.number(0x0605_4b50, 4) + Self.number(0, 4) + Self.number(count, 2) + Self.number(count, 2) + Self.number(list.count, 4) + Self.number(at, 4) + Self.number(0, 2))
        try out.close()
    }
}
