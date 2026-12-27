import SwiftUI

@main
struct LaunchdManagerApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        // Shown when the app is opened, so it is reachable even if the menu bar is full.
        Window("Launchd Manager", id: "main") {
            AgentListView(store: delegate.store, isWindow: true)
                .navigationTitle(delegate.store.summary)
                .quietWindow()
        }
        .windowResizability(.contentSize)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = AgentStore()
    private var menuBar: MenuBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        menuBar = MenuBarController(store: store)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
