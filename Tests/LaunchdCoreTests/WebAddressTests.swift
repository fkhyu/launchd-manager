import Foundation
import Network
import Testing
@testable import LaunchdCore

@Suite struct WebAddressTests {
    /// A local server that sends the same answer to everyone.
    private func server(answering text: String) async throws -> (listener: NWListener, port: Int) {
        let listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { connection in
            connection.start(queue: .global())
            connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { _, _, _, _ in
                guard !text.isEmpty else { return }  // keeps the client waiting
                connection.send(content: Data(text.utf8), isComplete: true, completion: .contentProcessed { _ in })
            }
        }
        listener.start(queue: .global())
        for _ in 0..<100 where (listener.port?.rawValue ?? 0) == 0 { try await Task.sleep(for: .milliseconds(20)) }
        return (listener, Int(try #require(listener.port).rawValue))
    }

    @Test func picksThePortThatSpeaksHTTP() async throws {
        let other = try await server(answering: "+OK not a web server\r\n")
        let web = try await server(answering: "HTTP/1.1 302 Found\r\nLocation: http://example.invalid/\r\nContent-Length: 0\r\n\r\n")
        defer { other.listener.cancel(); web.listener.cancel() }
        #expect(await WebAddress.find(ports: [other.port, web.port]) == URL(string: "http://localhost:\(web.port)"))
        #expect(await WebAddress.find(ports: [other.port]) == nil)
    }

    @Test func aSlowWebAppStillCounts() async throws {
        let slow = try await server(answering: "")
        defer { slow.listener.cancel() }
        #expect(await WebAddress.find(ports: [slow.port], timeout: 0.3) != nil)
    }

    @Test func nothingListeningIsNotAWebApp() async {
        #expect(await WebAddress.find(ports: []) == nil)
        #expect(await WebAddress.find(ports: [1]) == nil)
    }
}
