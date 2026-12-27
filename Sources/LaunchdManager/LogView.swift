import LaunchdCore
import SwiftUI

struct LogRequest: Codable, Hashable {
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
        VStack(spacing: 0) {
            ScrollView {
                Text(message ?? text)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(message == nil ? .primary : .secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .defaultScrollAnchor(.bottom)
            Divider()
            HStack {
                if request.paths.count > 1 {
                    Picker("File", selection: $path) {
                        ForEach(request.paths, id: \.self) { Text(($0 as NSString).lastPathComponent).tag($0) }
                    }
                    .fixedSize()
                } else {
                    Text(path).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                Button("Open Log") { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
            }
            .controlSize(.small)
            .padding(10)
        }
        .navigationTitle("\(request.name) log")
        .frame(minWidth: 480, minHeight: 240)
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
