import Foundation

/// Turns a script or program into a LaunchAgent plist.
public struct NewService: Sendable {
    public enum Schedule: Hashable, Sendable {
        /// Starts at login, and again if it crashes. Finishing normally is not a crash.
        case keepRunning
        case onceAtLogin
        case every(minutes: Int)
    }

    public struct Problem: LocalizedError, Equatable {
        public let message: String
        public var errorDescription: String? { message }
    }

    public let file: URL
    public var name: String
    public var schedule: Schedule

    public init(file: URL, name: String? = nil, schedule: Schedule = .keepRunning) {
        self.file = file
        self.name = name ?? file.deletingPathExtension().lastPathComponent
        self.schedule = schedule
    }

    /// The name in the form used for labels and file names: "Työ skripti" becomes "tyo-skripti".
    public var slug: String {
        name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "[^a-z0-9_.]+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-."))
    }

    public var label: String { "local.\(slug)" }

    /// Where the file is, if macOS protects that place: "on the Desktop", for example. macOS silently stops most background
    /// programs, including the shells, from reading files there, so the service would keep failing.
    public func protectedPlace(home: URL = FileManager.default.homeDirectoryForCurrentUser) -> String? {
        let path = file.resolvingSymlinksInPath().path
        let home = home.resolvingSymlinksInPath().path
        let places = [
            ("\(home)/Desktop/", "on the Desktop"),
            ("\(home)/Documents/", "in Documents"),
            ("\(home)/Downloads/", "in Downloads"),
            ("\(home)/Library/Mobile Documents/", "in iCloud Drive"),
            ("/Volumes/", "on an external or network drive"),
        ]
        return places.first { path.hasPrefix($0.0) }?.1
    }

    /// How launchd should run the file.
    public func command() throws -> [String] {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory) else {
            throw Problem(message: "The file no longer exists.")
        }
        guard !isDirectory.boolValue else {
            throw Problem(message: "Choose a script or a command-line program. "
                + "To open an app at login, use Login Items in System Settings.")
        }
        guard let handle = try? FileHandle(forReadingFrom: file) else {
            throw Problem(message: "The file cannot be read.")
        }
        defer { try? handle.close() }
        let start = (try? handle.read(upToCount: 512)) ?? Data()
        let isExecutable = FileManager.default.isExecutableFile(atPath: file.path)

        if start.contains(0) {  // a compiled program
            guard isExecutable else { throw Problem(message: "This file is not a script or a program.") }
            return [file.path]
        }
        let firstLine = String(decoding: start, as: UTF8.self).split(whereSeparator: \.isNewline).first ?? ""
        if firstLine.hasPrefix("#!") {
            if isExecutable { return [file.path] }
            let interpreter = firstLine.dropFirst(2).split(separator: " ").map(String.init)
            if !interpreter.isEmpty { return interpreter + [file.path] }
        }
        // Without a #! line launchd cannot run a script by itself.
        switch file.pathExtension.lowercased() {
        case "command", "zsh", "tool": return ["/bin/zsh", file.path]
        case "sh": return ["/bin/sh", file.path]
        case "bash": return ["/bin/bash", file.path]
        case "py": return ["/usr/bin/env", "python3", file.path]
        case "js", "mjs": return ["/usr/bin/env", "node", file.path]
        case "rb": return ["/usr/bin/env", "ruby", file.path]
        default:
            if isExecutable { return ["/bin/zsh", file.path] }
            throw Problem(message: "This does not look like a script. Add a first line such as #!/bin/zsh to it.")
        }
    }

    /// - Parameter path: value for PATH. launchd's own default lacks Homebrew and similar folders.
    func plist(path: String, logs: URL) throws -> [String: Any] {
        let log = logs.appending(path: "\(slug).log").path
        var plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": try command(),
            "WorkingDirectory": file.deletingLastPathComponent().path,
            "EnvironmentVariables": ["PATH": path],
            "RunAtLoad": true,
            "StandardOutPath": log,
            "StandardErrorPath": log,
        ]
        switch schedule {
        case .keepRunning: plist["KeepAlive"] = ["SuccessfulExit": false]
        case .onceAtLogin: break
        case .every(let minutes): plist["StartInterval"] = max(1, minutes) * 60
        }
        return plist
    }

    /// Writes the plist and returns its location. Never replaces an existing file or label.
    public func create(in agents: URL, logs: URL, path: String) throws -> URL {
        guard !slug.isEmpty else { throw Problem(message: "Give the service a name with letters or numbers.") }
        let url = agents.appending(path: "\(label).plist")
        let labels = ((try? AgentPlist.loadAll(in: agents)) ?? []).compactMap(\.label)
        guard !labels.contains(label), !FileManager.default.fileExists(atPath: url.path) else {
            throw Problem(message: "There is already a service called \(slug). Choose another name.")
        }
        let data = try PropertyListSerialization.data(
            fromPropertyList: plist(path: path, logs: logs), format: .xml, options: 0)
        try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        try data.write(to: url, options: .withoutOverwriting)
        return url
    }
}

public enum ShellPath {
    static let fallback = "/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

    /// PATH as the user has it in Terminal, so a script finds the same tools there and here.
    public static func current(
        shell: String = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh", timeout: TimeInterval = 4
    ) -> String {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-l", "-i", "-c", "/usr/bin/env"]
        // Start clean, as Terminal does: this app may have inherited folders that only exist for now.
        process.environment = [
            "HOME": NSHomeDirectory(), "USER": NSUserName(), "LOGNAME": NSUserName(), "SHELL": shell,
            "TERM": "dumb", "TMPDIR": NSTemporaryDirectory(), "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return fallback }
        // A shell start-up file may wait for something that never comes.
        let timer = DispatchSource.makeTimerSource(queue: .global())
        timer.schedule(deadline: .now() + timeout)
        timer.setEventHandler { kill(process.processIdentifier, SIGKILL) }
        timer.resume()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        timer.cancel()
        return parse(output) ?? fallback
    }

    static func parse(_ output: String) -> String? {
        guard let line = output.split(separator: "\n").last(where: { $0.hasPrefix("PATH=/") }) else { return nil }
        var folders: [Substring] = []
        for folder in line.dropFirst(5).split(separator: ":") where !folders.contains(folder) {
            folders.append(folder)
        }
        return folders.joined(separator: ":")
    }
}
