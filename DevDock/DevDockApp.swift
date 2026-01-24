import SwiftUI

@main
struct DevDockApp: App {
    @StateObject private var manager = WorkspaceManager()
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    
    var body: some Scene {
        MenuBarExtra("DevDock", systemImage: "server.rack") {
            ContentView()
                .environmentObject(manager)
                .onAppear {
                    // Pass manager to AppDelegate for quit handling
                    appDelegate.workspaceManager = manager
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
