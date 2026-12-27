import AppKit
import Observation
import SwiftUI

/// The menu bar icon and its panel.
///
/// SwiftUI's MenuBarExtra draws tighter corners than normal windows. This panel is a titled window
/// with a hidden title bar, so macOS gives it the same corners as every other window.
@MainActor
final class MenuBarController: NSObject, NSWindowDelegate {
    private let store: AgentStore
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var panel: NSPanel?
    private var closedAt: TimeInterval = 0

    init(store: AgentStore) {
        self.store = store
        super.init()
        item.button?.target = self
        item.button?.action = #selector(toggle)
        // Open on press, as menus do.
        item.button?.sendAction(on: .leftMouseDown)
        updateIcon()
    }

    private func updateIcon() {
        let failed = withObservationTracking { store.hasFailure } onChange: { [weak self] in
            Task { @MainActor in self?.updateIcon() }
        }
        item.button?.image = NSImage(
            systemSymbolName: failed ? "exclamationmark.triangle.fill" : "switch.2",
            accessibilityDescription: failed ? "Launchd Manager: a service has failed" : "Launchd Manager")
    }

    @objc private func toggle() {
        // The press that dismissed the panel must not open it again.
        guard panel == nil, ProcessInfo.processInfo.systemUptime - closedAt > 0.2 else {
            close()
            return
        }
        open()
    }

    private func open() {
        guard let button = item.button, let buttonWindow = button.window else { return }
        let panel = MenuPanel(contentRect: NSRect(x: 0, y: 0, width: AgentListView.width, height: 100),
                              styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                              backing: .buffered, defer: false)
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.isMovable = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.animationBehavior = .utilityWindow
        panel.delegate = self

        // Centred under the icon, but always fully on screen.
        let icon = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = (buttonWindow.screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let x = min(max(icon.midX - AgentListView.width / 2, screen.minX + 8), screen.maxX - AgentListView.width - 8)
        let top = icon.minY - 6

        let list = AgentListView(store: store)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { [weak panel] height in
                // Grow downwards: the top edge stays under the icon.
                panel?.setFrame(NSRect(x: x, y: top - height, width: AgentListView.width, height: height), display: true)
            }
            .frame(maxHeight: .infinity, alignment: .top)
            // Keeps text readable when something bright or busy is behind the panel.
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.6))
        let hosting = NSHostingView(rootView: list)
        hosting.sizingOptions = []
        hosting.safeAreaRegions = []

        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.addSubview(hosting)
        hosting.frame = background.bounds
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = background

        panel.setFrame(NSRect(x: x, y: top - 100, width: AgentListView.width, height: 100), display: false)
        hosting.layoutSubtreeIfNeeded()
        self.panel = panel
        button.highlight(true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func close() {
        guard let panel else { return }
        self.panel = nil
        closedAt = ProcessInfo.processInfo.systemUptime
        item.button?.highlight(false)
        panel.orderOut(nil)
        panel.contentView = nil  // stops the list's refreshing
    }

    func windowDidResignKey(_ notification: Notification) { close() }
}

let escapeKey: UInt16 = 53

private final class MenuPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    /// Escape closes the panel by giving up key status.
    override func keyDown(with event: NSEvent) {
        if event.keyCode == escapeKey { resignKey() } else { super.keyDown(with: event) }
    }
}
