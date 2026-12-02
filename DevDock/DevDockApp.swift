import SwiftUI

@main
struct DevDockApp: App {
    @StateObject private var manager = WorkspaceManager()
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        MenuBarExtra {
            ContentView()
                .environmentObject(manager)
                .onAppear {
                    // Pass manager to AppDelegate for quit handling
                    appDelegate.workspaceManager = manager
                }
        } label: {
            // Show how many active ports were found, right in the menu bar,
            // so they are visible before the panel is opened.
            let activeCount = manager.filteredGhostPorts.count
            Image(systemName: "server.rack")
            if activeCount > 0 {
                Text("\(activeCount)")
            }
        }
        .menuBarExtraStyle(.window)
        
        // Hidden settings window to prevent app from quitting
        Settings {
            EmptyView()
        }
    }
}

// App delegate to handle lifecycle
class AppDelegate: NSObject, NSApplicationDelegate {
    var workspaceManager: WorkspaceManager?
    
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }
    
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // Kill managed processes if setting enabled
        if let manager = workspaceManager, manager.settings.killOnQuit {
            manager.stopAllWorkspaces()
        }
        return .terminateNow
    }
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.accessory)
    }
}
