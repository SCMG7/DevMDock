import SwiftUI

struct ContentView: View {
    @EnvironmentObject var manager: WorkspaceManager
    @State private var showAddOverlay = false
    @State private var showSettingsOverlay = false
    @State private var hoveredWorkspace: UUID?
    @State private var showLogsForWorkspace: Workspace?
    @State private var editingWorkspace: Workspace?
    @State private var activityPort: Int?
    /// Set when "Add project" was clicked on an existing group
    @State private var addToGroup: WorkspaceGroupRef?

    // Panel size, remembered between launches
    @AppStorage("panelWidth") private var panelWidth: Double = 320
    @AppStorage("panelHeight") private var panelHeight: Double = 520
    @State private var resizeStart: (mouse: CGPoint, size: CGSize)?
    
    var body: some View {
        ZStack {
            // Main content
            mainContent
            
            // Add Workspace Overlay
            if showAddOverlay {
                addWorkspaceOverlay
            }
            
            // Logs Overlay
            if let workspace = showLogsForWorkspace {
                logsOverlay(for: workspace)
            }
            
            // Settings Overlay
            if showSettingsOverlay {
                settingsOverlay
            }
            
            // Edit Workspace Overlay
            if let workspace = editingWorkspace {
                editWorkspaceOverlay(for: workspace)
            }

            // Port Activity Overlay
            if let port = activityPort {
                PortActivityView(port: port, onClose: { activityPort = nil })
                    .environmentObject(manager)
                    .background(Color(nsColor: .windowBackgroundColor))
            }
        }
        .frame(width: panelWidth, height: panelHeight)
        .overlay(alignment: .bottomTrailing) {
            resizeHandle
        }
        // Note: Removed fixedSize and animations to prevent SwiftUI constraint crashes in MenuBarExtra
        // Rescan every time the panel opens, so the port list is current
        // rather than up to one timer interval old.
        .onAppear {
            manager.scanForGhostPorts()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            manager.scanForGhostPorts()
        }
    }
    
    // MARK: - Resize Handle
    
    private var resizeHandle: some View {
        ResizeGrip()
            .frame(width: 18, height: 18)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside {
                    resizeCursor.push()
                } else {
                    NSCursor.pop()
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { _ in
                        // Track the mouse in screen coordinates: the panel
                        // itself moves and grows during the drag, so view
                        // coordinates would jitter.
                        let mouse = NSEvent.mouseLocation
                        if resizeStart == nil {
                            resizeStart = (mouse, CGSize(width: panelWidth, height: panelHeight))
                        }
                        guard let start = resizeStart else { return }
                        let maxHeight = max(300, (NSScreen.main?.visibleFrame.height ?? 900) - 20)
                        panelWidth = min(max(start.size.width + (mouse.x - start.mouse.x), 280), 900)
                        panelHeight = min(max(start.size.height - (mouse.y - start.mouse.y), 300), maxHeight)
                    }
                    .onEnded { _ in
                        resizeStart = nil
                    }
            )
            .help("Drag to resize")
    }
    
