import Darwin
import Foundation
import Testing
@testable import LaunchdCore

@Suite struct ListeningPortsTests {
    /// Opens a real listening socket on a free port, as this test process.
    @Test func findsAListeningSocket() throws {
        let socket = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(socket) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        try withUnsafeMutablePointer(to: &address) {
            try $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                try #require(bind(socket, $0, length) == 0 && listen(socket, 1) == 0)
                try #require(getsockname(socket, $0, &length) == 0)
            }
        }
        #expect(ListeningPorts.of(getpid()).contains(Int(address.sin_port.byteSwapped)))
    }

    @Test func prefersChosenPortsOverRandomOnes() {
        #expect(ListeningPorts.relevant([3000, 61234]) == [3000])
        #expect(ListeningPorts.relevant([61234]) == [61234])
        #expect(ListeningPorts.relevant([8766, 8765]) == [8765, 8766])
        #expect(ListeningPorts.of(-1).isEmpty)
    }
}
