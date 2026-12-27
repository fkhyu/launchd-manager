import SwiftUI

@main
struct LaunchdManagerApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    // AppDelegate shows the windows itself, so that none opens at login.
    var body: some Scene {
        Settings { EmptyView() }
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
        let hosting = NSHostingController(rootView: MainView(store: store))
        // The window follows the height of the list.
        hosting.sizingOptions = .preferredContentSize
        hosting.sceneBridgingOptions = .title
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .miniaturizable]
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

private struct MainView: View {
    let store: AgentStore

    var body: some View {
        AgentListView(store: store, isWindow: true)
            .navigationTitle(store.summary)
            .quietWindow()
    }
}
