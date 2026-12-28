import Foundation
import libzstd

/// Lines of a log that may be gigabytes long: never more of it in memory than its longest line.
struct LineReader {
    private var pending = Data()

    /// Hands over every whole line with one of the words in it, without the end of the line, and tells how many bytes the whole lines took.
    mutating func take(_ chunk: Data, words: [Data], isForeign: (UnsafeRawBufferPointer) -> Bool = { _ in false }, _ line: (Data) -> Void) -> Int {
        pending.append(chunk)
        var taken = 0
        pending.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            guard let start = bytes.baseAddress else { return }
            while taken < bytes.count, let end = memchr(start + taken, 10, bytes.count - taken) {
                let length = UnsafeRawPointer(end) - (start + taken)
                let isWanted = !isForeign(UnsafeRawBufferPointer(start: start + taken, count: min(length, 1000))) && words.contains { word in word.withUnsafeBytes { memmem(start + taken, length, $0.baseAddress!, $0.count) != nil } }
                if isWanted { line(Data(bytes: start + taken, count: length)) }
                taken += length + 1
            }
        }
        pending = Data(pending.dropFirst(taken))
        return taken
    }

    /// Reads a growing log on from a place where a line began. The answer is the next such place: a line that is still
    /// being written waits for the next time. `isForeign` looks at the first thousand bytes: searching all of a long line is what takes the time.
    static func read(_ file: URL, from offset: Int, words: [String], isForeign: (UnsafeRawBufferPointer) -> Bool = { _ in false }, _ line: (Data) -> Void) throws -> Int {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        try handle.seek(toOffset: UInt64(offset))
        let words = words.map { Data($0.utf8) }
        var reader = LineReader(), place = offset
        while true {
            // JSON leaves a lot behind, and nobody else empties the pool on a background thread.
            let isMore = try autoreleasepool {
                guard let chunk = try handle.read(upToCount: 4 << 20), !chunk.isEmpty else { return false }
                place += reader.take(chunk, words: words, isForeign: isForeign, line)
                return true
            }
            guard isMore else { return place }
            try Task.checkCancellation()
        }
    }

    /// The same for a log that is packed and does not grow any more.
    static func readPacked(_ file: URL, words: [String], _ line: (Data) -> Void) throws {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        guard let unpacker = ZSTD_createDStream() else { throw CocoaError(.fileReadUnknown) }
        defer { ZSTD_freeDStream(unpacker) }
        let words = words.map { Data($0.utf8) }
        var reader = LineReader(), result = 0
        var room = [UInt8](repeating: 0, count: 1 << 20)
        while true {
            let isMore = try autoreleasepool {
                guard let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty else { return false }
                try chunk.withUnsafeBytes { (packed: UnsafeRawBufferPointer) in
                    var input = ZSTD_inBuffer(src: packed.baseAddress, size: packed.count, pos: 0)
                    var isFull = false
                    // A full room may mean that there is more inside, even when all the input is taken. Not at the end of a frame.
                    while input.pos < input.size || isFull && result != 0 {
                        let count = try room.withUnsafeMutableBytes { space in
                            var output = ZSTD_outBuffer(dst: space.baseAddress, size: space.count, pos: 0)
                            result = ZSTD_decompressStream(unpacker, &output, &input)
                            guard ZSTD_isError(result) == 0 else { throw CocoaError(.fileReadCorruptFile) }
                            return output.pos
                        }
                        isFull = count == room.count
                        if count > 0 { _ = reader.take(Data(room[..<count]), words: words, line) }
                    }
                }
                return true
            }
            guard isMore else { break }
            try Task.checkCancellation()
        }
        // The end came in the middle of a frame: it is still being written.
        guard result == 0 else { throw CocoaError(.fileReadCorruptFile) }
        _ = reader.take(Data([10]), words: words, line)
    }
}
