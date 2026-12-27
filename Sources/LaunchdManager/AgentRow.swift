import LaunchdCore
import SwiftUI

struct AgentRow: View {
    let store: AgentStore
    let agent: Agent
    let isExpanded: Bool
    let toggle: () -> Void
    @State private var isHovered = false
    @State private var asksToRemove = false

    private var plist: AgentPlist { agent.plist }
    private var isBusy: Bool { store.busy.contains(agent.id) }
    /// launchd can take 10 s to start a job again. Its state in between looks like a failure.
    private var stateText: String { isBusy ? "Working…" : agent.status.title }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            summary
            if let error = store.errors[agent.id] { errorText(error) }
            if isExpanded { details.transition(.opacity) }
        }
        .onChange(of: isExpanded) { asksToRemove = false }
        .background(.primary.opacity(isExpanded ? 0.06 : isHovered ? 0.04 : 0),
                    in: .rect(cornerRadius: 11, style: .continuous))
        .onHover { isHovered = $0 }
    }

    // MARK: One line

    private var summary: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                StatusDot(status: agent.status, isBusy: isBusy)
                Text(plist.shortName)
                    .font(.system(size: plist.isOwn ? 13 : 12, weight: plist.isOwn ? .medium : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 8)
                if !showsQuickActions {
                    Text(trailingText)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(agent.status.isFailed && !isBusy ? Color.red : Color.quiet)
                        .fixedSize()
                }
            }
            .padding(.horizontal, 10)
            .padding(.trailing, showsQuickActions ? 52 : 0)
            .frame(height: 34)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(tooltip)
        .accessibilityLabel(spokenLabel)
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
        .overlay(alignment: .trailing) {
            if showsQuickActions { quickActions.padding(.trailing, 6) }
        }
        .onRightClick(openInBrowser)
        .accessibilityAction(named: "Open in Browser", openInBrowser)
    }

    /// The green dot already says that a service is running, so its ports take the place of the word:
    /// "3000", or "3000, 3001 +2" when there are many. The tooltip lists them all.
    private var trailingText: String {
        guard !isBusy, agent.status == .running else { return stateText }
        let rest = agent.ports.count - 2
        return agent.ports.prefix(2).map(String.init).joined(separator: ", ") + (rest > 0 ? " +\(rest)" : "")
    }

    private var actions: [ActionItem] {
        guard store.canControl(agent), !isBusy else { return [] }
        guard agent.isLoaded else {
            return [ActionItem(title: "Start", symbol: "play.fill", action: .start, help: "Load and start")]
        }
        let isRunning = agent.info?.pid != nil
        return [
            isRunning
                ? ActionItem(title: "Restart", symbol: "arrow.clockwise", action: .restart, help: "Restart")
                : ActionItem(title: "Run now", symbol: "play.fill", action: .restart, help: "Run once now"),
            ActionItem(title: "Stop", symbol: "stop.fill", action: .stop,
                       help: plist.runAtLoad ? "Stop until you start it again or log in next time" : "Stop and unload"),
        ]
    }

    /// The details have the same actions with labels, so this shortcut can stay hover-only.
    private var showsQuickActions: Bool { isHovered && !isExpanded && !actions.isEmpty }

    private var quickActions: some View {
        HStack(spacing: 0) {
            ForEach(actions) { item in
                IconButton(title: "\(item.title) \(plist.displayName)", symbol: item.symbol, help: item.help) {
                    perform(item)
                }
            }
        }
    }

    private var tooltip: String {
        var lines = [plist.displayName]
        for port in agent.ports { lines.append("Port \(port)") }
        if !agent.ports.isEmpty { lines.append("Right-click to open in browser") }
        return lines.joined(separator: "\n")
    }

    private var spokenLabel: String {
        var parts = [plist.displayName, stateText]
        for port in agent.ports { parts.append("port \(port)") }
        return parts.joined(separator: ", ")
    }

    private func openInBrowser() {
        let ports = agent.ports
        Task {
            if let url = await WebAddress.find(ports: ports) {
                NSWorkspace.shared.open(url)
            } else {
                NSSound.beep()  // not a web app, or not running
            }
        }
    }

    private func perform(_ item: ActionItem) {
        Task { await store.perform(item.action, on: agent) }
    }

    // MARK: Details

    private var details: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !isBusy, let text = agent.status.explanation {
                Text(text)
                    .font(.system(size: 11))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !plist.command.isEmpty {
                let command = plist.command.joined(separator: " ")
                Text(command)
                    .font(.system(size: 10.5, design: .monospaced))
                    .lineLimit(4)
                    .textSelection(.enabled)
                    .help(command)
            }
            if !facts.isEmpty {
                Text(facts)
                    .font(.system(size: 11))
                    .foregroundStyle(.quiet)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if asksToRemove { removeQuestion } else { buttons }
        }
        .padding(.leading, 34)
        .padding(.trailing, 8)
        .padding(.bottom, 10)
    }

    private var buttons: some View {
        HStack(spacing: 6) {
            ForEach(actions) { item in
                Button(item.title) { perform(item) }
                    .buttonStyle(PillStyle())
                    .help(item.help)
                    .accessibilityLabel("\(item.title) \(plist.displayName)")
            }
            Spacer(minLength: 0)
            if !plist.logPaths.isEmpty {
                IconButton(title: "View Log", symbol: "text.alignleft") {
                    LogWindows.show(LogRequest(name: plist.shortName, paths: plist.logPaths))
                }
            }
            IconButton(title: "Show Plist in Finder", symbol: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([plist.url])
            }
            if store.canRemove(agent), !isBusy {
                IconButton(title: "Remove \(plist.displayName)", symbol: "trash", help: "Remove…") { asksToRemove = true }
            }
        }
    }

    private var removeQuestion: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Stop and remove \(plist.shortName)? Its plist goes to the Trash. The script and log stay.")
                .font(.system(size: 11, weight: .medium))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                Button("Remove") {
                    asksToRemove = false
                    Task { await store.perform(.remove, on: agent) }
                }
                .foregroundStyle(.red)
                .accessibilityLabel("Confirm removing \(plist.displayName)")
                Button("Keep") { asksToRemove = false }
            }
            .buttonStyle(PillStyle())
        }
    }

    private var facts: String {
        var parts: [String] = []
        if let info = agent.info {
            if let pid = info.pid { parts.append("PID \(pid)") }
            if let signal = info.lastSignal {
                parts.append("last ended by \(signal)")
            } else if let code = info.lastExitCode {
                parts.append("last exit \(code)" + (info.lastExitName.map { " \($0)" } ?? ""))
            }
            if let runs = info.runs { parts.append(runs == 1 ? "1 run" : "\(runs.formatted()) runs") }
        }
        // The idle text already includes the schedule of periodic jobs.
        if plist.label != nil, !(plist.isPeriodic && agent.info?.pid == nil && agent.isLoaded) {
            parts.append(plist.schedule)
        }
        return parts.joined(separator: " · ")
    }

    private func errorText(_ error: String) -> some View {
        HStack(alignment: .top, spacing: 4) {
            Text(error)
                .font(.system(size: 11))
                .foregroundStyle(.red)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            IconButton(title: "Dismiss", symbol: "xmark") { store.dismissError(for: agent) }
        }
        .padding(.leading, 34)
        .padding(.trailing, 6)
        .padding(.bottom, 8)
    }
}

private struct ActionItem: Identifiable {
    let title: String
    let symbol: String
    let action: AgentAction
    let help: String
    var id: String { title }
}