    private var resizeCursor: NSCursor {
        if #available(macOS 15.0, *) {
            return NSCursor.frameResize(position: .bottomRight, directions: .all)
        }
        return NSCursor.crosshair
    }
    
    // MARK: - Main Content
    
    private var mainContent: some View {
        VStack(spacing: 0) {
            // Header
            headerView
            
            Divider()
            
            // Content
            ScrollView {
                VStack(spacing: 8) {
                    // Workspaces section
                    if manager.workspaces.isEmpty {
                        emptyStateView
                    } else {
                        workspacesSection
                    }
                    
                    // Ghost ports section
                    ghostPortsSection
                }
                .padding(12)
            }
            
            Divider()
            
            // Footer
            footerView
        }
    }
    
    // MARK: - Header
    
    private var headerView: some View {
        HStack {
            Image(systemName: "server.rack")
                .font(.title2)
                .foregroundColor(.accentColor)
            
            Text("DevMDock")
                .font(.headline)
            
            Spacer()
            
            Button {
                showSettingsOverlay = true
            } label: {
                Image(systemName: "gearshape")
                    .font(.body)
            }
            .buttonStyle(.plain)
            .foregroundColor(.secondary)
            .help("Settings")
            
            Button {
                addToGroup = nil
                showAddOverlay = true
            } label: {
                Image(systemName: "plus.circle.fill")
                    .font(.title2)
            }
            .buttonStyle(.plain)
            .foregroundColor(.accentColor)
            .help("Add Workspace")
        }
        .padding(12)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.5))
    }
    
    // MARK: - Empty State
    
    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Image(systemName: "folder.badge.plus")
                .font(.system(size: 26))
                .foregroundColor(.secondary)
            
            Text("No Workspaces")
                .font(.headline)
                .foregroundColor(.secondary)
            
            Text("Add a project folder to get started")
                .font(.caption)
                .foregroundColor(.secondary)
            
            Button("Add Workspace") {
                addToGroup = nil
                showAddOverlay = true
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
    }
    
    // MARK: - Workspaces Section
    
    /// What the list shows: a project on its own, or a group of projects
    private enum WorkspaceItem: Identifiable {
        case single(Workspace)
        case group(id: UUID, name: String, members: [Workspace])

        var id: UUID {
            switch self {
            case .single(let workspace): return workspace.id
            case .group(let id, _, _): return id
            }
        }
    }

    private var workspaceItems: [WorkspaceItem] {
        var items: [WorkspaceItem] = []
        var seenGroups: Set<UUID> = []

        for workspace in manager.workspaces {
            guard let groupID = workspace.groupID else {
                items.append(.single(workspace))
                continue
            }
            guard !seenGroups.contains(groupID) else { continue }
            seenGroups.insert(groupID)

            let members = manager.workspaces.filter { $0.groupID == groupID }
            items.append(.group(id: groupID, name: workspace.groupName ?? "Workspace", members: members))
        }
        return items
    }

    private var workspacesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("WORKSPACES")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            LazyVStack(spacing: 6) {
                ForEach(workspaceItems) { item in
                    switch item {
                    case .single(let workspace):
                        workspaceRow(for: workspace)
                    case .group(let id, let name, let members):
                        groupCard(id: id, name: name, members: members)
                    }
                }
            }
        }
    }

    private func workspaceRow(for workspace: Workspace) -> some View {
        WorkspaceRow(
            workspace: workspace,
            isHovered: hoveredWorkspace == workspace.id,
            onToggle: { manager.toggleWorkspace(id: workspace.id) },
            onDelete: { manager.removeWorkspace(id: workspace.id) },
            onShowLogs: { showLogsForWorkspace = workspace },
            onEdit: { editingWorkspace = workspace }
        )
        .onHover { hovering in
            hoveredWorkspace = hovering ? workspace.id : nil
        }
    }

    /// A workspace made of several projects, shown together in one card
    private func groupCard(id: UUID, name: String, members: [Workspace]) -> some View {
        let runningCount = members.filter { $0.isRunning }.count
        let anyRunning = runningCount > 0

        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.caption)
                    .foregroundColor(.accentColor)

                Text(name)
                    .font(.system(.body, design: .rounded))
                    .fontWeight(.semibold)
                    .lineLimit(1)

                Text("\(runningCount)/\(members.count) running")
                    .font(.caption2)
                    .foregroundColor(.secondary)

                Spacer()

                Button {
                    addToGroup = WorkspaceGroupRef(id: id, name: name)
                    showAddOverlay = true
                } label: {
                    Image(systemName: "plus")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                .foregroundColor(.secondary)
                .help("Add another project to \(name)")

                Button {
                    if anyRunning {
                        manager.stopGroup(id)
                    } else {
                        manager.startGroup(id)
                    }
                } label: {
                    Label(anyRunning ? "Stop all" : "Start all",
                          systemImage: anyRunning ? "stop.fill" : "play.fill")
                        .font(.caption)
                        .foregroundColor(anyRunning ? .red : .green)
                }
                .buttonStyle(.plain)
                .help(anyRunning ? "Stop every project in \(name)" : "Start every project in \(name)")
            }
            .padding(.horizontal, 10)
            .padding(.top, 8)
            .padding(.bottom, 4)

            ForEach(members) { workspace in
                workspaceRow(for: workspace)
            }
        }
        .padding(.bottom, 4)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.secondary.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
        )
    }

    // MARK: - Ghost Ports Section
    
    private var ghostPortsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("OTHER ACTIVE PORTS")
                    .font(.caption)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)
                
                Spacer()
                
                // Show blocked count if any
                if !manager.settings.blockedPorts.isEmpty {
                    Text("\(manager.settings.blockedPorts.count) blocked")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }

                // Toggle for system and temporary ports
                if manager.backgroundPortCount > 0 {
                    Button {
                        manager.toggleHideBackgroundPorts()
                    } label: {
                        Text(manager.settings.hideBackgroundPorts
                             ? "Show all (+\(manager.backgroundPortCount))"
                             : "Hide system (\(manager.backgroundPortCount))")
                            .font(.caption2)
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.accentColor)
                    .help("System services and temporary ports (49152 and up)")
                }
            }
            
            if !manager.hasCompletedScan {
                HStack {
                    Spacer()
                    VStack(spacing: 4) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Scanning for active ports…")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 12)
                    Spacer()
                }
            } else if manager.filteredGhostPorts.isEmpty {
                HStack {
                    Spacer()
                    VStack(spacing: 4) {
                        Image(systemName: "checkmark.circle")
                            .font(.title2)
                            .foregroundColor(.green)
                        Text("No active ports")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 12)
                    Spacer()
                }
            } else {
                LazyVStack(spacing: 6) {
                    ForEach(manager.filteredGhostPorts) { port in
                        GhostPortRow(
                            port: port,
                            isAllowed: manager.settings.isAllowed(port: port.port),
                            onKill: { manager.killGhostPort(port) },
                            onAllow: { manager.allowPort(port.port) },
                            onBlock: { manager.blockPort(port.port) },
                            onUnallow: { manager.unallowPort(port.port) },
                            customName: manager.settings.portNames[port.port],
                            isActive: manager.activePorts.contains(port.port),
                            onOpen: { activityPort = port.port },
                            onRename: { manager.renamePort(port.port, to: $0) }
                        )
                    }
                }
            }
        }
    }
    
    // MARK: - Footer
    
    private var footerView: some View {
        HStack {
            Button {
                manager.scanForGhostPorts()
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(.plain)
            .help("Refresh Ports")
            
            Spacer()
            
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
            .buttonStyle(.plain)
            .foregroundColor(.secondary)
        }
        .padding(12)
        .padding(.trailing, 10)  // leave room for the resize grip
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.5))
    }
    
    // MARK: - Add Workspace Overlay
    
    private var addWorkspaceOverlay: some View {
        VStack(spacing: 0) {
            AddWorkspaceOverlay(
                isPresented: $showAddOverlay,
                existingGroup: addToGroup,
                onAdd: { projects, workspaceName in
                    if let group = addToGroup {
                        // Adding to a workspace that already exists
                        for project in projects {
                            manager.addWorkspace(nickname: project.nickname, path: project.path,
                                                 command: project.command,
                                                 groupID: group.id, groupName: group.name)
                        }
                    } else if projects.count == 1, let project = projects.first {
                        manager.addWorkspace(nickname: project.nickname, path: project.path,
                                             command: project.command)
                    } else {
                        let groupID = UUID()
                        for project in projects {
                            manager.addWorkspace(nickname: project.nickname, path: project.path,
                                                 command: project.command,
                                                 groupID: groupID, groupName: workspaceName)
                        }
                    }
                    addToGroup = nil
                }
            )
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
    
    // MARK: - Settings Overlay
    
    private var settingsOverlay: some View {
        SettingsView(isPresented: $showSettingsOverlay)
            .environmentObject(manager)
            .background(Color(nsColor: .windowBackgroundColor))
    }
    
    // MARK: - Edit Workspace Overlay
    
    private func editWorkspaceOverlay(for workspace: Workspace) -> some View {
        VStack(spacing: 0) {
            EditWorkspaceOverlay(
                workspace: workspace,
                isPresented: Binding(
                    get: { editingWorkspace != nil },
                    set: { if !$0 { editingWorkspace = nil } }
                ),
                onSave: { nickname, path, command in
                    manager.updateWorkspace(id: workspace.id, nickname: nickname, path: path, command: command)
                }
            )
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
    
    // MARK: - Logs Overlay
    
    private func logsOverlay(for workspace: Workspace) -> some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Button {
                    showLogsForWorkspace = nil
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                
                Text("Logs: \(workspace.nickname)")
                    .font(.headline)
                
                Spacer()
            }
            .padding()
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.8))
            
            Divider()
            
            // Logs content
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if workspace.logs.isEmpty {
                            Text("No logs yet...")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .padding()
                        } else {
                            ForEach(Array(workspace.logs.enumerated()), id: \.offset) { index, line in
                                Text(line)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundColor(logColor(for: line))
                                    .textSelection(.enabled)
                                    .id(index)
                            }
                        }
                    }
                    .padding()
                }
                .onAppear {
                    if let lastIndex = workspace.logs.indices.last {
                        proxy.scrollTo(lastIndex, anchor: .bottom)
                    }
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
    
    private func logColor(for line: String) -> Color {
        if line.lowercased().contains("error") {
            return .red
        } else if line.lowercased().contains("warn") {
            return .orange
        } else if line.hasPrefix("[") {
            return .secondary
        }
        return .primary
    }
}

