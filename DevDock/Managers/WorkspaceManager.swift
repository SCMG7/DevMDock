import Foundation
import SwiftUI
import Combine

/// Manages workspaces, persistence, and background scanning
class WorkspaceManager: ObservableObject {
    
    // MARK: - Published Properties
    
    @Published var workspaces: [Workspace] = []
    @Published var ghostPorts: [ListeningPort] = []
    @Published var settings: AppSettings = AppSettings()
    
    // MARK: - Private Properties
    
    private let processRunner = ProcessRunner()
    private let portScanner = PortScanner()
    private var scanTimer: Timer?
    private let workspacesURL: URL
    private let settingsURL: URL
    
    // MARK: - Initialization
    
    init() {
        // Set up save location in Application Support
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let appFolder = appSupport.appendingPathComponent("ServerDash", isDirectory: true)
        
        // Create directory if needed
        try? FileManager.default.createDirectory(at: appFolder, withIntermediateDirectories: true)
        
        self.workspacesURL = appFolder.appendingPathComponent("workspaces.json")
        self.settingsURL = appFolder.appendingPathComponent("settings.json")
        
        // Load saved data
        loadWorkspaces()
        loadSettings()
        
        // Start ghost detection timer
        startGhostDetection()
    }
    
    deinit {
        stopGhostDetection()
        processRunner.stopAll()
    }
    
    // MARK: - Workspace Management
    
    func addWorkspace(nickname: String, path: URL, command: String = "npm run dev") {
        let workspace = Workspace(nickname: nickname, path: path, command: command)
        workspaces.append(workspace)
        saveWorkspaces()
    }
    
    func removeWorkspace(at index: Int) {
        guard index < workspaces.count else { return }
        let workspace = workspaces[index]
        
        // Stop if running
        if workspace.isRunning, let pid = workspace.processId {
            processRunner.stop(pid: pid, force: true)
        }
        
        workspaces.remove(at: index)
        saveWorkspaces()
    }
    
    func removeWorkspace(id: UUID) {
        if let index = workspaces.firstIndex(where: { $0.id == id }) {
            removeWorkspace(at: index)
        }
    }
    
    func updateWorkspace(id: UUID, nickname: String, path: URL, command: String) {
        guard let index = workspaces.firstIndex(where: { $0.id == id }) else { return }
        
        // Keep runtime state
        let wasRunning = workspaces[index].isRunning
        let pid = workspaces[index].processId
        let port = workspaces[index].port
        let logs = workspaces[index].logs
        
        // Update editable fields
        workspaces[index].nickname = nickname
        workspaces[index].path = path
        workspaces[index].command = command
        
        // Restore runtime state
        workspaces[index].isRunning = wasRunning
        workspaces[index].processId = pid
        workspaces[index].port = port
        workspaces[index].logs = logs
        
        saveWorkspaces()
    }
    
    // MARK: - Process Control
    
    func startWorkspace(id: UUID) {
        guard let index = workspaces.firstIndex(where: { $0.id == id }) else { return }
        guard !workspaces[index].isRunning else { return }
        
        let workspace = workspaces[index]
        
        do {
            let pid = try processRunner.start(
                command: workspace.command,
                at: workspace.path,
                onOutput: { [weak self] line in
                    self?.handleOutput(line, for: id)
                },
                onTermination: { [weak self] exitCode in
                    self?.handleTermination(for: id, exitCode: exitCode)
                }
            )
            
            // Update state
            workspaces[index].isRunning = true
            workspaces[index].processId = pid
            workspaces[index].logs.append("[\(timestamp())] Started: \(workspace.command)")
            
        } catch {
            workspaces[index].logs.append("[\(timestamp())] Error: \(error.localizedDescription)")
        }
    }
    
    func stopWorkspace(id: UUID) {
        guard let index = workspaces.firstIndex(where: { $0.id == id }) else { return }
        guard workspaces[index].isRunning, let pid = workspaces[index].processId else { return }
        
        processRunner.stop(pid: pid)
        
        // State will be updated by termination handler, but mark stopping
        workspaces[index].logs.append("[\(timestamp())] Stopping...")
    }
    
    /// Toggle workspace running state
    func toggleWorkspace(id: UUID) {
        guard let index = workspaces.firstIndex(where: { $0.id == id }) else { return }
        
        if workspaces[index].isRunning {
            stopWorkspace(id: id)
        } else {
            startWorkspace(id: id)
        }
    }
    
    // MARK: - Output Handling
    
    private func handleOutput(_ line: String, for id: UUID) {
        guard let index = workspaces.firstIndex(where: { $0.id == id }) else { return }
        
        // Add to logs (keep last 100 lines)
        workspaces[index].logs.append(line)
        if workspaces[index].logs.count > 100 {
            workspaces[index].logs.removeFirst(workspaces[index].logs.count - 100)
        }
        
        // Try to detect port
        if workspaces[index].port == nil,
           let port = processRunner.extractPort(from: line) {
            workspaces[index].port = port
            workspaces[index].logs.append("[\(timestamp())] Detected port: \(port)")
        }
    }
    
