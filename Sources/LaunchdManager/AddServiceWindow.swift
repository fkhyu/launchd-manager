import AppKit
import LaunchdCore
import SwiftUI

@MainActor
enum AddServiceWindow {
    private static var window: NSWindow?

    static func chooseFile(store: AgentStore) {
        let panel = NSOpenPanel()
        panel.message = "Choose a script or program to run in the background"
        panel.prompt = "Choose"
        panel.canChooseDirectories = false
        NSApp.activate()
        panel.begin { response in
            guard response == .OK, let file = panel.url else { return }
            show(file: file, store: store)
        }
    }

    static func show(file: URL, store: AgentStore) {
        window?.close()
        let view = AddServiceView(store: store, file: file) { window?.close() }.quietWindow()
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: hosting)
        window.title = "Add Service"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}

private enum When: String, CaseIterable, Identifiable {
    case keepRunning = "Keep running"
    case once = "Once at login"
    case repeating = "Repeat"
    var id: Self { self }
}

struct AddServiceView: View {
    let store: AgentStore
    let file: URL
    let close: () -> Void
    private let protectedPlace: String?
    @State private var name: String
    @State private var when = When.keepRunning
    @State private var minutes = 15
    @State private var isAdding = false
    @State private var error: String?

    init(store: AgentStore, file: URL, close: @escaping () -> Void) {
        self.store = store
        self.file = file
        self.close = close
        protectedPlace = NewService(file: file).protectedPlace()
        _name = State(initialValue: NewService(file: file).slug)
    }

    private var service: NewService {
        let schedule: NewService.Schedule = switch when {
        case .keepRunning: .keepRunning
        case .once: .onceAtLogin
        case .repeating: .every(minutes: minutes)
        }
        return NewService(file: file, name: name, schedule: schedule)
    }

    private var explanation: String {
        switch when {
        case .keepRunning: "Starts now and at every login, and again if it crashes."
        case .once: "Runs now and at every login."
        case .repeating: "Runs now, at login and then every \(minutes == 1 ? "minute" : "\(minutes) minutes")."
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: file.path)).resizable().frame(width: 32, height: 32)
                VStack(alignment: .leading, spacing: 1) {
                    Text(file.lastPathComponent).font(.system(size: 13, weight: .semibold))
                    Text((file.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .truncationMode(.middle)
                .help(file.path)
            }
            TextField("Name", text: $name)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("Name")
            VStack(alignment: .leading, spacing: 8) {
                Picker("When", selection: $when) {
                    ForEach(When.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                if when == .repeating {
                    Stepper(value: $minutes, in: 1...1440) {
                        HStack(spacing: 6) {
                            Text("Every")
                            TextField("Minutes", value: $minutes, format: .number)
                                .textFieldStyle(.roundedBorder).frame(width: 52).multilineTextAlignment(.trailing)
                            Text("min")
                        }
                    }
                    .font(.system(size: 12))
                    .onChange(of: minutes) { minutes = min(max(minutes, 1), 1440) }
                }
                Text(explanation).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            if let protectedPlace {
                Label {
                    Text("macOS usually blocks background services from reading files \(protectedPlace), so this will "
                        + "probably fail. Move it, with any files it needs, to another folder in your home folder first.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                .font(.system(size: 11))
            }
            if let error {
                Text(error)
                    .font(.system(size: 11)).foregroundStyle(.red)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                if isAdding { ProgressView().controlSize(.small) }
                Button("Cancel", role: .cancel, action: close).keyboardShortcut(.cancelAction)
                Button(protectedPlace == nil ? "Add and Start" : "Add Anyway", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(service.slug.isEmpty || isAdding)
            }
        }
        .padding(16)
        .frame(width: 320)
    }

    private func add() {
        isAdding = true
        error = nil
        Task {
            error = await store.add(service)
            isAdding = false
            if error == nil { close() }
        }
    }
}