// MARK: - Port Activity

/// Live log of connections and data moving through one port
struct PortActivityView: View {
    let port: Int
    let onClose: () -> Void
    @EnvironmentObject var manager: WorkspaceManager

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    private var events: [PortEvent] { manager.portEvents[port] ?? [] }
    private var connections: [PortConnection] { manager.openConnections[port] ?? [] }
    private var listener: ListeningPort? { manager.ghostPorts.first { $0.port == port } }

    private var title: String {
        manager.settings.portNames[port] ?? listener?.processName ?? "not listening"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 6) {
                Button {
                    onClose()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.caption)
                }
                .buttonStyle(.plain)

                Circle()
                    .fill(manager.activePorts.contains(port) ? Color.green : Color.secondary.opacity(0.4))
                    .frame(width: 9, height: 9)

                Text(":\(String(port))")
                    .font(.headline)
                    .monospacedDigit()

                Text(title)
                    .font(.headline)
                    .foregroundColor(.secondary)
                    .lineLimit(1)

                Spacer()

                if !events.isEmpty {
                    Button("Clear") {
                        manager.clearEvents(for: port)
                    }
                    .font(.caption)
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                }
            }
            .padding()
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.8))

            Divider()

            // Open connections
            VStack(alignment: .leading, spacing: 4) {
                Text("OPEN CONNECTIONS (\(connections.count))")
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)

                if connections.isEmpty {
                    Text("Nothing is connected right now")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(connections) { connection in
                                HStack {
                                    Text(connection.who)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    Text("in \(WorkspaceManager.bytes(connection.bytesIn)) · out \(WorkspaceManager.bytes(connection.bytesOut))")
                                        .foregroundColor(.secondary)
                                }
                                .font(.system(.caption, design: .monospaced))
                            }
                        }
                    }
                    .frame(maxHeight: 90)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.vertical, 10)

            Divider()

            // Activity log
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        if events.isEmpty {
                            Text("No activity recorded yet. Connections and data amounts appear here as they happen.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        } else {
                            ForEach(events) { event in
                                HStack(alignment: .firstTextBaseline, spacing: 6) {
                                    Text(Self.timeFormatter.string(from: event.time))
                                        .foregroundColor(.secondary)
                                    Text(event.text)
                                        .foregroundColor(color(for: event.kind))
                                        .textSelection(.enabled)
                                }
                                .font(.system(.caption, design: .monospaced))
                                .id(event.id)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                }
                .onAppear {
                    if let last = events.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
                .onChange(of: events.count) { _ in
                    if let last = events.last {
                        proxy.scrollTo(last.id, anchor: .bottom)
                    }
                }
            }
        }
    }

    private func color(for kind: PortEvent.Kind) -> Color {
        switch kind {
        case .opened: return .green
        case .data: return .primary
        case .closed: return .secondary
        }
    }
}