    private func handleTermination(for id: UUID, exitCode: Int32) {
        guard let index = workspaces.firstIndex(where: { $0.id == id }) else { return }
        
        let wasRunning = workspaces[index].isRunning
        
        // Reset state
        workspaces[index].isRunning = false
        workspaces[index].processId = nil
        workspaces[index].port = nil
        
        // Log termination
        if wasRunning {
            if exitCode == 0 {
                workspaces[index].logs.append("[\(timestamp())] Stopped normally")
            } else {
                workspaces[index].logs.append("[\(timestamp())] Crashed with exit code: \(exitCode)")
            }
        }
    }
    
    // MARK: - Ghost Detection
    
    func startGhostDetection() {
        scanTimer?.invalidate()
        scanTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            self?.scanForGhostPorts()
        }
        // Initial scan
        scanForGhostPorts()
    }
    
    func stopGhostDetection() {
        scanTimer?.invalidate()
        scanTimer = nil
    }
    
    func scanForGhostPorts() {
        Task {
            let allPorts = await portScanner.scanListeningPorts()
            
            // Get PIDs of our managed processes
            let managedPids = Set(workspaces.compactMap { $0.processId })
            
            // Get ports claimed by our workspaces
            let managedPorts = Set(workspaces.compactMap { $0.port })
            
            // Filter out ports we're managing (by PID or by port number)
            let ghosts = allPorts.filter { port in
                !managedPids.contains(port.pid) && !managedPorts.contains(port.port)
            }
            
            await MainActor.run {
                self.ghostPorts = ghosts
            }
        }
    }
    
    func killGhostPort(_ port: ListeningPort, force: Bool = false) {
        portScanner.killProcess(pid: port.pid, force: force)
        
        // Remove from list and rescan
        ghostPorts.removeAll { $0.id == port.id }
        
        // Rescan after a delay
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.scanForGhostPorts()
        }
    }
    
    // MARK: - Port Filter Management
    
    /// Get filtered ghost ports (excludes blocked, shows allowed first)
    var filteredGhostPorts: [ListeningPort] {
        ghostPorts
            .filter { settings.shouldShow(port: $0.port) }
            .sorted { port1, port2 in
                // Allowed (starred) ports first
                let allowed1 = settings.isAllowed(port: port1.port)
                let allowed2 = settings.isAllowed(port: port2.port)
                if allowed1 != allowed2 {
                    return allowed1
                }
                return port1.port < port2.port
            }
    }
    
    /// Add port to allowed list (star)
    func allowPort(_ port: Int) {
        settings.allowedPorts.insert(port)
        settings.blockedPorts.remove(port)
        saveSettings()
    }
    
    /// Add port to blocked list (ban)
    func blockPort(_ port: Int) {
        settings.blockedPorts.insert(port)
        settings.allowedPorts.remove(port)
        saveSettings()
    }
    
    /// Remove port from allowed list
    func unallowPort(_ port: Int) {
        settings.allowedPorts.remove(port)
        saveSettings()
    }
    
    /// Remove port from blocked list
    func unblockPort(_ port: Int) {
        settings.blockedPorts.remove(port)
        saveSettings()
    }
    
    /// Clear all filter settings
    func clearAllFilters() {
        settings.allowedPorts.removeAll()
        settings.blockedPorts.removeAll()
        saveSettings()
    }
    
    // MARK: - Persistence
    
    private func loadWorkspaces() {
        guard FileManager.default.fileExists(atPath: workspacesURL.path) else { return }
        
        do {
            let data = try Data(contentsOf: workspacesURL)
            workspaces = try JSONDecoder().decode([Workspace].self, from: data)
        } catch {
            print("Failed to load workspaces: \(error)")
        }
    }
    
    func saveWorkspaces() {
        do {
            let data = try JSONEncoder().encode(workspaces)
            try data.write(to: workspacesURL)
        } catch {
            print("Failed to save workspaces: \(error)")
        }
    }
    
    private func loadSettings() {
        guard FileManager.default.fileExists(atPath: settingsURL.path) else { return }
        
        do {
            let data = try Data(contentsOf: settingsURL)
            settings = try JSONDecoder().decode(AppSettings.self, from: data)
        } catch {
            print("Failed to load settings: \(error)")
        }
    }
    
    func saveSettings() {
        do {
            let data = try JSONEncoder().encode(settings)
            try data.write(to: settingsURL)
        } catch {
            print("Failed to save settings: \(error)")
        }
    }
    
    // MARK: - App Lifecycle
    
    /// Stop all running workspaces (for app quit)
    func stopAllWorkspaces() {
        for workspace in workspaces where workspace.isRunning {
            if let pid = workspace.processId {
                processRunner.stop(pid: pid, force: true)
            }
        }
    }
    
    // MARK: - Helpers
    
    private func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: Date())
    }
}
