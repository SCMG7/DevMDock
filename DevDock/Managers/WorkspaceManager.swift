import Foundation
import SwiftUI
import Combine

/// A process that was switched off from the port list, with what is
/// needed to start it again
struct StoppedPort: Equatable {
    let port: Int
    let pid: pid_t
    let processName: String
    let launch: LaunchInfo
}

/// What one row of the port list shows: something listening, something
/// that was switched off, or a favourite that is not running
struct PortRowModel: Identifiable, Equatable {
    let port: Int
    let listener: ListeningPort?
    let stopped: StoppedPort?

    var id: Int { port }
    var processName: String? { listener?.processName ?? stopped?.processName }
}

/// One line in a port's activity log
struct PortEvent: Identifiable {
    enum Kind { case opened, data, closed }
    let id = UUID()
    let time = Date()
    let kind: Kind
    let text: String
}

/// Manages workspaces, persistence, and background scanning
class WorkspaceManager: ObservableObject {
    
    // MARK: - Published Properties
    
    @Published var workspaces: [Workspace] = []
    @Published var ghostPorts: [ListeningPort] = []
    @Published var settings: AppSettings = AppSettings()

    /// False until the first port scan has finished, so the UI can say
    /// "Scanning…" instead of claiming there are no active ports.
    @Published var hasCompletedScan = false
    
    /// Ports that had data moving through them in the last few seconds
    @Published var activePorts: Set<Int> = []
    
    /// Connection activity seen on each listening port since launch
    @Published var portEvents: [Int: [PortEvent]] = [:]

    /// Connections currently open on each listening port
    @Published var openConnections: [Int: [PortConnection]] = [:]

    private var lastConnections: [String: PortConnection]?

    /// Processes switched off from the list during this session
    @Published var stoppedPorts: [Int: StoppedPort] = [:]

    /// Ports whose switch was turned off and can still be undone
    @Published var pendingStops: Set<Int> = []

    /// Ports that were switched back on and have not started listening yet
    @Published var startingPorts: Set<Int> = []

    /// How long a stop can be undone before the process is really killed
    let stopDelay: TimeInterval = 3
    private var pendingStopWork: [Int: DispatchWorkItem] = [:]
private let maxEventsPerPort = 300
    private var lastActivity: [Int: Date] = [:]
    
    /// How long a port stays marked active after its last traffic
    private let activityHold: TimeInterval = 6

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
    
    func addWorkspace(nickname: String, path: URL, command: String = "npm run dev",
                      groupID: UUID? = nil, groupName: String? = nil) {
        let workspace = Workspace(nickname: nickname, path: path, command: command,
                                  groupID: groupID, groupName: groupName)

        // Keep the projects of one group next to each other
        if let groupID, let last = workspaces.lastIndex(where: { $0.groupID == groupID }) {
            workspaces.insert(workspace, at: last + 1)
        } else {
            workspaces.append(workspace)
        }
        saveWorkspaces()
    }

    /// Start every stopped project in a group
    func startGroup(_ groupID: UUID) {
        for workspace in workspaces where workspace.groupID == groupID && !workspace.isRunning {
            startWorkspace(id: workspace.id)
        }
    }