// MARK: - Resize Grip

/// Three diagonal lines in the bottom-right corner, like a classic window grip
struct ResizeGrip: View {
    var body: some View {
        Path { path in
            for step in 1...3 {
                let offset = CGFloat(step * 4)
                path.move(to: CGPoint(x: 15, y: 15 - offset))
                path.addLine(to: CGPoint(x: 15 - offset, y: 15))
            }
        }
        .stroke(Color.secondary.opacity(0.8), lineWidth: 1)
    }
}

// MARK: - Settings View

struct SettingsView: View {
    @Binding var isPresented: Bool
    @EnvironmentObject var manager: WorkspaceManager
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Button {
                    isPresented = false
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                
                Text("Settings")
                    .font(.headline)
                
                Spacer()
                
                if !manager.settings.allowedPorts.isEmpty || !manager.settings.blockedPorts.isEmpty {
                    Button("Clear All") {
                        manager.clearAllFilters()
                    }
                    .font(.caption)
                    .foregroundColor(.red)
                    .buttonStyle(.plain)
                }
            }
            .padding()
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.8))
            
            Divider()
            
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Kill on quit toggle
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(isOn: Binding(
                            get: { manager.settings.killOnQuit },
                            set: { 
                                manager.settings.killOnQuit = $0
                                manager.saveSettings()
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Kill servers on quit")
                                    .font(.body)
                                Text("Stop all managed workspace servers when app quits")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                        .toggleStyle(.switch)
                    }
                    .padding(.bottom, 8)
                    
                    Divider()
                    
                    // Allowed (starred) ports
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "star.fill")
                                .foregroundColor(.yellow)
                            Text("ALLOWED PORTS")
                                .font(.caption)
                                .fontWeight(.semibold)
                                .foregroundColor(.secondary)
                        }
                        
                        if manager.settings.allowedPorts.isEmpty {
                            Text("No starred ports. Star a port to always show it.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .padding(.vertical, 8)
                        } else {
                            FlowLayout(spacing: 6) {
                                ForEach(Array(manager.settings.allowedPorts).sorted(), id: \.self) { port in
                                    HStack(spacing: 4) {
                                        Text(":\(port)")
                                            .font(.caption)
                                            .fontWeight(.medium)
                                        
                                        Button {
                                            manager.unallowPort(port)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.caption2)
                                        }
                                        .buttonStyle(.plain)
                                        .foregroundColor(.secondary)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.green.opacity(0.2))
                                    .cornerRadius(6)
                                }
                            }
                        }
                    }
                    
                    Divider()
                    
                    // Blocked (banned) ports
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: "nosign")
                                .foregroundColor(.red)
                            Text("BLOCKED PORTS")
                                .font(.caption)
                                .fontWeight(.semibold)
                                .foregroundColor(.secondary)
                        }
                        
                        if manager.settings.blockedPorts.isEmpty {
                            Text("No blocked ports. Block a port to hide it.")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .padding(.vertical, 8)
                        } else {
                            FlowLayout(spacing: 6) {
                                ForEach(Array(manager.settings.blockedPorts).sorted(), id: \.self) { port in
                                    HStack(spacing: 4) {
                                        Text(":\(port)")
                                            .font(.caption)
                                            .fontWeight(.medium)
                                        
                                        Button {
                                            manager.unblockPort(port)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.caption2)
                                        }
                                        .buttonStyle(.plain)
                                        .foregroundColor(.secondary)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Color.red.opacity(0.2))
                                    .cornerRadius(6)
                                }
                            }
                        }
                    }
                }
                .padding()
            }
        }
    }
}

