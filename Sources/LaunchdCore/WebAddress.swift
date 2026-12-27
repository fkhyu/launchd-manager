import Foundation
import Network

/// Finds out whether a service is a web app.
public enum WebAddress {
    /// The address of the first port that speaks HTTP, or nil when none does.
    public static func find(ports: [Int], timeout: TimeInterval = 3) async -> URL? {
        for port in ports where await speaksHTTP(port, timeout: timeout) {
            return URL(string: "http://localhost:\(port)")
        }
        return nil
    }

    /// Asks for a page and looks only at how the answer begins. Any status counts: a login page or an
    /// error page is still a web app.
    private static func speaksHTTP(_ port: Int, timeout: TimeInterval) async -> Bool {
        guard let number = UInt16(exactly: port), let endpoint = NWEndpoint.Port(rawValue: number) else { return false }
        let queue = DispatchQueue(label: "local.launchd-manager.web-check")
        let connection = NWConnection(host: "localhost", port: endpoint, using: .tcp)
        defer { connection.cancel() }

        let answers = AsyncStream<Bool> { continuation in
            // Everything runs on one queue, and only the first answer is used.
            @Sendable func answer(_ value: Bool) {
                continuation.yield(value)
                continuation.finish()
            }
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let request = "GET / HTTP/1.1\r\nHost: localhost:\(port)\r\nAccept: text/html\r\nConnection: close\r\n\r\n"
                    connection.send(content: Data(request.utf8), completion: .contentProcessed { _ in })
                    connection.receive(minimumIncompleteLength: 5, maximumLength: 5) { data, _, _, _ in
                        answer(data == Data("HTTP/".utf8))
                    }
                    // Connected but silent: a development server can take long to build its first page.
                    queue.asyncAfter(deadline: .now() + timeout) { answer(true) }
                case .waiting, .failed: answer(false)  // nothing is listening
                default: break
                }
            }
            connection.start(queue: queue)
        }
        for await value in answers { return value }
        return false
    }
}
