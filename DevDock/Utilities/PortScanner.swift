import Foundation

/// Represents a listening port detected on the system
struct ListeningPort: Identifiable, Equatable {
    var id: Int { port }
    let port: Int
    let processName: String
    let pid: pid_t
}

/// One established TCP connection to a local port
struct PortConnection: Equatable, Identifiable {
    let localPort: Int
    /// Other end, formatted for display, e.g. "127.0.0.1:51234"
    let remote: String
    /// Local program on the other end, when the connection comes from this Mac
    var client: String?
    /// Bytes received by the port / sent from the port so far
    let bytesIn: Int64
    let bytesOut: Int64

    var id: String { "\(localPort)|\(remote)" }
    var who: String { client.map { "\($0) (\(remote))" } ?? remote }
}

/// Scans for TCP ports listening on the system
class PortScanner {
    
    /// Pattern to parse lsof output
    /// Example line: "node      12345 user   23u  IPv4 0x1234  0t0  TCP *:3000 (LISTEN)"
    private let lsofPattern = #"^(\S+)\s+(\d+)\s+\S+\s+\S+\s+\S+\s+\S+\s+\S+\s+TCP\s+[^:]+:(\d+)\s+\(LISTEN\)"#
    
    /// Scan for all listening TCP ports on the system
    func scanListeningPorts() async -> [ListeningPort] {
        return await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/sbin/lsof")
            process.arguments = ["+c", "0", "-iTCP", "-sTCP:LISTEN", "-n", "-P"]
            
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            
            do {
                try process.run()
                // Drain the pipe before waiting, so a long port list can't fill
                // the pipe buffer and leave lsof blocked forever.
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                guard let output = String(data: data, encoding: .utf8) else {
                    continuation.resume(returning: [])
                    return
                }
                
                let ports = parseLsofOutput(output)
                continuation.resume(returning: ports)
            } catch {
                print("PortScanner error: \(error)")
                continuation.resume(returning: [])
            }
        }
    }
    
    /// Parse lsof output into ListeningPort objects
    private func parseLsofOutput(_ output: String) -> [ListeningPort] {
        var ports: [ListeningPort] = []
        var seenPorts: Set<Int> = []
        
        let lines = output.components(separatedBy: "\n")
        
        for line in lines {
            guard !line.isEmpty else { continue }
            
            // Parse format: COMMAND PID USER FD TYPE DEVICE SIZE/OFF NODE NAME
            let components = line.split(separator: " ", omittingEmptySubsequences: true)
            guard components.count >= 9 else { continue }
            
            let processName = String(components[0]).replacingOccurrences(of: "\\x20", with: " ")
            guard let pid = Int32(components[1]) else { continue }
            
            // Find port in the NAME column (last component before state)
            let nameColumn = String(components[8])
            if let colonIndex = nameColumn.lastIndex(of: ":") {
                let portString = String(nameColumn[nameColumn.index(after: colonIndex)...])
                if let port = Int(portString), !seenPorts.contains(port) {
                    seenPorts.insert(port)
                    ports.append(ListeningPort(port: port, processName: processName, pid: pid))
                }
            }
        }
        
        return ports.sorted { $0.port < $1.port }
    }
    
    /// List every established TCP connection with its byte counters.
    func sampleConnections() async -> [PortConnection] {
        return await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
            process.arguments = ["-L", "1", "-n", "-m", "tcp", "-x", "-J", "bytes_in,bytes_out"]

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice

            do {
                try process.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                continuation.resume(returning: parseNettopOutput(String(data: data, encoding: .utf8) ?? ""))
            } catch {
                continuation.resume(returning: [])
            }
        }
    }

    /// nettop prints a line per process ("node.47811,120,340,") followed by
    /// its sockets:
    ///   "tcp4 127.0.0.1:3000<->127.0.0.1:51234,1247,963,"
    ///   "tcp6 ::1.5432<->::1.56563,8440,878436,"
    /// Listening sockets have a wildcard remote ("*:*" or "*.*") and are skipped.
    private func parseNettopOutput(_ output: String) -> [PortConnection] {
        struct Row {
            let owner: String
            let localPort: Int
            let remoteHost: String
            let remotePort: Int
            let bytesIn: Int64
            let bytesOut: Int64
        }

        func splitEndpoint(_ text: Substring) -> (host: String, port: Int)? {
            // tcp4 separates the port with ":", tcp6 with "."
            guard let separator = text.lastIndex(where: { $0 == ":" || $0 == "." }),
                  let port = Int(text[text.index(after: separator)...]) else { return nil }
            return (String(text[..<separator]), port)
        }

        var rows: [Row] = []
        var owner = ""

        for line in output.split(separator: "\n") {
            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
            guard let first = fields.first, !first.isEmpty else { continue }  // header line

            guard first.hasPrefix("tcp4 ") || first.hasPrefix("tcp6 ") else {
                // Process line: strip the trailing ".pid"
                if let dot = first.lastIndex(of: ".") {
                    owner = String(first[..<dot])
                } else {
                    owner = String(first)
                }
                continue
            }

            guard fields.count >= 3, let arrow = first.range(of: "<->") else { continue }
            let localText = first[first.index(first.startIndex, offsetBy: 5)..<arrow.lowerBound]
            let remoteText = first[arrow.upperBound...]
            guard !remoteText.hasPrefix("*"),
                  let local = splitEndpoint(localText),
                  let remote = splitEndpoint(remoteText) else { continue }

            rows.append(Row(owner: owner,
                            localPort: local.port,
                            remoteHost: remote.host,
                            remotePort: remote.port,
                            bytesIn: Int64(fields[1]) ?? 0,
                            bytesOut: Int64(fields[2]) ?? 0))
        }

        // A connection between two local programs shows up twice, once per
        // end. The mirrored row tells us which program is the client.
        var ownerByPair: [String: String] = [:]
        for row in rows {
            ownerByPair["\(row.localPort)>\(row.remotePort)"] = row.owner
        }

        return rows.map { row in
            let host = row.remoteHost.contains(":") ? "[\(row.remoteHost)]" : row.remoteHost
            return PortConnection(localPort: row.localPort,
                                  remote: "\(host):\(row.remotePort)",
                                  client: ownerByPair["\(row.remotePort)>\(row.localPort)"],
                                  bytesIn: row.bytesIn,
                                  bytesOut: row.bytesOut)
        }
    }

    /// Kill a process by PID
    func killProcess(pid: pid_t, force: Bool = false) {
        let signal: Int32 = force ? SIGKILL : SIGTERM
        kill(pid, signal)
    }
}