    /// Stop every running project in a group
    func stopGroup(_ groupID: UUID) {
        for workspace in workspaces where workspace.groupID == groupID && workspace.isRunning {
            stopWorkspace(id: workspace.id)
        }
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
        scanTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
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
            let connections = await portScanner.sampleConnections()

            // Workspace state is only touched on the main thread
            await MainActor.run {
                // Get PIDs of our managed processes
                let managedPids = Set(self.workspaces.compactMap { $0.processId })

                // Get ports claimed by our workspaces
                let managedPorts = Set(self.workspaces.compactMap { $0.port })

                // Filter out ports we're managing (by PID or by port number)
                let ghosts = allPorts.filter { port in
                    !managedPids.contains(port.pid) && !managedPorts.contains(port.port)
                }

                if self.ghostPorts != ghosts {
                    self.ghostPorts = ghosts
                }

                // A stopped port that is listening again under a new process
                // is no longer stopped.
                for port in allPorts {
                    if let stopped = self.stoppedPorts[port.port], stopped.pid != port.pid {
                        self.stoppedPorts[port.port] = nil
                        self.startingPorts.remove(port.port)
                    }
                }
                // Compare connections with the previous sample to build the
                // activity log and to know which ports have traffic.
                let now = Date()
                let listening = Set(allPorts.map { $0.port })
                var current: [String: PortConnection] = [:]
                for connection in connections where listening.contains(connection.localPort) {
                    current[connection.id] = connection
                }

                var newEvents: [Int: [PortEvent]] = [:]
                func log(_ port: Int, _ kind: PortEvent.Kind, _ text: String, countsAsActivity: Bool = true) {
                    newEvents[port, default: []].append(PortEvent(kind: kind, text: text))
                    if countsAsActivity {
                        self.lastActivity[port] = now
                    }
                }
                func amounts(_ bytesIn: Int64, _ bytesOut: Int64) -> String {
                    "in \(Self.bytes(bytesIn)) · out \(Self.bytes(bytesOut))"
                }

                if let previous = self.lastConnections {
                    for id in current.keys.sorted() {
                        guard let connection = current[id] else { continue }
                        if let old = previous[id] {
                            let deltaIn = connection.bytesIn - old.bytesIn
                            let deltaOut = connection.bytesOut - old.bytesOut
                            if deltaIn != 0 || deltaOut != 0 {
                                log(connection.localPort, .data, "\(connection.who)  \(amounts(deltaIn, deltaOut))")
                            }
                        } else {
                            log(connection.localPort, .opened,
                                "\(connection.who) connected  \(amounts(connection.bytesIn, connection.bytesOut))")
                        }
                    }
                    for id in previous.keys.sorted() where current[id] == nil {
                        guard let old = previous[id] else { continue }
                        log(old.localPort, .closed,
                            "\(old.who) disconnected  total \(amounts(old.bytesIn, old.bytesOut))")
                    }
                } else {
                    // First sample: note what is already connected
                    for id in current.keys.sorted() {
                        guard let connection = current[id] else { continue }
                        log(connection.localPort, .opened,
                            "\(connection.who) already connected  \(amounts(connection.bytesIn, connection.bytesOut))",
                            countsAsActivity: false)
                    }
                }
                self.lastConnections = current

                if !newEvents.isEmpty {
                    var events = self.portEvents
                    for (port, added) in newEvents {
                        var list = (events[port] ?? []) + added
                        if list.count > self.maxEventsPerPort {
                            list.removeFirst(list.count - self.maxEventsPerPort)
                        }
                        events[port] = list
                    }
                    self.portEvents = events
                }

                let open = Dictionary(grouping: current.values.sorted { $0.id < $1.id }, by: { $0.localPort })
                if open != self.openConnections {
                    self.openConnections = open
                }

                self.lastActivity = self.lastActivity.filter { now.timeIntervalSince($0.value) < self.activityHold }
                let active = Set(self.lastActivity.keys)
                if active != self.activePorts {
                    self.activePorts = active
                }
                
                if !self.hasCompletedScan {
                    self.hasCompletedScan = true
                }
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
    
    // MARK: - Port Switch

    /// The switch on a port row was clicked
    func togglePort(_ row: PortRowModel) {
        if pendingStops.contains(row.port) {
            cancelStop(row.port)
        } else if let listener = row.listener {
            requestStop(listener)
        } else if row.stopped != nil {
            startStoppedPort(row.port)
        }
    }

    /// Switch off: wait a moment first, so a slip of the hand can be undone
    private func requestStop(_ port: ListeningPort) {
        guard !pendingStops.contains(port.port) else { return }
        pendingStops.insert(port.port)

        let work = DispatchWorkItem { [weak self] in
            self?.performStop(port)
        }
        pendingStopWork[port.port] = work
        DispatchQueue.main.asyncAfter(deadline: .now() + stopDelay, execute: work)
    }

    func cancelStop(_ port: Int) {
        pendingStopWork[port]?.cancel()
        pendingStopWork[port] = nil
        pendingStops.remove(port)
    }

    private func performStop(_ port: ListeningPort) {
        pendingStopWork[port.port] = nil

        Task {
            // Note how it was started before it is gone
            let info = await portScanner.launchInfo(pid: port.pid)

            await MainActor.run {
                guard self.pendingStops.contains(port.port) else { return }
                self.pendingStops.remove(port.port)

                // Only kill what the row was showing
                guard self.ghostPorts.contains(where: { $0.port == port.port && $0.pid == port.pid }) else { return }

                if let info {
                    self.stoppedPorts[port.port] = StoppedPort(port: port.port,
                                                               pid: port.pid,
                                                               processName: port.processName,
                                                               launch: info)
                }
                self.killGhostPort(port)
            }
        }
    }

    /// Switch on: run the same program again, with the same arguments,
    /// environment and folder
    private func startStoppedPort(_ port: Int) {
        guard let stopped = stoppedPorts[port], !startingPorts.contains(port) else { return }

        do {
            try processRunner.launchDetached(stopped.launch)
        } catch {
            print("Failed to start \(stopped.launch.executable): \(error)")
            return
        }

        startingPorts.insert(port)
        for delay in [1.0, 3.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.scanForGhostPorts()
            }
        }
        // Give up on "Starting…" if nothing shows up
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) { [weak self] in
            self?.startingPorts.remove(port)
        }
    }

