import Foundation

/// Runs shell commands as background processes
class ProcessRunner {
    
    /// Track active processes for cleanup
    private var activeProcesses: [pid_t: Process] = [:]
    private let lock = NSLock()
    
    /// Port detection patterns
    private let portPatterns: [NSRegularExpression] = {
        let patterns = [
            #"localhost:(\d{4,5})"#,
            #"127\.0\.0\.1:(\d{4,5})"#,
            #"0\.0\.0\.0:(\d{4,5})"#,
            #"(?:on|at)\s+port\s+(\d{4,5})"#,
            #"Local:\s+http://[^:]+:(\d{4,5})"#,
            #"listening\s+(?:on\s+)?(?:port\s+)?(\d{4,5})"#,
            #"http://localhost:(\d{4,5})"#
        ]
        return patterns.compactMap { try? NSRegularExpression(pattern: $0, options: .caseInsensitive) }
    }()
    
    /// Start a command in a directory
    /// - Parameters:
    ///   - command: Shell command to run
    ///   - path: Working directory
    ///   - onOutput: Called for each line of output
    ///   - onTermination: Called when process exits with exit code
    /// - Returns: Process ID
    @discardableResult
    func start(
        command: String,
        at path: URL,
        onOutput: @escaping (String) -> Void,
        onTermination: @escaping (Int32) -> Void
    ) throws -> pid_t {
        let process = Process()
        
        // Use login shell to get user's PATH (for nvm, etc.)
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-l", "-c", command]
        process.currentDirectoryURL = path
        
        // Set up environment
        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "xterm-256color"
        process.environment = env
        
        // Capture stdout
        let stdoutPipe = Pipe()
        process.standardOutput = stdoutPipe
        
        // Capture stderr
        let stderrPipe = Pipe()
        process.standardError = stderrPipe
        
        // Handle stdout asynchronously
        stdoutPipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let output = String(data: data, encoding: .utf8) else { return }
            
            DispatchQueue.main.async {
                for line in output.components(separatedBy: .newlines) where !line.isEmpty {
                    onOutput(line)
                }
            }
        }
        
        // Handle stderr asynchronously
        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let output = String(data: data, encoding: .utf8) else { return }
            
            DispatchQueue.main.async {
                for line in output.components(separatedBy: .newlines) where !line.isEmpty {
                    onOutput(line)
                }
            }
        }
        
        // Termination handler - critical for crash detection
        process.terminationHandler = { [weak self] proc in
            let pid = proc.processIdentifier
            
            // Clean up pipe handlers
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            
            // Remove from active processes
            self?.lock.lock()
            self?.activeProcesses.removeValue(forKey: pid)
            self?.lock.unlock()
            
            // Notify caller on main thread
            DispatchQueue.main.async {
                onTermination(proc.terminationStatus)
            }
        }
        
        try process.run()
        
        let pid = process.processIdentifier
        
        lock.lock()
        activeProcesses[pid] = process
        lock.unlock()
        
        return pid
    }
    
    /// Start a program that MontePort does not manage afterwards. Used to
    /// bring back a process that was switched off from the port list.
    /// The program is run directly with its original arguments, never
    /// through a shell, so nothing inside an argument can run as a command.
    func launchDetached(_ info: LaunchInfo) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: info.executable)
        process.arguments = info.arguments
        if !info.environment.isEmpty {
            process.environment = info.environment
        }
        process.currentDirectoryURL = info.directory
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
    }

    /// Stop a running process
    func stop(pid: pid_t, force: Bool = false) {
        lock.lock()
        let process = activeProcesses[pid]
        lock.unlock()
        
        if let process = process, process.isRunning {
            if force {
                process.terminate()
                // Also send SIGKILL in case terminate doesn't work
                kill(pid, SIGKILL)
            } else {
                // Send SIGTERM first
                kill(pid, SIGTERM)
                
                // Give it a moment to clean up, then force kill if needed
                DispatchQueue.global().asyncAfter(deadline: .now() + 2.0) { [weak self] in
                    self?.lock.lock()
                    let stillRunning = self?.activeProcesses[pid]?.isRunning ?? false
                    self?.lock.unlock()
                    
                    if stillRunning {
                        kill(pid, SIGKILL)
                    }
                }
            }
        } else {
            // Process not tracked, try to kill directly
            kill(pid, force ? SIGKILL : SIGTERM)
        }
    }
    
    /// Extract port number from output line
    func extractPort(from line: String) -> Int? {
        for pattern in portPatterns {
            let range = NSRange(line.startIndex..., in: line)
            if let match = pattern.firstMatch(in: line, options: [], range: range),
               let portRange = Range(match.range(at: 1), in: line) {
                return Int(line[portRange])
            }
        }
        return nil
    }
    
    /// Stop all tracked processes
    func stopAll() {
        lock.lock()
        let pids = Array(activeProcesses.keys)
        lock.unlock()
        
        for pid in pids {
            stop(pid: pid, force: true)
        }
    }
}
