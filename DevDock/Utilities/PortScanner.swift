import Foundation

/// Represents a listening port detected on the system
struct ListeningPort: Identifiable, Equatable {
    var id: Int { port }
    let port: Int
    let processName: String
    let pid: pid_t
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
            process.arguments = ["-iTCP", "-sTCP:LISTEN", "-n", "-P"]
            
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            
            do {
                try process.run()
                process.waitUntilExit()
                
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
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
            
            let processName = String(components[0])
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
    
    /// Kill a process by PID
    func killProcess(pid: pid_t, force: Bool = false) {
        let signal: Int32 = force ? SIGKILL : SIGTERM
        kill(pid, signal)
    }
}
