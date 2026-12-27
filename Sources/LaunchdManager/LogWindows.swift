import AppKit
import SwiftUI

/// Log windows, opened from both the main window and the menu bar panel. One per service.
@MainActor
enum LogWindows {
    private static var open: [LogRequest: NSWindow] = [:]

    static func show(_ request: LogRequest) {
        let window = open[request] ?? make(request)
        open[request] = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private static func make(_ request: LogRequest) -> NSWindow {
        let hosting = NSHostingController(rootView: LogView(request: request).quietWindow())
        hosting.sceneBridgingOptions = [.title, .toolbars]
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.toolbarStyle = .unified
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 620, height: 380))
        window.center()
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { _ in
            MainActor.assumeIsolated { open[request] = nil }
        }
        return window
    }
}
