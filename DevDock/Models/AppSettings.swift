import Foundation

/// App settings including port filters and behavior options
struct AppSettings: Codable {
    /// Kill managed workspace servers when app quits (default: true)
    var killOnQuit: Bool = true
    
    /// Ports that should always be shown (starred)
    var allowedPorts: Set<Int> = []
    
    /// Ports that should never be shown (banned)
    var blockedPorts: Set<Int> = []

    /// Hide background noise: macOS system services and the temporary
    /// high-numbered ports apps open for their own internal use (default: true)
    var hideBackgroundPorts: Bool = true
    
    /// Custom names the user gave to ports, keyed by port number so they
    /// survive restarts of both DevDock and the process using the port
    var portNames: [Int: String] = [:]

    init() {}

    /// Missing keys fall back to defaults, so settings saved by an older
    /// version still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        killOnQuit = try c.decodeIfPresent(Bool.self, forKey: .killOnQuit) ?? true
        allowedPorts = try c.decodeIfPresent(Set<Int>.self, forKey: .allowedPorts) ?? []
        blockedPorts = try c.decodeIfPresent(Set<Int>.self, forKey: .blockedPorts) ?? []
        hideBackgroundPorts = try c.decodeIfPresent(Bool.self, forKey: .hideBackgroundPorts) ?? true
        portNames = try c.decodeIfPresent([Int: String].self, forKey: .portNames) ?? [:]
    }

    /// macOS services that always listen and are not dev servers
    private static let systemProcesses: Set<String> = [
        "ControlCenter", "rapportd", "sharingd", "AirPlayXPCHelper", "identityservicesd"
    ]

    /// True for ports that are almost never a dev server: system services,
    /// or the ephemeral range (49152+) the OS hands out for internal sockets.
    func isBackground(_ port: ListeningPort) -> Bool {
        port.port >= 49152 || Self.systemProcesses.contains(port.processName)
    }

    /// Check if a port should be shown
    func shouldShow(port: Int) -> Bool {
        if blockedPorts.contains(port) {
            return false
        }
        return true
    }
    
    /// Check if a port is allowed (starred)
    func isAllowed(port: Int) -> Bool {
        allowedPorts.contains(port)
    }
    
    /// Check if a port is blocked (banned)
    func isBlocked(port: Int) -> Bool {
        blockedPorts.contains(port)
    }
}