// MARK: - Flow Layout (for port chips)

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let result = FlowResult(in: proposal.width ?? 0, subviews: subviews, spacing: spacing)
        return result.size
    }
    
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = FlowResult(in: bounds.width, subviews: subviews, spacing: spacing)
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + result.positions[index].x,
                                       y: bounds.minY + result.positions[index].y),
                          proposal: .unspecified)
        }
    }
    
    struct FlowResult {
        var positions: [CGPoint] = []
        var size: CGSize = .zero
        
        init(in width: CGFloat, subviews: Subviews, spacing: CGFloat) {
            var x: CGFloat = 0
            var y: CGFloat = 0
            var rowHeight: CGFloat = 0
            
            for subview in subviews {
                let size = subview.sizeThatFits(.unspecified)
                
                if x + size.width > width && x > 0 {
                    x = 0
                    y += rowHeight + spacing
                    rowHeight = 0
                }
                
                positions.append(CGPoint(x: x, y: y))
                rowHeight = max(rowHeight, size.height)
                x += size.width + spacing
                
                self.size.width = max(self.size.width, x)
            }
            
            self.size.height = y + rowHeight
        }
    }
}

// MARK: - Add Workspace Overlay

/// Points at an existing group when adding one more project to it
struct WorkspaceGroupRef: Equatable {
    let id: UUID
    let name: String
}

