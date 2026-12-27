import Foundation
import Testing
@testable import LaunchdCore

@Suite struct NewServiceTests {
    private func withFolder(_ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "new service \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(folder)
    }

    private func file(_ name: String, _ content: String, executable: Bool = false, in folder: URL) throws -> URL {
        let url = folder.appending(path: name)
        try Data(content.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: executable ? 0o755 : 0o644], ofItemAtPath: url.path)
        return url
    }

    @Test func labelsAreSafe() {
        func label(_ name: String) -> String { NewService(file: URL(fileURLWithPath: "/x"), name: name).label }
        #expect(label("Start Server") == "local.start-server")
        #expect(label("Työ skripti!") == "local.tyo-skripti")
        #expect(label("../../evil/name") == "local.evil-name")
        #expect(NewService(file: URL(fileURLWithPath: "/x"), name: " … ").slug.isEmpty)
    }

    @Test func knowsWhichPlacesMacOSProtects() {
        func place(_ path: String) -> String? {
            NewService(file: URL(fileURLWithPath: path)).protectedPlace(home: URL(fileURLWithPath: "/Users/me"))
        }
        #expect(place("/Users/me/Desktop/app/Start.command") == "on the Desktop")
        #expect(place("/Users/me/Downloads/x.sh") == "in Downloads")
        #expect(place("/Volumes/USB/x.sh") == "on an external or network drive")
        #expect(place("/Users/me/Desktop tools/x.sh") == nil)
        #expect(place("/Users/me/bin/x.sh") == nil)
    }

    @Test func picksHowToRunAFile() throws {
        try withFolder { folder in
            func command(_ name: String, _ content: String, executable: Bool = false) throws -> [String] {
                let url = try file(name, content, executable: executable, in: folder)
                return try NewService(file: url).command().map { $0 == url.path ? "FILE" : $0 }
            }
            func expect(_ actual: [String], _ expected: [String]) { #expect(actual == expected) }
            try expect(command("a.command", "#!/bin/bash\necho", executable: true), ["FILE"])
            try expect(command("b.command", "#!/usr/bin/env node\nx"), ["/usr/bin/env", "node", "FILE"])
            try expect(command("c.command", "echo hi", executable: true), ["/bin/zsh", "FILE"])
            try expect(command("d.py", "print(1)"), ["/usr/bin/env", "python3", "FILE"])
            try expect(command("e", "\u{0}binary", executable: true), ["FILE"])
            #expect(throws: NewService.Problem.self) { try command("f.txt", "shopping list") }
            #expect(throws: NewService.Problem.self) { try command("g.png", "\u{0}image") }
            #expect(throws: NewService.Problem.self) { try NewService(file: folder).command() }
        }
    }

    @Test func createsAPlistThatTheAppReadsBack() throws {
        try withFolder { folder in
            let script = try file("Sync.command", "echo", in: folder)
            let agents = folder.appending(path: "agents"), logs = folder.appending(path: "logs")
            let url = try NewService(file: script, schedule: .every(minutes: 15)).create(in: agents, logs: logs, path: "/bin")
            let agent = try #require(try AgentPlist.loadAll(in: agents).first)
            #expect(agent.url.lastPathComponent == url.lastPathComponent && agent.label == "local.sync")
            #expect(agent.startInterval == 900 && agent.runAtLoad && !agent.keepAlive && agent.isOwn)
            #expect(agent.workingDirectory == folder.path)
            #expect(agent.logPaths == [logs.appending(path: "sync.log").path])
        }
    }

    @Test func neverReplacesAnExistingService() throws {
        try withFolder { folder in
            let script = try file("a.command", "echo", in: folder)
            // Same label in a differently named file.
            let existing = try PropertyListSerialization.data(fromPropertyList: ["Label": "local.a"], format: .xml, options: 0)
            let other = folder.appending(path: "other.plist")
            try existing.write(to: other)
            #expect(throws: NewService.Problem.self) { try NewService(file: script).create(in: folder, logs: folder, path: "/bin") }
            let after = try Data(contentsOf: other)
            #expect(after == existing)
            #expect(!FileManager.default.fileExists(atPath: folder.appending(path: "local.a.plist").path))
        }
    }

    @Test func readsPathFromNoisyShellOutput() {
        #expect(ShellPath.parse("Welcome!\nPATH=/opt/x:/bin:/opt/x\nHOME=/Users/a") == "/opt/x:/bin")
        #expect(ShellPath.parse("nothing") == nil)
        #expect(ShellPath.current(shell: "/no/such/shell") == ShellPath.fallback)
    }
}
