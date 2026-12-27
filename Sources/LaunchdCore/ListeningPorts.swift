import Darwin

/// Finds the TCP ports that a service listens on.
public enum ListeningPorts {
    /// Ports of a process and everything it started: `next dev`, for example, listens in a child process.
    public static func of(_ pid: Int32) -> [Int] {
        var ports: Set<Int> = []
        var seen: Set<Int32> = []
        var queue = [pid]
        while let next = queue.popLast() {
            guard seen.insert(next).inserted else { continue }
            ports.formUnion(ownPorts(of: next))
            queue += children(of: next)
        }
        return relevant(ports)
    }

    /// Hides the random high ports that tools open for themselves, unless there is nothing else.
    static func relevant(_ ports: Set<Int>) -> [Int] {
        let chosen = ports.filter { $0 < 49152 }
        return (chosen.isEmpty ? ports : chosen).sorted()
    }

    private static func children(of pid: Int32) -> [Int32] {
        var pids = [Int32](repeating: 0, count: 256)
        let count = proc_listchildpids(pid, &pids, Int32(pids.count * MemoryLayout<Int32>.stride))
        return pids.prefix(max(0, Int(count))).filter { $0 > 0 }
    }

    private static func ownPorts(of pid: Int32) -> Set<Int> {
        let stride = MemoryLayout<proc_fdinfo>.stride
        let needed = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard needed > 0 else { return [] }
        // Some room for files that are opened between the two calls.
        var files = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(needed) / stride + 16)
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &files, Int32(files.count * stride))
        guard size > 0 else { return [] }

        var ports: Set<Int> = []
        for file in files.prefix(Int(size) / stride) where file.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var socket = socket_fdinfo()
            let expected = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, file.proc_fd, PROC_PIDFDSOCKETINFO, &socket, expected) == expected,
                  Int(socket.psi.soi_kind) == Int(SOCKINFO_TCP) else { continue }
            let tcp = socket.psi.soi_proto.pri_tcp
            guard Int(tcp.tcpsi_state) == Int(TSI_S_LISTEN) else { continue }
            // The port is stored in network byte order.
            let port = UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport).byteSwapped
            if port > 0 { ports.insert(Int(port)) }
        }
        return ports
    }
}
