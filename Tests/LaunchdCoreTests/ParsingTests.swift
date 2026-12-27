import Foundation
import Testing
@testable import LaunchdCore

private func plist(_ content: [String: Any], file: String = "local.test.plist") throws -> AgentPlist {
    let data = try PropertyListSerialization.data(fromPropertyList: content, format: .xml, options: 0)
    return AgentPlist(url: URL(fileURLWithPath: "/agents/\(file)"), data: data)
}

/// Shortened from real `launchctl print` output on macOS 27.3.
private func printOutput(_ fields: String, arguments: String = "\t\t/bin/zsh") -> String {
    """
    gui/501/local.test = {
    \tactive count = 1
    \(fields)

    \targuments = {
    \(arguments)
    \t}

    \tresource coalition = {
    \t\tID = 70510
    \t\tstate = active
    \t\tpid = 999
    \t}

    \tjob state = exited
    }
    """
}

@Suite struct PlistTests {
    @Test func readsTheFieldsOfALongRunningAgent() throws {
        let agent = try plist([
            "Label": "local.test", "ProgramArguments": ["/usr/bin/python3", "server.py"],
            "KeepAlive": ["SuccessfulExit": false], "RunAtLoad": true,
            "StandardOutPath": "/tmp/a.log", "StandardErrorPath": "/tmp/a.log",
        ])
        #expect(agent.command == ["/usr/bin/python3", "server.py"])
        #expect(agent.keepAlive && agent.runAtLoad && agent.isOwn && !agent.isPeriodic)
        #expect(agent.logPaths == ["/tmp/a.log"])
        #expect(agent.schedule == "kept alive, at login")
        #expect(agent.shortName == "test")
    }

    @Test func programReplacesTheFirstArgument() throws {
        let agent = try plist(["Label": "com.x", "Program": "/opt/steamclean", "ProgramArguments": ["name", "Public"]])
        #expect(agent.command == ["/opt/steamclean", "Public"])
        #expect(!agent.isOwn && agent.shortName == "com.x")
    }

    @Test func keepAliveFalseIsOff() throws {
        #expect(try !plist(["Label": "local.test", "KeepAlive": false]).keepAlive)
    }

    @Test func intervalJobHasOnlyAnErrorLog() throws {
        let agent = try plist(["Label": "local.test", "StartInterval": 10, "StandardErrorPath": "/tmp/e"])
        #expect(agent.schedule == "every 10 s")
        #expect(agent.logPaths == ["/tmp/e"])
    }

    @Test func emptyAndBrokenFilesAreInvalidButStillListed() throws {
        let empty = try plist([:], file: "com.google.keystone.agent.plist")
        #expect(empty.label == nil && empty.displayName == "com.google.keystone.agent")
        let broken = AgentPlist(url: URL(fileURLWithPath: "/agents/x.plist"), data: Data("nope".utf8))
        #expect(AgentStatus.evaluate(broken, .notLoaded, executable: nil) == .invalid)
    }

    @Test func recognisesScriptsThatEndInExec() throws {
        func handsOver(_ script: String) throws -> Bool {
            try plist(["Label": "local.test", "ProgramArguments": ["/bin/zsh", "-fc", script]]).handsOverWithExec
        }
        #expect(try handsOver("while busy; do sleep 10; done; exec node server.js"))
        #expect(try !handsOver("while true; do work; done"))
        #expect(try !handsOver("exec >/dev/null; while true; do work; done"))
        #expect(try !handsOver("exec 2>&1; work"))
    }

    @Test func ownAgentsComeFirst() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["com.a.plist", "local.z.plist", "local.b.plist", "notes.txt"] {
            try Data().write(to: folder.appending(path: name))
        }
        #expect(try AgentPlist.loadAll(in: folder).map(\.displayName) == ["local.b", "local.z", "com.a"])
    }
}

@Suite struct PrintOutputTests {
    @Test func ignoresNestedFields() {
        let info = ServiceInfo(printOutput: printOutput("\tstate = not running\n\truns = 63774\n\tlast exit code = 0"))
        #expect(info == ServiceInfo(state: "not running", lastExitCode: 0, runs: 63774))
    }

    @Test func readsARunningService() {
        let info = ServiceInfo(printOutput: printOutput("\tstate = running\n\tpid = 1466\n\tlast exit code = (never exited)"))
        #expect(info == ServiceInfo(state: "running", pid: 1466))
    }

    @Test func readsNamedExitCodes() {
        let info = ServiceInfo(printOutput: printOutput("\tstate = spawn scheduled\n\tlast exit code = 78: EX_CONFIG"))
        #expect(info.lastExitCode == 78 && info.lastExitName == "EX_CONFIG")
    }

    @Test func argumentsCannotPretendToBeFields() {
        let info = ServiceInfo(printOutput: printOutput("\tstate = running", arguments: "\t\t/bin/zsh\n\tstate = fake\n\tpid = 5"))
        #expect(info == ServiceInfo(state: "running"))
    }

    @Test func unrecognisedOutputIsUnknownNotStopped() throws {
        let agent = try plist(["Label": "local.test"])
        let status = AgentStatus.evaluate(agent, .loaded(ServiceInfo(printOutput: "new format")), executable: nil)
        #expect(status.title == "Unknown")
    }
}

