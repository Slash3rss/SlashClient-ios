import Compression
import Foundation

/// Reads single files out of a zip, which every mod and pack is. iOS has no such thing of its own.
struct Zip {
    private let data: Data
    private struct Entry { let method, packed, size, at: Int }
    private let entries: [String: Entry]

    var names: some Collection<String> { entries.keys }

    /// nil: not a zip.
    init?(_ file: URL) {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe), data.count > 21 else { return nil }
        self.data = data
        // the list of files is described at the very end, before a comment of up to 64 KB
        guard let end = (max(0, data.count - 65_557)...(data.count - 22)).reversed().first(where: { Self.number(data, $0, 4) == 0x0605_4b50 }),
              let count = Self.number(data, end + 10, 2), var at = Self.number(data, end + 16, 4) else { return nil }
        var found: [String: Entry] = [:]
        for _ in 0..<count {
            guard Self.number(data, at, 4) == 0x0201_4b50, let method = Self.number(data, at + 10, 2), let packed = Self.number(data, at + 20, 4), let size = Self.number(data, at + 24, 4),
                  let name = Self.number(data, at + 28, 2), let extra = Self.number(data, at + 30, 2), let comment = Self.number(data, at + 32, 2), let place = Self.number(data, at + 42, 4),
                  at + 46 + name <= data.count else { return nil }
            found[String(decoding: data[(at + 46)..<(at + 46 + name)], as: UTF8.self)] = Entry(method: method, packed: packed, size: size, at: place)
            at += 46 + name + extra + comment
        }
        entries = found
    }

    private static func number(_ data: Data, _ at: Int, _ bytes: Int) -> Int? {
        guard at >= 0, at + bytes <= data.count else { return nil }
        return (0..<bytes).reduce(0) { $0 | Int(data[at + $1]) << (8 * $1) }
    }

    /// nil without such a file, or when it is damaged or over 8 MB, which none of those we read is.
    func read(_ name: String) -> Data? {
        guard let e = entries[name], e.size <= 8 << 20, let nameSize = Self.number(data, e.at + 26, 2), let extra = Self.number(data, e.at + 28, 2) else { return nil }
        let start = e.at + 30 + nameSize + extra
        guard start + e.packed <= data.count else { return nil }
        let packed = data.subdata(in: start..<(start + e.packed))
        if e.method == 0 { return packed }
        guard e.method == 8, e.size > 0 else { return e.size == 0 ? Data() : nil }
        var out = Data(count: e.size)
        let got = out.withUnsafeMutableBytes { to in
            packed.withUnsafeBytes { compression_decode_buffer(to.bindMemory(to: UInt8.self).baseAddress!, e.size, $0.bindMemory(to: UInt8.self).baseAddress!, e.packed, nil, COMPRESSION_ZLIB) }
        }
        return got == e.size ? out : nil
    }
}
