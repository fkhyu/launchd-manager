import LaunchdCore
import SwiftUI

struct AgentListView: View {
    @Bindable var store: AgentStore
    /// The standalone window shows the summary in its title bar instead.
    var isWindow = false
    @State private var expanded: URL?
    @State private var showsOthers = false
    @State private var contentHeight: CGFloat = 200
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let width: CGFloat = 300

    var body: some View {
        VStack(spacing: 0) {
            if !isWindow {
                Text(store.summary)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                    .padding(.bottom, 6)
            }
            ScrollView {
                list.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            // As tall as the content, until it would get unwieldy.
            .frame(height: min(contentHeight, 520))
        }
        .frame(width: Self.width)
        .task {
            while !Task.isCancelled {
                await store.refresh()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private var moreMenu: some View {
        Menu {
            Button("Open LaunchAgents Folder") { store.openFolder() }
            Toggle("Open at Login", isOn: Binding(get: { LoginItem.isOn }, set: { LoginItem.set($0) }))
            Divider()
            Button("Quit Launchd Manager") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold))
        }
        .menuStyle(.button)
        .buttonStyle(PressStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        .foregroundStyle(.secondary)
        .accessibilityLabel("More")
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let error = store.folderError {
                Text("Could not read ~/Library/LaunchAgents. \(error)").font(.caption).foregroundStyle(.red).padding(10)
            } else if store.own.isEmpty {
                Text("Agents whose label starts with “local.” appear here.")
                    .font(.caption).foregroundStyle(.secondary).padding(10)
            }
            ForEach(store.own) { row($0) }

            HStack {
                if !store.thirdParty.isEmpty { others }
                Spacer()
                moreMenu.padding(.trailing, 10)
            }
            .frame(height: 28)
            .padding(.top, 4)

            if showsOthers {
                ForEach(store.thirdParty) { row($0) }
                Toggle("Allow changes", isOn: $store.allowThirdParty)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .help("These belong to other apps, so they are read-only unless you turn this on. Resets when you quit.")
            }
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 8)
    }

    private var others: some View {
        Button {
            withAnimation(reduceMotion ? nil : .settle) { showsOthers.toggle() }
        } label: {
            HStack(spacing: 5) {
                Text("Other apps")
                Text("\(store.thirdParty.count)").foregroundStyle(.tertiary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 8, weight: .bold))
                    .rotationEffect(.degrees(showsOthers ? 90 : 0))
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .frame(height: 24)
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Other apps, \(store.thirdParty.count)")
        .accessibilityValue(showsOthers ? "Expanded" : "Collapsed")
    }

    private func row(_ agent: Agent) -> some View {
        AgentRow(store: store, agent: agent, isExpanded: expanded == agent.id) {
            withAnimation(reduceMotion ? nil : .settle) {
                expanded = expanded == agent.id ? nil : agent.id
            }
        }
        .transition(.opacity)
    }
}