    /// Rows for the port list. The Favourites tab also lists starred ports
    /// that are not running, so they work as a watch list.
    func portRows(favouritesOnly: Bool) -> [PortRowModel] {
        var rows: [Int: PortRowModel] = [:]

        if favouritesOnly {
            for port in settings.allowedPorts {
                rows[port] = PortRowModel(port: port,
                                          listener: ghostPorts.first { $0.port == port },
                                          stopped: stoppedPorts[port])
            }
        } else {
            for listener in filteredGhostPorts {
                rows[listener.port] = PortRowModel(port: listener.port,
                                                   listener: listener,
                                                   stopped: stoppedPorts[listener.port])
            }
            for (port, stopped) in stoppedPorts where rows[port] == nil && settings.shouldShow(port: port) {
                rows[port] = PortRowModel(port: port, listener: nil, stopped: stopped)
            }
        }

        return rows.values.sorted { first, second in
            let firstStarred = settings.isAllowed(port: first.port)
            let secondStarred = settings.isAllowed(port: second.port)
            if firstStarred != secondStarred {
                return firstStarred
            }
            return first.port < second.port
        }
    }

    // MARK: - Port Filter Management

    /// Get filtered ghost ports (excludes blocked, shows allowed first)
    var filteredGhostPorts: [ListeningPort] {
        ghostPorts
            .filter { settings.shouldShow(port: $0.port) }
            .filter { port in
                // Starred ports are always shown
                !settings.hideBackgroundPorts
                    || settings.isAllowed(port: port.port)
                    || !settings.isBackground(port)
            }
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
    
    /// How many unblocked, unstarred ports count as background noise
    var backgroundPortCount: Int {
        ghostPorts.filter {
            settings.shouldShow(port: $0.port)
                && !settings.isAllowed(port: $0.port)
                && settings.isBackground($0)
        }.count
    }

    func toggleHideBackgroundPorts() {
        settings.hideBackgroundPorts.toggle()
        saveSettings()
    }

    /// Give a port a custom name; an empty name removes it
    func renamePort(_ port: Int, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            settings.portNames.removeValue(forKey: port)
        } else {
            settings.portNames[port] = trimmed
        }
        saveSettings()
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

    /// Bring back every port that was removed from the list
    func restoreHiddenPorts() {
        settings.blockedPorts.removeAll()
        saveSettings()
    }

    func clearEvents(for port: Int) {
        portEvents[port] = nil
    }

    private static let byteFormatter: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        return formatter
    }()

    static func bytes(_ count: Int64) -> String {
        byteFormatter.string(fromByteCount: max(count, 0))
    }
    
    private func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: Date())
    }
}
