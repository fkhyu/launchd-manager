import Foundation

/// The service's own fields from `launchctl print gui/<uid>/<label>`.
///
/// Apple does not promise a stable format, so this reads only a few fields and leaves
/// anything it does not recognise as nil.
public struct ServiceInfo: Equatable, Sendable {
    public var state: String?
    public var pid: Int32?
    public var lastExitCode: Int?
    /// launchd's name for the exit code, for example "EX_CONFIG".
    public var lastExitName: String?
    /// For example "Killed: 9", when the last run was ended by a signal.
    public var lastSignal: String?
    public var runs: Int?

    public init(state: String? = nil, pid: Int32? = nil, lastExitCode: Int? = nil,
                lastExitName: String? = nil, lastSignal: String? = nil, runs: Int? = nil) {
        self.state = state
        self.pid = pid
        self.lastExitCode = lastExitCode
        self.lastExitName = lastExitName
        self.lastSignal = lastSignal
        self.runs = runs
    }

    public init(printOutput: String) {
        self.init()
        var insideBlock = false
        for line in printOutput.split(separator: "\n") {
            // The service's own fields have exactly one leading tab. Nested blocks, such as the
            // "resource coalition" with its own "state =", are skipped up to their closing brace.
            if insideBlock {
                if line == "\t}" { insideBlock = false }
                continue
            }
            guard line.hasPrefix("\t"), !line.hasPrefix("\t\t") else { continue }
            if line.hasSuffix(" = {") {
                insideBlock = true
                continue
            }
            guard let separator = line.range(of: " = ") else { continue }
            let key = line[..<separator.lowerBound].dropFirst()
            let value = String(line[separator.upperBound...])
            switch key {
            case "state": state = state ?? value
            case "pid": pid = Int32(value)
            case "runs": runs = Int(value)
            case "last terminating signal": lastSignal = value
            case "last exit code":
                // "0", "78: EX_CONFIG" or "(never exited)"
                let parts = value.split(separator: ":", maxSplits: 1)
                lastExitCode = parts.first.flatMap { Int($0) }
                if lastExitCode != nil, parts.count == 2 {
                    lastExitName = parts[1].trimmingCharacters(in: .whitespaces)
                }
            default: break
            }
        }
    }
}

/// What launchd said about one label.
public enum ServiceLookup: Equatable, Sendable {
    case loaded(ServiceInfo)
    case notLoaded
    case error(String)
}
