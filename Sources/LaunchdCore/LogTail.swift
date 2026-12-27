import Foundation

public enum LogTail {
    /// The end of a log file, without reading all of it.
    public static func read(_ path: String, maxBytes: UInt64 = 128 * 1024, maxLines: Int = 500) throws -> String {
        let attributes = try FileManager.default.attributesOfItem(
            atPath: URL(fileURLWithPath: path).resolvingSymlinksInPath().path)
        // Opening a pipe or device such as /dev/null could block or never end.
        guard attributes[.type] as? FileAttributeType == .typeRegular else { return "" }

        let file = try FileHandle(forReadingFrom: URL(fileURLWithPath: path))
        defer { try? file.close() }
        let size = try file.seekToEnd()
        let start = size > maxBytes ? size - maxBytes : 0
        try file.seek(toOffset: start)
        let data = try file.read(upToCount: Int(maxBytes)) ?? Data()

        var lines = String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
        if start > 0, lines.count > 1 { lines.removeFirst() }  // probably cut in the middle
        if lines.last?.isEmpty == true { lines.removeLast() }
        return lines.suffix(maxLines).joined(separator: "\n")
            // Dev servers write terminal colour codes.
            .replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
    }
}
