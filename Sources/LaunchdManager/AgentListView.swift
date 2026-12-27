import LaunchdCore
import SwiftUI

struct AgentListView: View {
    @Bindable var store: AgentStore
    /// Set in the standalone window, which has no close button of its own.
    var closeWindow: (() -> Void)?
    @State private var expanded: URL?
    @State private var showsOthers = false
    @State private var isDropTarget = false
    @State private var contentHeight: CGFloat = 200
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let width: CGFloat = 300
    private static let headerHeight: CGFloat = 34

    var body: some View {
        ScrollView {
            list
                .padding(.top, Self.headerHeight + 6)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        // As tall as the content, until it would get unwieldy.
        .frame(height: min(contentHeight, 520))
        // Rows fade out under the header, so that none shows above it.
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .init(x: 0.5, y: 0.4), endPoint: .bottom)
                    .frame(height: Self.headerHeight + 6)
                Color.black
            }
        }
        .overlay(alignment: .top) { header.padding(6) }
        .frame(width: Self.width)
        .dropDestination(for: URL.self) { urls, _ in
            guard let file = urls.first, file.isFileURL else { return false }
            AddServiceWindow.show(file: file, store: store)
            return true
        } isTargeted: { isDropTarget = $0 }
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(.tint, lineWidth: 2)
                    .padding(6)
                    .allowsHitTesting(false)
            }
        }
        .task {
            while !Task.isCancelled {
                await store.refresh()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    /// Floats above the list, which scrolls under it.
    private var header: some View {
        HStack(spacing: 2) {
            Text("Services").font(.system(size: 13, weight: .semibold))
            Spacer()
            IconButton(title: "Add Service", symbol: "plus", help: "Add a script or program as a service") {
                AddServiceWindow.chooseFile(store: store)
            }
            moreMenu.frame(width: 24, height: 24)
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: Self.headerHeight)
        .floatingBar()
    }

    private var moreMenu: some View {
        Menu {
            Button("Open LaunchAgents Folder") { store.openFolder() }
            Toggle("Open at Login", isOn: Binding(get: { LoginItem.isOn }, set: { LoginItem.set($0) }))
            Divider()
            if let closeWindow { Button("Close Window", action: closeWindow) }
            Button("Quit Launchd Manager") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold))
        }
        .menuStyle(.button)
        .buttonStyle(PressStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("More")
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let error = store.folderError {
                Text("Could not read ~/Library/LaunchAgents. \(error)").font(.caption).foregroundStyle(.red).padding(10)
            } else if store.own.isEmpty {
                Text("Nothing here yet. Click + or drop a script here to add one.")
                    .font(.caption).foregroundStyle(.secondary).padding(10)
            }
            ForEach(store.own) { row($0) }

            if !store.thirdParty.isEmpty { others.padding(.top, 4) }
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
        .padding(6)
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
