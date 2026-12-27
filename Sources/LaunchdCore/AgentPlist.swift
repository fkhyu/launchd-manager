import Foundation

/// The parts of a LaunchAgent plist that this app shows or needs.
public struct AgentPlist: Identifiable, Hashable, Sendable {
    public let url: URL
    /// nil when the file is empty, unreadable or has no Label. launchd cannot load such a file.
    public let label: String?
    public var command: [String] = []
    public var workingDirectory: String?
    public var standardOutPath: String?
    public var standardErrorPath: String?
    public var startInterval: Int?
    public var hasCalendarSchedule = false
    public var watchesPaths = false
    public var keepAlive = false
    public var runAtLoad = false

    public var id: URL { url }
    public var displayName: String { label ?? url.deletingPathExtension().lastPathComponent }
    /// The name without the `local.` prefix, which says nothing in a list of the user's own agents.
    public var shortName: String { isOwn ? String(displayName.dropFirst("local.".count)) : displayName }
    /// The user's own agents are recognised by their `local.` prefix.
    public var isOwn: Bool { displayName.hasPrefix("local.") }

    /// Log files without duplicates: many agents send both streams to one file.
    public var logPaths: [String] {
        var paths: [String] = []
        for path in [standardOutPath, standardErrorPath].compactMap({ $0 }) where !paths.contains(path) {
            paths.append(path)
        }
        return paths
    }

    /// When launchd runs the agent, in words.
    public var schedule: String {
        var parts: [String] = []
        if let startInterval { parts.append("every \(Self.describe(seconds: startInterval))") }
        if hasCalendarSchedule { parts.append("at set times") }
        if watchesPaths { parts.append("when watched files change") }
        if keepAlive { parts.append("kept alive") }
        if runAtLoad { parts.append("at login") }
        return parts.isEmpty ? "on demand" : parts.joined(separator: ", ")
    }

    /// True for jobs that are expected to exit and sit idle until their next run.
    public var isPeriodic: Bool { startInterval != nil || hasCalendarSchedule || watchesPaths }

    /// True for `sh -c "…; exec program"` agents. While such a job's process is still the shell,
    /// the script has not yet handed over to the real program (for example, it waits for a port).
    public var handsOverWithExec: Bool {
        guard command.count >= 3, Self.isShell(command[0]),
              command[1].hasPrefix("-"), command[1].contains("c") else { return false }
        return command[2].range(of: #"(^|[;&|\s])exec\s+[^\s<>&\d]"#, options: .regularExpression) != nil
    }

    public static func isShell(_ path: String) -> Bool {
        ["sh", "bash", "zsh", "dash", "ksh"].contains((path as NSString).lastPathComponent)
    }

    static func describe(seconds: Int) -> String {
        if seconds >= 3600, seconds % 3600 == 0 { return seconds == 3600 ? "hour" : "\(seconds / 3600) h" }
        if seconds >= 60, seconds % 60 == 0 { return seconds == 60 ? "minute" : "\(seconds / 60) min" }
        return "\(seconds) s"
    }
}

extension AgentPlist {
    public init(url: URL, data: Data) {
        self.url = url
        let object = try? PropertyListSerialization.propertyList(from: data, format: nil)
        guard let plist = object as? [String: Any], let label = plist["Label"] as? String, !label.isEmpty else {
            self.label = nil
            return
        }
        self.label = label
        // Program is the executable; ProgramArguments then only supplies argv.
        let arguments = plist["ProgramArguments"] as? [String] ?? []
        if let program = plist["Program"] as? String {
            command = [program] + arguments.dropFirst()
        } else {
            command = arguments
        }
        workingDirectory = plist["WorkingDirectory"] as? String
        standardOutPath = plist["StandardOutPath"] as? String
        standardErrorPath = plist["StandardErrorPath"] as? String
        startInterval = plist["StartInterval"] as? Int
        hasCalendarSchedule = plist["StartCalendarInterval"] != nil
        watchesPaths = plist["WatchPaths"] != nil || plist["QueueDirectories"] != nil
        // KeepAlive is either a boolean or a dictionary of conditions.
        keepAlive = plist["KeepAlive"] as? Bool ?? (plist["KeepAlive"] is [String: Any])
        runAtLoad = plist["RunAtLoad"] as? Bool ?? false
    }

    /// Reads every plist in a folder: own agents first, then by name.
    public static func loadAll(in directory: URL) throws -> [AgentPlist] {
        try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "plist" }
            .map { AgentPlist(url: $0, data: (try? Data(contentsOf: $0)) ?? Data()) }
            .sorted { ($0.isOwn ? 0 : 1, $0.displayName) < ($1.isOwn ? 0 : 1, $1.displayName) }
    }
}
