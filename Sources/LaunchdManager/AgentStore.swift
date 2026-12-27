import AppKit
import LaunchdCore
import Observation

struct Agent: Identifiable, Sendable {
    let plist: AgentPlist
    let status: AgentStatus
    let info: ServiceInfo?
    let executable: String?
    let ports: [Int]

    var id: URL { plist.id }
    var isLoaded: Bool { info != nil }

    init(plist: AgentPlist, launchctl: Launchctl) {
        self.plist = plist
        let lookup = plist.label.map(launchctl.lookup) ?? .notLoaded
        if case .loaded(let info) = lookup { self.info = info } else { info = nil }
        executable = info?.pid.flatMap(Launchctl.executablePath)
        ports = info?.pid.map(ListeningPorts.of) ?? []
        status = .evaluate(plist, lookup, executable: executable)
    }
}

enum AgentAction { case start, stop, restart, remove }

@MainActor @Observable
final class AgentStore {
    private(set) var agents: [Agent] = []
    private(set) var busy: Set<URL> = []
    private(set) var errors: [URL: String] = [:]
    private(set) var folderError: String?
    /// Off at every launch, so third-party agents are read-only unless the user unlocks them.
    var allowThirdParty = false

    private let directory = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/LaunchAgents", directoryHint: .isDirectory)
    private let launchctl = Launchctl()
    private var actionCount = 0

    var own: [Agent] { agents.filter(\.plist.isOwn) }
    var thirdParty: [Agent] { agents.filter { !$0.plist.isOwn } }
    var hasFailure: Bool { own.contains { $0.status.isFailed && !busy.contains($0.id) } }

    /// One line that answers "is everything all right?".
    var summary: String {
        let failed = own.filter { $0.status.isFailed && !busy.contains($0.id) }
        if failed.count == 1 { return "\(failed[0].plist.shortName) has failed" }
        if failed.count > 1 { return "\(failed.count) services have failed" }
        let loaded = own.filter(\.isLoaded).count
        if own.isEmpty { return "Services" }
        return loaded == own.count ? "All services on" : "\(loaded) of \(own.count) services on"
    }

    init() {
        // Slow background check for the menu bar icon. Open windows refresh more often themselves.
        Task { [weak self] in
            while let self {
                await self.refresh()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    func canControl(_ agent: Agent) -> Bool {
        agent.plist.label != nil && (agent.plist.isOwn || allowThirdParty)
    }

    /// Other apps' agents can never be removed here, even with "Allow changes" on.
    func canRemove(_ agent: Agent) -> Bool { agent.plist.label != nil && agent.plist.isOwn }

    func refresh() async {
        let startedAt = actionCount
        let result = await Task.detached { [directory, launchctl] in
            Result { try AgentPlist.loadAll(in: directory).map { Agent(plist: $0, launchctl: launchctl) } }
        }.value
        // An action that began or ended meanwhile makes this answer out of date.
        guard startedAt == actionCount else { return }
        switch result {
        case .success(let agents):
            self.agents = agents
            folderError = nil
        case .failure(let error):
            folderError = error.localizedDescription
        }
    }

    func perform(_ action: AgentAction, on agent: Agent) async {
        guard action == .remove ? canRemove(agent) : canControl(agent), let label = agent.plist.label, !busy.contains(agent.id) else { return }
        busy.insert(agent.id)
        errors[agent.id] = nil
        actionCount += 1
        let failure: String? = await Task.detached { [launchctl] in
            do {
                switch action {
                case .start: try launchctl.start(label: label, plist: agent.plist.url)
                case .stop: try await launchctl.stop(label: label)
                case .restart: try launchctl.restart(label: label)
                case .remove: try await launchctl.remove(label: label, plist: agent.plist.url)
                }
                return nil
            } catch {
                return error.localizedDescription
            }
        }.value
        actionCount += 1
        errors[agent.id] = failure
        busy.remove(agent.id)
        await refresh()
    }

    /// Writes the plist and starts the service. Returns a message if that fails.
    func add(_ service: NewService) async -> String? {
        actionCount += 1
        let failure: String? = await Task.detached { [directory, launchctl] in
            do {
                let logs = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Logs")
                let url = try service.create(in: directory, logs: logs, path: ShellPath.current())
                do {
                    try launchctl.start(label: service.label, plist: url)
                } catch {
                    // Leave nothing half-added behind: this file was created a moment ago.
                    try? FileManager.default.removeItem(at: url)
                    throw error
                }
                return nil
            } catch {
                return error.localizedDescription
            }
        }.value
        actionCount += 1
        await refresh()
        return failure
    }

    func openFolder() { NSWorkspace.shared.open(directory) }

    func dismissError(for agent: Agent) { errors[agent.id] = nil }
}