/// A finished project entry handed back by the add screen
struct NewProject {
    let nickname: String
    let path: URL
    let command: String
}

/// One project form on the add screen, while it is being filled in
struct ProjectDraft: Identifiable {
    let id = UUID()
    var nickname = ""
    var path: URL?
    var command = "npm run dev"

    var isComplete: Bool {
        path != nil
            && !nickname.trimmingCharacters(in: .whitespaces).isEmpty
            && !command.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

struct AddWorkspaceOverlay: View {
    @Binding var isPresented: Bool
    var existingGroup: WorkspaceGroupRef? = nil
    let onAdd: ([NewProject], String) -> Void

    @State private var workspaceName = ""
    @State private var drafts: [ProjectDraft] = [ProjectDraft()]

    private let commonCommands = [
        "npm run dev",
        "npm start",
        "yarn dev",
        "pnpm dev",
        "bun dev"
    ]

    /// A name for the whole workspace is only needed when it holds several projects
    private var needsWorkspaceName: Bool {
        existingGroup == nil && drafts.count > 1
    }

    private var screenTitle: String {
        if let group = existingGroup {
            return "Add to \(group.name)"
        }
        return "Add Workspace"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Button {
                    isPresented = false
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.caption)
                }
                .buttonStyle(.plain)

                Text(screenTitle)
                    .font(.headline)
                    .lineLimit(1)

                Spacer()
            }
            .padding()
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.8))

            Divider()

            // Form content
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if needsWorkspaceName {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("WORKSPACE NAME")
                                .font(.caption2)
                                .fontWeight(.semibold)
                                .foregroundColor(.secondary)

                            TextField("e.g., My App", text: $workspaceName)
                                .textFieldStyle(.roundedBorder)
                        }
                    }

                    ForEach($drafts) { $draft in
                        projectForm(for: $draft)
                    }

                    Button {
                        drafts.append(ProjectDraft())
                    } label: {
                        HStack {
                            Image(systemName: "plus.circle.fill")
                            Text("Add another project")
                        }
                        .frame(maxWidth: .infinity)
                        .padding(6)
                    }
                    .buttonStyle(.bordered)
                    .help("For example a backend next to a frontend")
                }
                .padding()
            }

            Divider()

            // Footer
            HStack {
                Button("Cancel") {
                    isPresented = false
                }
                .buttonStyle(.plain)

                Spacer()

                Button(drafts.count > 1 ? "Add \(drafts.count) Projects" : (existingGroup == nil ? "Add Workspace" : "Add Project")) {
                    addWorkspace()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!isValid)
            }
            .padding()
        }
    }

    // MARK: Project form

    private func projectForm(for draft: Binding<ProjectDraft>) -> some View {
        let number = (drafts.firstIndex { $0.id == draft.wrappedValue.id } ?? 0) + 1
        let showsCard = drafts.count > 1

        return VStack(alignment: .leading, spacing: 12) {
            if showsCard {
                HStack {
                    Text("PROJECT \(number)")
                        .font(.caption)
                        .fontWeight(.bold)
                        .foregroundColor(.accentColor)

                    Spacer()

                    Button {
                        drafts.removeAll { $0.id == draft.wrappedValue.id }
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                    .buttonStyle(.plain)
                    .help("Remove this project")
                }
            }

            // Folder picker
            VStack(alignment: .leading, spacing: 4) {
                Text("PROJECT FOLDER")
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)

                if let path = draft.wrappedValue.path {
                    HStack {
                        Image(systemName: "folder.fill")
                            .foregroundColor(.accentColor)
                        Text(path.lastPathComponent)
                            .lineLimit(1)
                        Spacer()
                        Button("Change") {
                            selectFolder(for: draft.wrappedValue.id)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.accentColor)
                    }
                    .padding(8)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .cornerRadius(6)
                } else {
                    Button {
                        selectFolder(for: draft.wrappedValue.id)
                    } label: {
                        HStack {
                            Image(systemName: "folder.badge.plus")
                            Text("Select Folder...")
                        }
                        .frame(maxWidth: .infinity)
                        .padding(8)
                    }
                    .buttonStyle(.bordered)
                }
            }

            // Nickname
            VStack(alignment: .leading, spacing: 4) {
                Text("NICKNAME")
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)

                TextField(number == 1 ? "e.g., Frontend" : "e.g., Backend", text: draft.nickname)
                    .textFieldStyle(.roundedBorder)
            }

            // Command
            VStack(alignment: .leading, spacing: 4) {
                Text("START COMMAND")
                    .font(.caption2)
                    .fontWeight(.semibold)
                    .foregroundColor(.secondary)

                TextField("npm run dev", text: draft.command)
                    .textFieldStyle(.roundedBorder)

                // Quick command buttons
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(commonCommands, id: \.self) { cmd in
                            Button(cmd) {
                                draft.wrappedValue.command = cmd
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                }
            }
        }
        .padding(showsCard ? 10 : 0)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(showsCard ? Color.secondary.opacity(0.08) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(showsCard ? Color.secondary.opacity(0.2) : Color.clear, lineWidth: 1)
        )
    }

    private var isValid: Bool {
        guard !drafts.isEmpty, drafts.allSatisfy({ $0.isComplete }) else { return false }
        if needsWorkspaceName {
            return !workspaceName.trimmingCharacters(in: .whitespaces).isEmpty
        }
        return true
    }

    private func selectFolder(for draftID: UUID) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "Select your project folder"
        panel.prompt = "Select"

        guard panel.runModal() == .OK, let url = panel.url,
              let index = drafts.firstIndex(where: { $0.id == draftID }) else { return }

        drafts[index].path = url

        // Auto-generate nickname from folder name if empty
        if drafts[index].nickname.isEmpty {
            drafts[index].nickname = url.lastPathComponent
                .replacingOccurrences(of: "-", with: " ")
                .replacingOccurrences(of: "_", with: " ")
                .capitalized
        }

        // Try to detect project type for command
        if let detected = detectCommand(at: url) {
            drafts[index].command = detected
        }
    }

    private func detectCommand(at url: URL) -> String? {
        let fileManager = FileManager.default

        if fileManager.fileExists(atPath: url.appendingPathComponent("package.json").path) {
            if let data = try? Data(contentsOf: url.appendingPathComponent("package.json")),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let scripts = json["scripts"] as? [String: String] {
                if scripts["dev"] != nil {
                    return "npm run dev"
                } else if scripts["start"] != nil {
                    return "npm start"
                }
            }
            return nil
        }

        if fileManager.fileExists(atPath: url.appendingPathComponent("Cargo.toml").path) {
            return "cargo run"
        }

        if fileManager.fileExists(atPath: url.appendingPathComponent("go.mod").path) {
            return "go run ."
        }

        return nil
    }

    private func addWorkspace() {
        guard isValid else { return }

        let projects = drafts.compactMap { draft -> NewProject? in
            guard let path = draft.path else { return nil }
            return NewProject(nickname: draft.nickname.trimmingCharacters(in: .whitespaces),
                              path: path,
                              command: draft.command.trimmingCharacters(in: .whitespaces))
        }

        onAdd(projects, workspaceName.trimmingCharacters(in: .whitespaces))
        isPresented = false
    }
}

