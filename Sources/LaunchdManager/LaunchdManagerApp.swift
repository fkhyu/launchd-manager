import SwiftUI

/// Starts AppKit directly. A SwiftUI App needs a scene, and any scene can open a window of its own.
@main
enum LaunchdManagerApp {
    @MainActor static func main() {
        let delegate = AppDelegate()
        NSApplication.shared.delegate = delegate
        NSApplication.shared.mainMenu = makeMenu()
        // The delegate is a weak reference, so keep it alive while the app runs.
        withExtendedLifetime(delegate) { NSApplication.shared.run() }
    }

    /// Never visible, because the app has no Dock icon, but it provides the usual keyboard shortcuts.
    @MainActor private static func makeMenu() -> NSMenu {
        func submenu(_ title: String, _ items: [(String, Selector, String)]) -> NSMenuItem {
            let menu = NSMenu(title: title)
            for (title, action, key) in items { menu.addItem(withTitle: title, action: action, keyEquivalent: key) }
            let item = NSMenuItem()
            item.submenu = menu
            return item
        }
        let menu = NSMenu()
        menu.items = [
            submenu("Launchd Manager", [("Quit", #selector(NSApplication.terminate), "q")]),
            submenu("File", [("Close", #selector(NSWindow.performClose), "w")]),
            submenu("Edit", [
                ("Undo", Selector(("undo:")), "z"), ("Redo", Selector(("redo:")), "Z"),
                ("Cut", #selector(NSText.cut), "x"), ("Copy", #selector(NSText.copy(_:)), "c"),
                ("Paste", #selector(NSText.paste), "v"), ("Select All", #selector(NSText.selectAll), "a"),
            ]),
        ]
        return menu
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let store = AgentStore()
    private var menuBar: MenuBarController?
    private var window: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBar = MenuBarController(store: store)
        // At login, only the menu bar icon should appear.
        if !LoginItem.startedThisLaunch { showWindow() }
    }

    /// Opening the app again shows the window, so it is reachable even if the menu bar is full.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    /// Finder's Open With on a script.
    func application(_ application: NSApplication, open urls: [URL]) {
        if let file = urls.first(where: \.isFileURL) { AddServiceWindow.show(file: file, store: store) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    private func showWindow() {
        let window = window ?? makeWindow()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func makeWindow() -> NSWindow {
        let hosting = NSHostingController(rootView: MainView(store: store) { [weak self] in self?.window?.close() })
        // The window follows the height of the list.
        hosting.sizingOptions = .preferredContentSize
        hosting.safeAreaRegions = []
        let window = HeaderlessWindow(contentViewController: hosting)
        window.hideHeader()
        // Not visible, but names the window for VoiceOver and Mission Control.
        window.title = "Launchd Manager"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.setFrameAutosaveName("main")
        return window
    }

    func windowWillClose(_ notification: Notification) {
        window?.contentViewController = nil  // stops the list's refreshing
        window = nil
    }
}

/// Shows only its content. Still a titled window, so macOS draws its normal corners and shadow.
private final class HeaderlessWindow: NSWindow {
    func hideHeader() {
        styleMask = [.titled, .closable, .fullSizeContentView]
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        for button in [ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            standardWindowButton(button)?.isHidden = true
        }
    }

    /// Command-W. The standard version refuses when the close button is hidden.
    override func performClose(_ sender: Any?) { close() }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == escapeKey { close() } else { super.keyDown(with: event) }
    }
}

private struct MainView: View {
    let store: AgentStore
    let close: () -> Void

    var body: some View {
        AgentListView(store: store, closeWindow: close).quietWindow()
    }
}
