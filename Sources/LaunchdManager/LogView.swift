import LaunchdCore
import SwiftUI

struct LogRequest: Hashable {
    let name: String
    let paths: [String]
}

struct LogView: View {
    let request: LogRequest
    @State private var path: String
    @State private var text = ""
    @State private var message: String?

    init(request: LogRequest) {
        self.request = request
        _path = State(initialValue: request.paths.first ?? "")
    }

    var body: some View {
        ScrollView {
            Text(message ?? text)
                .font(.system(size: 11, design: .monospaced))
                .lineSpacing(2)
                .foregroundStyle(message == nil ? .primary : .secondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
        }
        .defaultScrollAnchor(.bottom)
        .navigationTitle(request.name)
        .toolbar {
            if request.paths.count > 1 {
                Picker("File", selection: $path) {
                    ForEach(request.paths, id: \.self) { Text(($0 as NSString).lastPathComponent).tag($0) }
                }
            }
            Button("Open Log", systemImage: "arrow.up.forward.app") {
                NSWorkspace.shared.open(URL(fileURLWithPath: path))
            }
            .help("Open \(path)")
            Button("Show in Finder", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
            .help("Show in Finder")
        }
        .frame(minWidth: 400, minHeight: 200)
        .task(id: path) {
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func load() async {
        let path = path
        let result = await Task.detached { Result { try LogTail.read(path) } }.value
        guard !Task.isCancelled else { return }
        switch result {
        case .success(let newText):
            if newText != text { text = newText }
            message = newText.isEmpty ? "The log is empty." : nil
        case .failure(let error):
            message = FileManager.default.fileExists(atPath: path)
                ? "Could not read the log. \(error.localizedDescription)"
                : "There is no log file yet at \(path)."
        }
    }
}