// MARK: - Edit Workspace Overlay

struct EditWorkspaceOverlay: View {
    let workspace: Workspace
    @Binding var isPresented: Bool
    let onSave: (String, URL, String) -> Void
    
    @State private var nickname: String
    @State private var selectedPath: URL
    @State private var command: String
    @State private var errorMessage: String?
    
    private let commonCommands = [
        "npm run dev",
        "npm start",
        "yarn dev",
        "pnpm dev",
        "bun dev"
    ]
    
    init(workspace: Workspace, isPresented: Binding<Bool>, onSave: @escaping (String, URL, String) -> Void) {
        self.workspace = workspace
        self._isPresented = isPresented
        self.onSave = onSave
        
        // Initialize state with workspace values
        _nickname = State(initialValue: workspace.nickname)
        _selectedPath = State(initialValue: workspace.path)
        _command = State(initialValue: workspace.command)
    }
    
    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                Button {
                    isPresented = false
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                
                Text("Edit Workspace")
                    .font(.headline)
                
                Spacer()
            }
            .padding()
            .background(Color(nsColor: .windowBackgroundColor).opacity(0.8))
            
            Divider()
            
            // Form content
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Error message
                    if let error = errorMessage {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.red)
                            Text(error)
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                        .padding(8)
                        .background(Color.red.opacity(0.1))
                        .cornerRadius(6)
                    }
                    
                    // Folder picker
                    VStack(alignment: .leading, spacing: 4) {
                        Text("PROJECT FOLDER")
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .foregroundColor(.secondary)
                        
                        HStack {
                            Image(systemName: "folder.fill")
                                .foregroundColor(.accentColor)
                            Text(selectedPath.lastPathComponent)
                                .lineLimit(1)
                            Spacer()
                            Button("Change") {
                                selectFolder()
                            }
                            .buttonStyle(.plain)
                            .foregroundColor(.accentColor)
                        }
                        .padding(8)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .cornerRadius(6)
                    }
                    
                    // Nickname
                    VStack(alignment: .leading, spacing: 4) {
                        Text("NICKNAME")
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .foregroundColor(.secondary)
                        
                        TextField("e.g., My App Backend", text: $nickname)
                            .textFieldStyle(.roundedBorder)
                    }
                    
                    // Command
                    VStack(alignment: .leading, spacing: 4) {
                        Text("START COMMAND")
                            .font(.caption2)
                            .fontWeight(.semibold)
                            .foregroundColor(.secondary)
                        
                        TextField("npm run dev", text: $command)
                            .textFieldStyle(.roundedBorder)
                        
                        // Quick command buttons
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 4) {
                                ForEach(commonCommands, id: \.self) { cmd in
                                    Button(cmd) {
                                        command = cmd
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.mini)
                                }
                            }
                        }
                    }
                }
                .padding()
            }
            
            Divider()
            
            // Footer
            HStack {
                Button("Cancel") {
                    isPresented = false
                }
                .buttonStyle(.plain)
                
                Spacer()
                
                Button("Save Changes") {
                    saveChanges()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!isValid)
            }
            .padding()
        }
    }
    
    private var isValid: Bool {
        !nickname.isEmpty && !command.isEmpty
    }
    
    private func selectFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "Select your project folder"
        panel.prompt = "Select"
        
        if panel.runModal() == .OK, let url = panel.url {
            selectedPath = url
        }
    }
    
    private func saveChanges() {
        guard !nickname.isEmpty else {
            errorMessage = "Please enter a nickname"
            return
        }
        
        errorMessage = nil
        onSave(nickname, selectedPath, command)
        isPresented = false
    }
}

#Preview {
    ContentView()
        .environmentObject(WorkspaceManager())
}
