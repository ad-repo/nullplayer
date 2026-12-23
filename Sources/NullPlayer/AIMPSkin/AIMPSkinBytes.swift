import Foundation

/// The one reader of AIMP's binary layouts: the containers, `SXML`/`BXML` documents, `ACLIMG32` and
/// `ASEIMG32` images and Windows bitmap headers (`reference/format.md`). Little-endian, every read
/// bounds-checked against `end`; a read past it throws `code`, the format's own finding.
///
/// Positions are offsets from the first byte, whatever the `Data`'s indices. With a `key`, bytes at
/// or past `plainBefore` are XORed with it, byte `i` taking key byte `i % key.count` (`.acs5` and
/// `.acs4` scrambling); the bytes stay as stored, so a scrambled file is never copied whole.
struct AIMPSkinBytes {
    let data: Data
    let code: AIMPSkinDiagnosticCode
    let key: [UInt8]
    let plainBefore: Int
    /// One past the last byte a read may reach.
    let end: Int
    var offset = 0

    init(_ data: Data, code: AIMPSkinDiagnosticCode, key: [UInt8] = [], plainBefore: Int = .max, end: Int? = nil) {
        self.data = data
        self.code = code
        self.key = key
        self.plainBefore = plainBefore
        self.end = min(end ?? data.count, data.count)
    }

    var remaining: Int { end - offset }

    /// `count` bytes from `at`, or the finding.
    func check(_ at: Int, _ count: Int) throws -> Range<Int> {
        let (stop, overflow) = at.addingReportingOverflow(count)
        guard at >= 0, count >= 0, !overflow, stop <= end else {
            throw AIMPSkinFinding(code, "\(count) bytes at \(at) run past \(end).")
        }
        return at..<stop
    }

    /// The byte at `at`, unscrambled. Unchecked: `at` comes from `check`.
    private func byte(_ at: Int) -> UInt8 {
        let raw = data[data.startIndex + at]
        return key.isEmpty || at < plainBefore ? raw : raw ^ key[at % key.count]
    }

    func bytes(at range: Range<Int>) throws -> [UInt8] {
        let range = try check(range.lowerBound, range.count)
        if key.isEmpty { return [UInt8](data[(data.startIndex + range.lowerBound)..<(data.startIndex + range.upperBound)]) }
        return range.map(byte)
    }

    func u8(at: Int) throws -> UInt8 { byte(try check(at, 1).lowerBound) }

    func u16(at: Int) throws -> Int {
        let at = try check(at, 2).lowerBound
        return Int(byte(at)) | Int(byte(at + 1)) << 8
    }

    func u32(at: Int) throws -> Int {
        let at = try check(at, 4).lowerBound
        return Int(byte(at)) | Int(byte(at + 1)) << 8 | Int(byte(at + 2)) << 16 | Int(byte(at + 3)) << 24
    }

    /// The same four bytes read signed (`ACLIMG32`'s content margins: FLAT DARK's -1).
    func i32(at: Int) throws -> Int { Int(Int32(truncatingIfNeeded: try u32(at: at))) }

    /// The next `count` bytes' range, the cursor moved past them.
    mutating func skip(_ count: Int) throws -> Range<Int> {
        let range = try check(offset, count)
        offset = range.upperBound
        return range
    }

    func peek(_ count: Int) throws -> [UInt8] { try bytes(at: offset..<(offset + count)) }

    mutating func bytes(_ count: Int) throws -> [UInt8] { try bytes(at: try skip(count)) }

    mutating func u8() throws -> UInt8 { try u8(at: try skip(1).lowerBound) }

    mutating func u16() throws -> Int { try u16(at: try skip(2).lowerBound) }

    mutating func u32() throws -> Int { try u32(at: try skip(4).lowerBound) }

    /// A LEB128 varint (`SXML`).
    mutating func varint() throws -> Int {
        var value = 0
        var shift = 0
        while true {
            guard shift < 63 else { throw AIMPSkinFinding(code, "A varint at \(offset) runs on.") }
            let byte = try u8()
            value |= Int(byte & 0x7F) << shift
            shift += 7
            if byte < 0x80 { return value }
        }
    }

    /// `units` UTF-16LE code units.
    mutating func utf16(units: Int) throws -> String {
        guard units >= 0, units <= end else { throw AIMPSkinFinding(code, "\(units) characters at \(offset) run past \(end).") }
        return String(bytes: try bytes(units * 2), encoding: .utf16LittleEndian) ?? ""
    }

    /// `count` bytes as text (`BXML` names, `SXML`'s name table, `ACLIMG32` chunk tags).
    mutating func ascii(_ count: Int) throws -> String { String(decoding: try bytes(count), as: UTF8.self) }
}

extension AIMPSkinArchive {
    /// XORs `bytes` with `key`, byte `i` taking key byte `(keyOffset + i) % key.count`. Eight bytes at
    /// a time against the key repeated to a whole number of words: skins run to hundreds of
    /// megabytes, and a byte at a time this was most of a load (and of the AIMP tests).
    static func xor(_ bytes: UnsafeMutableRawBufferPointer, key: [UInt8], keyOffset: Int) {
        guard !key.isEmpty, let base = bytes.baseAddress else { return }
        // The key from the first byte's phase, repeated to 8 × key.count bytes: whole words that
        // stay in phase from one word to the next.
        let phase = keyOffset % key.count
        var pattern = [UInt8](repeating: 0, count: key.count * 8)
        for i in pattern.indices { pattern[i] = key[(phase + i) % key.count] }
        let wordsInPattern = pattern.count / 8
        let words = pattern.withUnsafeBytes { raw in (0..<wordsInPattern).map { raw.loadUnaligned(fromByteOffset: $0 * 8, as: UInt64.self) } }
        let whole = bytes.count / 8
        var w = 0
        for i in 0..<whole {
            let at = base + i * 8
            at.storeBytes(of: at.loadUnaligned(as: UInt64.self) ^ words[w], as: UInt64.self)
            w += 1
            if w == wordsInPattern { w = 0 }
        }
        let tail = base.assumingMemoryBound(to: UInt8.self)
        for i in (whole * 8)..<bytes.count { tail[i] ^= pattern[i % pattern.count] }
    }
}
