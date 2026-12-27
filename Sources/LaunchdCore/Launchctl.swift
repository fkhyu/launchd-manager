import Darwin
import Foundation

public struct CommandResult: Sendable {
    public let status: Int32
    public let output: String
    public init(status: Int32, output: String) {
        self.status = status
        self.output = output
    }
}

public struct LaunchctlError: LocalizedError, Equatable {
    public let message: String
    public var errorDescription: String? { message }
}

/// Talks to launchd for the current user's GUI session only. Never uses sudo or a shell.
public struct Launchctl: Sendable {
    public typealias Runner = @Sendable ([String]) throws -> CommandResult

    private let run: Runner
    private let domain: String
    private let pollDelay: Duration

    public init(uid: uid_t = getuid(), pollDelay: Duration = .milliseconds(200),
                run: @escaping Runner = Launchctl.runProcess) {
        self.run = run
        self.pollDelay = pollDelay
        domain = "gui/\(uid)"
    }

    // MARK: Reading

    public func lookup(_ label: String) -> ServiceLookup {
        do {
            let result = try run(["print", target(label)])
            if result.status == 0 { return .loaded(ServiceInfo(printOutput: result.output)) }
            if result.status == 113 || result.output.contains("Could not find service") { return .notLoaded }
            return .error(Self.readable(result, action: "read the state of", label: label))
        } catch {
            return .error(error.localizedDescription)
        }
    }

    // MARK: Actions

    /// Loads the plist. RunAtLoad and KeepAlive agents start at once.
    public func start(label: String, plist: URL) throws {
        let result = try run(["bootstrap", domain, plist.path])
        guard result.status != 0 else { return }
        if isDisabled(label) {
            throw LaunchctlError(message: "\(label) is disabled in launchd, so it cannot be started. "
                + "Enable it in Terminal with: launchctl enable \(target(label))")
        }
        throw LaunchctlError(message: Self.readable(result, action: "start", label: label))
    }

    /// Unloads the service, so KeepAlive cannot bring it back. Returns once launchd has let go of it.
    public func stop(label: String) async throws {
        let result = try run(["bootout", target(label)])
        // 3: it was not loaded. 36: launchd is still waiting for the process to exit.
        guard [0, 3, 36, 113].contains(result.status) else {
            throw LaunchctlError(message: Self.readable(result, action: "stop", label: label))
        }
        // launchd allows a job 20 s to exit by default before it kills it.
        for _ in 0..<125 {
            if lookup(label) == .notLoaded { return }
            try await Task.sleep(for: pollDelay)
        }
        throw LaunchctlError(message: "\(label) was told to stop but is still shutting down.")
    }

    /// Ends the current process, if any, and runs the loaded service again.
    public func restart(label: String) throws {
        let result = try run(["kickstart", "-k", target(label)])
        guard result.status == 0 else {
            throw LaunchctlError(message: Self.readable(result, action: "restart", label: label))
        }
    }

    /// Stops the service and moves its plist to the Trash. The script it runs and its log stay.
    /// The file is only touched once launchd has let go of the service.
    public func remove(label: String, plist: URL, trash: (URL) throws -> Void = Launchctl.moveToTrash) async throws {
        try await stop(label: label)
        do {
            try trash(plist)
        } catch {
            throw LaunchctlError(message: "\(label) is stopped, but its plist could not be moved to the Trash. "
                + error.localizedDescription)
        }
    }

    public static func moveToTrash(_ url: URL) throws {
        try FileManager.default.trashItem(at: url, resultingItemURL: nil)
    }

    // MARK: Helpers

    private func target(_ label: String) -> String { "\(domain)/\(label)" }

    private func isDisabled(_ label: String) -> Bool {
        guard let result = try? run(["print-disabled", domain]), result.status == 0 else { return false }
        return result.output.split(separator: "\n").contains {
            let line = $0.trimmingCharacters(in: .whitespaces)
            return line == "\"\(label)\" => disabled" || line == "\"\(label)\" => true"
        }
    }

    static func readable(_ result: CommandResult, action: String, label: String) -> String {
        let reason: String
        switch result.status {
        case 3, 113: reason = "It is not loaded in launchd."
        case 5: reason = "launchd refused the request. The plist may be invalid, or the service may already be loaded."
        case 37: reason = "launchd is already working on it. Try again in a moment."
        case 1, 125, 150: reason = "macOS does not allow this for this service."
        default: reason = "launchctl failed."
        }
        let detail = result.output
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            // This hint would send the user to a root shell, which does not help with user agents.
            .filter { !$0.isEmpty && !$0.hasPrefix("Try re-running the command as root") }
            .joined(separator: " ")
        return "Could not \(action) \(label). \(reason)\n(\(detail.isEmpty ? "exit code \(result.status)" : detail))"
    }

    public static func runProcess(_ arguments: [String]) throws -> CommandResult {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        // Read before waiting: a full pipe would otherwise block launchctl forever.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return CommandResult(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
    }

    /// Path of the program that a process is running now, which changes when a script calls `exec`.
    public static func executablePath(of pid: Int32) -> String? {
        var buffer = [UInt8](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        return length > 0 ? String(decoding: buffer.prefix(Int(length)), as: UTF8.self) : nil
    }
}
