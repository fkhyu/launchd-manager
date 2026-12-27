import Foundation

public enum AgentStatus: Equatable, Sendable {
    case running
    /// The process is up, but its start script has not handed over to the real program yet.
    case waiting
    /// Loaded and healthy, but with nothing to run right now.
    case idle(String)
    case failed(String)
    case stopped
    /// The plist does not describe a job.
    case invalid
    /// launchctl gave an answer that this app does not understand.
    case unknown(String)

    public var title: String {
        switch self {
        case .running: "Running"
        case .waiting: "Waiting"
        case .idle: "Idle"
        case .failed: "Failed"
        case .stopped: "Stopped"
        case .invalid: "Empty plist"
        case .unknown: "Unknown"
        }
    }

    public var explanation: String? {
        switch self {
        case .running: nil
        case .waiting: "The start script is still running and has not started its program yet. It may be waiting for something, such as a busy port."
        case .stopped: "Not loaded in launchd."
        case .invalid: "This file has no Label, so launchd cannot load it."
        case .idle(let text), .failed(let text), .unknown(let text): text
        }
    }

    public var isFailed: Bool { if case .failed = self { true } else { false } }

    /// - Parameter executable: path of the program that the service's PID is running now.
    public static func evaluate(_ plist: AgentPlist, _ lookup: ServiceLookup, executable: String?) -> AgentStatus {
        guard plist.label != nil else { return .invalid }
        let info: ServiceInfo
        switch lookup {
        case .notLoaded: return .stopped
        case .error(let message): return .unknown(message)
        case .loaded(let loaded): info = loaded
        }

        if info.pid != nil {
            if plist.handsOverWithExec, let executable, AgentPlist.isShell(executable) { return .waiting }
            return .running
        }
        guard let state = info.state else { return .unknown("launchctl did not report a state.") }

        let next = nextRun(plist, state: state)
        if let signal = info.lastSignal {
            return .failed("The last run was ended by a signal (\(signal)). \(next)")
        }
        if let code = info.lastExitCode, code != 0 {
            let name = info.lastExitName.map { ", \($0)" } ?? ""
            return .failed("The last run exited with code \(code)\(name). \(next)")
        }
        return .idle((info.lastExitCode == nil ? "Has not finished a run yet. " : "The last run succeeded. ") + next)
    }

    private static func nextRun(_ plist: AgentPlist, state: String) -> String {
        if state == "spawn scheduled" { return "launchd will start it again shortly." }
        if plist.isPeriodic { return "Runs \(plist.schedule)." }
        return "launchd has no new run planned."
    }
}
