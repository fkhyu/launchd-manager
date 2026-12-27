import SwiftUI

@main
struct LaunchdManagerApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var store = AgentStore()

    var body: some Scene {
        // Shown when the app is opened, so it is reachable even if the menu bar is full.
        Window("Launchd Manager", id: "main") {
            AgentListView(store: store)
                .frame(minWidth: 420, idealWidth: 460, minHeight: 320, idealHeight: 560)
        }
        .defaultSize(width: 460, height: 560)

        WindowGroup("Log", id: "log", for: LogRequest.self) { $request in
            if let request { LogView(request: request) }
        }
        .defaultSize(width: 760, height: 460)
        .restorationBehaviorIfAvailable()

        MenuBarExtra {
            AgentListView(store: store).frame(width: 420, height: 520)
        } label: {
            Image(systemName: store.hasFailure ? "exclamationmark.triangle.fill" : "gearshape.2")
                .accessibilityLabel(store.hasFailure ? "Launchd Manager: a service has failed" : "Launchd Manager")
        }
        .menuBarExtraStyle(.window)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) { NSApp.activate() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

private extension Scene {
    /// Old log windows should not come back at the next launch.
    func restorationBehaviorIfAvailable() -> some Scene {
        if #available(macOS 15, *) { return restorationBehavior(.disabled) } else { return self }
    }
}
