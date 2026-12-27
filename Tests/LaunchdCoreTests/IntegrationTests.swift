import Foundation
import Testing
@testable import LaunchdCore

/// Runs against the real launchd with throwaway agents, stored in a temporary folder and
/// always unloaded afterwards. Off by default: LAUNCHD_INTEGRATION=1 swift test
@Suite(.enabled(if: ProcessInfo.processInfo.environment["LAUNCHD_INTEGRATION"] == "1"))
struct IntegrationTests {
    let launchctl = Launchctl()

    /// Loads an agent with the given settings, runs the checks, then unloads and deletes it.
    private func withAgent(_ settings: [String: Any], _ checks: (AgentPlist, String) async throws -> Void) async throws {
        let label = "local.launchd-manager-test.\(UUID().uuidString)"
        let folder = FileManager.default.temporaryDirectory.appending(path: label)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: "\(label).plist")
        let data = try PropertyListSerialization.data(
            fromPropertyList: settings.merging(["Label": label]) { old, _ in old }, format: .xml, options: 0)
        try data.write(to: url)

        let outcome: Result<Void, any Error>
        do {
            try await checks(AgentPlist(url: url, data: data), label)
            outcome = .success(())
        } catch { outcome = .failure(error) }
        try await launchctl.stop(label: label)
        try FileManager.default.removeItem(at: folder)
        #expect(launchctl.lookup(label) == .notLoaded)
        try outcome.get()
    }

    private func status(_ plist: AgentPlist) -> (AgentStatus, ServiceInfo?) {
        let lookup = launchctl.lookup(plist.label!)
        guard case .loaded(let info) = lookup else { return (.evaluate(plist, lookup, executable: nil), nil) }
        return (.evaluate(plist, lookup, executable: info.pid.flatMap(Launchctl.executablePath)), info)
    }

    private func waitFor(_ title: String, _ plist: AgentPlist) async throws -> ServiceInfo? {
        for _ in 0..<50 {
            let (current, info) = status(plist)
            if current.title == title { return info }
            try await Task.sleep(for: .milliseconds(200))
        }
        Issue.record("Expected \(title), got \(launchctl.lookup(plist.label!))")
        return nil
    }

    @Test func startRestartAndStopAKeepAliveService() async throws {
        try await withAgent(["ProgramArguments": ["/bin/sleep", "600"], "KeepAlive": true]) { plist, label in
            #expect(status(plist).0 == .stopped)

            try launchctl.start(label: label, plist: plist.url)
            let first = try await waitFor("Running", plist)?.pid

            // Starting twice must give an error, not silence.
            #expect(throws: LaunchctlError.self) { try launchctl.start(label: label, plist: plist.url) }

            try launchctl.restart(label: label)
            let second = try await waitFor("Running", plist)?.pid
            #expect(first != nil && second != nil && first != second)

            try await launchctl.stop(label: label)
            #expect(status(plist).0 == .stopped)
            #expect(kill(second ?? 0, 0) == -1, "KeepAlive must not bring it back")

            #expect(throws: LaunchctlError.self) { try launchctl.restart(label: label) }
            try launchctl.start(label: label, plist: plist.url)
            _ = try await waitFor("Running", plist)
        }
    }

    @Test func intervalJobIsIdleBetweenRuns() async throws {
        try await withAgent(["ProgramArguments": ["/usr/bin/true"], "RunAtLoad": true, "StartInterval": 600]) { plist, label in
            try launchctl.start(label: label, plist: plist.url)
            #expect(try await waitFor("Idle", plist)?.pid == nil)
        }
    }

    @Test func failingAndKilledJobsAreFailed() async throws {
        for script in ["exit 78", "kill -9 $$"] {
            try await withAgent(["ProgramArguments": ["/bin/sh", "-c", script], "RunAtLoad": true]) { plist, label in
                try launchctl.start(label: label, plist: plist.url)
                let info = try await waitFor("Failed", plist)
                print("\(script): \(String(describing: info))")
            }
        }
    }

    @Test func startScriptIsWaitingAndThenRunning() async throws {
        let script = "sleep 3; exec /bin/sleep 600"
        try await withAgent(["ProgramArguments": ["/bin/zsh", "-fc", script], "RunAtLoad": true]) { plist, label in
            try launchctl.start(label: label, plist: plist.url)
            let waiting = try await waitFor("Waiting", plist)?.pid
            let running = try await waitFor("Running", plist)?.pid
            #expect(waiting != nil && waiting == running)
        }
    }

    /// A .command file as a user would have it: no #! line, not executable, a space in its path.
    @Test func newServiceRunsACommandFile() async throws {
        let id = UUID().uuidString.lowercased()
        let folder = FileManager.default.temporaryDirectory.appending(path: "lm test \(id)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let script = folder.appending(path: "My Script.command")
        try Data("echo \"$PATH in $PWD\"; sleep 600".utf8).write(to: script)

        let service = NewService(file: script, name: "launchd-manager-test.\(id)")
        let url = try service.create(in: folder, logs: folder, path: "/usr/bin:/bin:/custom")
        let agent = AgentPlist(url: url, data: try Data(contentsOf: url))
        try launchctl.start(label: service.label, plist: url)
        _ = try await waitFor("Running", agent)
        var log = ""
        for _ in 0..<25 where log.isEmpty {
            try await Task.sleep(for: .milliseconds(200))
            log = (try? LogTail.read(agent.logPaths[0])) ?? ""
        }
        try await launchctl.stop(label: service.label)
        #expect(log.contains("/custom in ") && log.contains("lm test \(id)"))
    }
}
