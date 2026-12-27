import LaunchdCore
import SwiftUI

struct AgentListView: View {
    @Bindable var store: AgentStore
    @State private var expanded: URL?

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    if let error = store.folderError {
                        Label("Could not read ~/Library/LaunchAgents. \(error)", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                    header("My services")
                    if store.own.isEmpty {
                        Text("No agents whose name starts with “local.”").foregroundStyle(.secondary).padding(8)
                    }
                    ForEach(store.own) { row($0) }

                    if !store.thirdParty.isEmpty {
                        HStack {
                            header("Third-party")
                            Spacer()
                            Toggle(isOn: $store.allowThirdParty) {
                                Label("Allow changes", systemImage: store.allowThirdParty ? "lock.open" : "lock")
                            }
                            .toggleStyle(.switch)
                            .controlSize(.mini)
                            .font(.caption)
                            .help("Installed by other apps, so read-only unless you turn this on. Resets when the app quits.")
                        }
                        .padding(.top, 12)
                        ForEach(store.thirdParty) { row($0) }
                    }
                }
                .padding(12)
            }
            Divider()
            HStack {
                Button("Open LaunchAgents Folder") {
                    NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser
                        .appending(path: "Library/LaunchAgents", directoryHint: .isDirectory))
                }
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
                    .help("Quits this app only. Your services keep running.")
            }
            .controlSize(.small)
            .padding(10)
        }
        .task {
            while !Task.isCancelled {
                await store.refresh()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func header(_ title: String) -> some View {
        Text(title).font(.headline).foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
    }

    private func row(_ agent: Agent) -> some View {
        AgentRow(store: store, agent: agent, isExpanded: Binding(
            get: { expanded == agent.id },
            set: { expanded = $0 ? agent.id : nil }))
    }
}

struct AgentRow: View {
    let store: AgentStore
    let agent: Agent
    @Binding var isExpanded: Bool
    @Environment(\.openWindow) private var openWindow

    private var plist: AgentPlist { agent.plist }
    private var isBusy: Bool { store.busy.contains(agent.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button { isExpanded.toggle() } label: { summary }
                    .buttonStyle(.plain)
                    .accessibilityHint(isExpanded ? "Hides details" : "Shows details")
                if store.canControl(agent) { controls }
            }
            if let error = store.errors[agent.id] {
                HStack(alignment: .top) {
                    Text(error).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Dismiss", systemImage: "xmark") { store.dismissError(for: agent) }
                        .labelStyle(.iconOnly).buttonStyle(.plain)
                }
                .font(.caption)
                .foregroundStyle(.red)
            }
            if isExpanded { details }
        }
        .padding(10)
        .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 8))
    }

    private var summary: some View {
        HStack(spacing: 10) {
            Image(systemName: isBusy ? "ellipsis" : agent.status.symbol)
                .foregroundStyle(isBusy ? .secondary : agent.status.color)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(plist.displayName).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption2).foregroundStyle(.tertiary)
                .rotationEffect(.degrees(isExpanded ? 90 : 0))
        }
        .contentShape(.rect)
    }

    private var subtitle: String {
        // launchd can take 10 s to start a job again. Its state in between looks like a failure.
        if isBusy { return "Working…" }
        var parts = [agent.status.title]
        if let pid = agent.info?.pid { parts.append("PID \(String(pid))") }
        if let code = agent.info?.lastExitCode { parts.append("last exit \(code)") }
        if plist.isPeriodic { parts.append(plist.schedule) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder private var controls: some View {
        if isBusy {
            ProgressView().controlSize(.small)
        } else {
            HStack(spacing: 4) {
                if agent.isLoaded {
                    let runsNow = agent.info?.pid != nil
                    action(runsNow ? "Restart" : "Run now", runsNow ? "arrow.clockwise" : "play.fill", .restart,
                           help: runsNow ? "Restart" : "Run once now")
                    action("Stop", "stop.fill", .stop,
                           help: plist.runAtLoad ? "Stop until you start it again or log in next time" : "Stop and unload")
                } else {
                    action("Start", "play.fill", .start, help: "Load and start")
                }
            }
        }
    }

    private func action(_ title: String, _ symbol: String, _ action: AgentAction, help: String) -> some View {
        Button("\(title) \(plist.displayName)", systemImage: symbol) {
            Task { await store.perform(action, on: agent) }
        }
        .labelStyle(.iconOnly)
        .help(help)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !isBusy, let text = agent.status.explanation {
                Text(text).font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 4) {
                field("Runs", plist.command.joined(separator: " "), monospaced: true)
                field("Program now", agent.executable, monospaced: true)
                field("Folder", plist.workingDirectory, monospaced: true)
                if plist.label != nil { field("When", plist.schedule) }
                field("PID", agent.info?.pid.map { String($0) })
                field("Last exit", lastExit)
                field("Run count", agent.info?.runs.map { String($0) })
            }
            .font(.caption)
            HStack {
                if !plist.logPaths.isEmpty {
                    Button("View Log") {
                        openWindow(id: "log", value: LogRequest(name: plist.displayName, paths: plist.logPaths))
                        NSApp.activate()
                    }
                }
                Button("Show Plist in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([plist.url])
                }
            }
            .controlSize(.small)
        }
        .padding(.leading, 28)
    }

    private var lastExit: String? {
        guard let info = agent.info else { return nil }
        if let signal = info.lastSignal { return "Signal \(signal)" }
        guard let code = info.lastExitCode else { return "Has not exited yet" }
        return "\(code)" + (info.lastExitName.map { " (\($0))" } ?? "")
    }

    @ViewBuilder private func field(_ name: String, _ value: String?, monospaced: Bool = false) -> some View {
        if let value, !value.isEmpty {
            GridRow {
                Text(name).foregroundStyle(.secondary)
                Text(value)
                    .monospaced(monospaced)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private extension AgentStatus {
    var symbol: String {
        switch self {
        case .running: "circle.fill"
        case .waiting: "hourglass"
        case .idle: "moon.zzz.fill"
        case .failed: "exclamationmark.triangle.fill"
        case .stopped: "stop.circle"
        case .invalid: "doc"
        case .unknown: "questionmark.circle"
        }
    }

    var color: Color {
        switch self {
        case .running: .green
        case .waiting: .orange
        case .idle: .blue
        case .failed: .red
        case .stopped, .invalid, .unknown: .secondary
        }
    }
}
