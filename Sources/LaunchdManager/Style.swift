import LaunchdCore
import SwiftUI

extension ShapeStyle where Self == Color {
    /// Supporting text. The system's secondary style gets too faint on the translucent panel.
    static var quiet: Color { .primary.opacity(0.65) }
}

extension Animation {
    /// Critically damped: settles without bounce, and can be interrupted.
    static let settle = Animation.smooth(duration: 0.3)
}

/// Shrinks slightly the moment it is pressed.
struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.94 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

/// A small labelled button in a soft capsule.
struct PillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium))
            .padding(.horizontal, 10)
            .frame(height: 22)
            .background(.primary.opacity(configuration.isPressed ? 0.2 : 0.1), in: .capsule)
            .contentShape(.capsule)
    }
}

/// A round icon button that lights up under the pointer.
struct IconButton: View {
    let title: String
    let symbol: String
    var help: String?
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .frame(width: 24, height: 24)
                .background(.primary.opacity(isHovered ? 0.12 : 0), in: .circle)
        }
        .buttonStyle(PressStyle())
        .onHover { isHovered = $0 }
        .help(help ?? title)
        .accessibilityLabel(title)
    }
}

/// Filled when a process is up, a ring when nothing is running.
struct StatusDot: View {
    let status: AgentStatus
    let isBusy: Bool

    var body: some View {
        ZStack {
            if isBusy {
                ProgressView().controlSize(.mini)
            } else {
                // The same halo for every state keeps all dots the same size.
                Circle().fill(status.color.opacity(0.22)).frame(width: 14, height: 14)
                if status.isFilled {
                    Circle().fill(status.color).frame(width: 8, height: 8)
                } else {
                    Circle().strokeBorder(status.color, lineWidth: 1.5).frame(width: 8, height: 8)
                }
            }
        }
        .frame(width: 16, height: 16)
        .accessibilityHidden(true)
    }
}

extension View {
    /// A translucent bar that content scrolls under: Liquid Glass where macOS has it.
    @ViewBuilder func floatingBar() -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
                .overlay(shape.strokeBorder(.primary.opacity(0.08)))
                .shadow(color: .black.opacity(0.15), radius: 6, y: 2)
        }
    }
}

extension AgentStatus {
    var isFilled: Bool {
        switch self {
        case .running, .waiting, .failed: true
        case .idle, .stopped, .invalid, .unknown: false
        }
    }

    var color: Color {
        switch self {
        case .running: .green
        case .waiting: .orange
        case .idle: .teal
        case .failed: .red
        case .stopped, .invalid, .unknown: .secondary
        }
    }
}

/// Reports right-clicks and Control-clicks. All other events go to the views below.
private struct RightClickArea: NSViewRepresentable {
    let action: @MainActor () -> Void

    final class ClickView: NSView {
        var action: (@MainActor () -> Void)?

        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent else { return nil }
            let isRightClick = event.type == .rightMouseDown
                || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
            return isRightClick ? super.hitTest(point) : nil
        }

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func rightMouseDown(with event: NSEvent) { action?() }
        override func mouseDown(with event: NSEvent) { action?() }
    }

    func makeNSView(context: Context) -> ClickView { ClickView() }
    func updateNSView(_ view: ClickView, context: Context) { view.action = action }
}

extension View {
    func onRightClick(_ action: @escaping @MainActor () -> Void) -> some View {
        overlay(RightClickArea(action: action))
    }
}

/// Gives access to the AppKit window for the few things SwiftUI has no setting for.
private struct WindowReader: NSViewRepresentable {
    let configure: @MainActor (NSWindow) -> Void

    final class ReaderView: NSView {
        var configure: (@MainActor (NSWindow) -> Void)?
        override func viewDidMoveToWindow() {
            if let window { configure?(window) }
        }
    }

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.configure = configure
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {}
}

extension View {
    /// Opens on the Space the user is on, and has no line under the title.
    func quietWindow() -> some View {
        background(WindowReader {
            $0.collectionBehavior.formUnion([.moveToActiveSpace, .fullScreenAuxiliary])
            $0.titlebarSeparatorStyle = .none
        })
    }
}