@Suite struct StatusTests {
    private func title(_ content: [String: Any], _ info: ServiceInfo, executable: String? = nil) throws -> String {
        let agent = try plist(content.merging(["Label": "local.test"]) { old, _ in old })
        return AgentStatus.evaluate(agent, .loaded(info), executable: executable).title
    }

    @Test func intervalJobBetweenRunsIsIdle() throws {
        #expect(try title(["StartInterval": 10], ServiceInfo(state: "not running", lastExitCode: 0)) == "Idle")
        #expect(try title(["StartInterval": 3600], ServiceInfo(state: "not running")) == "Idle")
        #expect(try title(["StartInterval": 10], ServiceInfo(state: "not running", lastExitCode: 1)) == "Failed")
    }

    @Test func crashLoopIsFailedUntilItRunsAgain() throws {
        let keepAlive = ["KeepAlive": true]
        #expect(try title(keepAlive, ServiceInfo(state: "spawn scheduled", lastExitCode: 1)) == "Failed")
        #expect(try title(keepAlive, ServiceInfo(state: "not running", lastSignal: "Killed: 9")) == "Failed")
        #expect(try title(keepAlive, ServiceInfo(state: "running", pid: 5, lastExitCode: 1)) == "Running")
    }

    @Test func startScriptIsWaitingUntilItExecs() throws {
        let content = ["ProgramArguments": ["/bin/zsh", "-fc", "while busy; do sleep 10; done; exec node x"]]
        let info = ServiceInfo(state: "running", pid: 5)
        #expect(try title(content, info, executable: "/bin/zsh") == "Waiting")
        #expect(try title(content, info, executable: "/opt/homebrew/bin/node") == "Running")
        #expect(try title(content, info, executable: nil) == "Running")
    }
}

@Suite struct LaunchctlTests {
    @Test func missingServiceIsNotLoadedButOtherErrorsAreNot() {
        let missing = Launchctl(uid: 501) { _ in CommandResult(status: 113, output: "Could not find service") }
        #expect(missing.lookup("a") == .notLoaded)
        let broken = Launchctl(uid: 501) { _ in CommandResult(status: 1, output: "odd") }
        guard case .error = broken.lookup("a") else { Issue.record("expected an error"); return }
    }

    @Test func pathsWithSpacesAndQuotesStayOneArgument() throws {
        let path = "/agents/it's \"odd\"; rm.plist"
        let launchctl = Launchctl(uid: 501) { arguments in
            #expect(arguments == ["bootstrap", "gui/501", path])
            return CommandResult(status: 0, output: "")
        }
        try launchctl.start(label: "a", plist: URL(fileURLWithPath: path))
    }

    @Test func disabledServiceGetsAHelpfulError() {
        let launchctl = Launchctl(uid: 501) { arguments in
            arguments[0] == "print-disabled"
                ? CommandResult(status: 0, output: "disabled services = {\n\t\t\"local.a\" => disabled\n}")
                : CommandResult(status: 5, output: "Bootstrap failed: 5: Input/output error")
        }
        let error = #expect(throws: LaunchctlError.self) {
            try launchctl.start(label: "local.a", plist: URL(fileURLWithPath: "/a.plist"))
        }
        #expect(error?.message.contains("launchctl enable gui/501/local.a") == true)
    }

    @Test func removeTrashesThePlistOnlyAfterStopping() async throws {
        let plist = URL(fileURLWithPath: "/agents/local.a.plist")
        var trashed: [URL] = []
        let stopped = Launchctl(uid: 501) { _ in CommandResult(status: 113, output: "") }
        try await stopped.remove(label: "local.a", plist: plist) { trashed.append($0) }
        #expect(trashed == [plist])

        trashed = []
        let refuses = Launchctl(uid: 501) { _ in CommandResult(status: 1, output: "Not permitted") }
        await #expect(throws: LaunchctlError.self) {
            try await refuses.remove(label: "local.a", plist: plist) { trashed.append($0) }
        }
        #expect(trashed.isEmpty)
    }

    @Test func errorsAreReadable() {
        let text = Launchctl.readable(
            CommandResult(status: 5, output: "Bootstrap failed: 5: Input/output error\nTry re-running the command as root for richer errors.\n"),
            action: "start", label: "local.a")
        #expect(text.hasPrefix("Could not start local.a. launchd refused the request."))
        #expect(text.contains("Input/output error") && !text.contains("root"))
    }
}

@Suite struct LogTailTests {
    private func tail(_ content: String, maxBytes: UInt64 = 1000, maxLines: Int = 100) throws -> String {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).log")
        try Data(content.utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        return try LogTail.read(url.path, maxBytes: maxBytes, maxLines: maxLines)
    }

    @Test func keepsOnlyTheEnd() throws {
        #expect(try tail("one\ntwo\nthree\n", maxLines: 2) == "two\nthree")
        #expect(try tail("ääää\nlast\n", maxBytes: 8) == "last")
    }

    @Test func removesColourCodes() throws {
        #expect(try tail("\u{1B}[32m✓\u{1B}[0m Ready\n") == "✓ Ready")
    }

    @Test func emptyMissingAndSpecialFiles() throws {
        #expect(try tail("") == "")
        #expect(try LogTail.read("/dev/null") == "")
        #expect(throws: (any Error).self) { try LogTail.read("/no/such/file") }
    }
}
