import Compression
import Foundation

/// A zlib stream (a 2-byte header, then raw DEFLATE) inflated, the one inflater of every compressed
/// thing an AIMP skin holds: `.acs5` entries, an `.acs4`/`.acs3` body, AIMP 2's `ACSP` body,
/// `ACLIMG32`'s `bitz` pixels.
enum AIMPSkinZlib {
    /// Inflated, at most `expected` bytes when the container declares a size (and exactly that many)
    /// and at most `AIMPSkinPolicy.inflatedBytes`. A header that is not zlib's throws `notZlib`;
    /// a stream that does not inflate, `AM0008`. A stream still XORed (`.acs5` entries, an `.acs4`/
    /// `.acs3` body) passes its `key` and the offset of its first byte (`AIMPSkinArchive.xor`): it is
    /// unscrambled a chunk at a time as it inflates, never copied whole.
    static func inflate(_ zlib: Data, expected: Int?, name: String, notZlib: AIMPSkinDiagnosticCode = .entryUnreadable,
                        key: [UInt8] = [], keyOffset: Int = 0) throws -> Data {
        var header = [UInt8](zlib.prefix(2))
        header.withUnsafeMutableBytes { AIMPSkinArchive.xor($0, key: key, keyOffset: keyOffset) }
        guard header.count == 2, header[0] & 0x0F == 8, (Int(header[0]) << 8 | Int(header[1])) % 31 == 0 else {
            throw AIMPSkinFinding(notZlib, "\(name) is not a zlib stream.")
        }
        return try deflated(zlib.dropFirst(2), expected: expected, name: name, key: key, keyOffset: keyOffset + 2)
    }

    private static func deflated(_ input: Data, expected: Int?, name: String, key: [UInt8], keyOffset: Int) throws -> Data {
        let limit = min(expected ?? AIMPSkinPolicy.inflatedBytes, AIMPSkinPolicy.inflatedBytes)
        let stream = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { stream.deallocate() }
        guard compression_stream_init(stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            throw AIMPSkinFinding(.entryUnreadable, "\(name): no inflater.")
        }
        defer { compression_stream_destroy(stream) }
        let chunk = 1 << 16
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
        defer { buffer.deallocate() }
        // The input a chunk at a time, unscrambled here: the stream reads it from this copy.
        let source = UnsafeMutablePointer<UInt8>.allocate(capacity: chunk)
        defer { source.deallocate() }
        var output = Data()
        // One chunk up front: a stream may declare far more than it inflates, and `output` grows as it does.
        output.reserveCapacity(chunk)
        try input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            var fed = 0
            stream.pointee.src_ptr = UnsafePointer(source)
            stream.pointee.src_size = 0
            while true {
                if stream.pointee.src_size == 0, fed < raw.count {
                    let count = min(chunk, raw.count - fed)
                    let window = UnsafeMutableRawBufferPointer(start: source, count: count)
                    window.copyMemory(from: UnsafeRawBufferPointer(rebasing: raw[fed..<(fed + count)]))
                    AIMPSkinArchive.xor(window, key: key, keyOffset: keyOffset + fed)
                    stream.pointee.src_ptr = UnsafePointer(source)
                    stream.pointee.src_size = count
                    fed += count
                }
                stream.pointee.dst_ptr = buffer
                stream.pointee.dst_size = chunk
                let flags = fed == raw.count ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
                let status = compression_stream_process(stream, flags)
                let produced = chunk - stream.pointee.dst_size
                guard output.count + produced <= limit else {
                    throw AIMPSkinFinding(.inflatedTooLarge, "\(name) inflates past \(limit) bytes.")
                }
                output.append(buffer, count: produced)
                switch status {
                case COMPRESSION_STATUS_END:
                    return
                case COMPRESSION_STATUS_OK where produced > 0 || stream.pointee.src_size > 0 || fed < raw.count:
                    continue
                default:
                    throw AIMPSkinFinding(.entryUnreadable, "\(name) does not inflate.")
                }
            }
        }
        if let expected, output.count != expected {
            throw AIMPSkinFinding(.entryUnreadable, "\(name) inflates to \(output.count) bytes, not \(expected).")
        }
        return output
    }
}
