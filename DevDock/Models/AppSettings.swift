import Foundation

/// App settings including port filters and behavior options
struct AppSettings: Codable {
    /// Kill managed workspace servers when app quits (default: true)
    var killOnQuit: Bool = true
    
    /// Ports that should always be shown (starred)
    var allowedPorts: Set<Int> = []
    
    /// Ports that should never be shown (banned)
    var blockedPorts: Set<Int> = []
    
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
