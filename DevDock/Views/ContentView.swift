import SwiftUI

struct ContentView: View {
    @EnvironmentObject var manager: WorkspaceManager
    @State private var showAddOverlay = false
    @State private var showSettingsOverlay = false
    @State private var hoveredWorkspace: UUID?
    @State private var showLogsForWorkspace: Workspace?
    @State private var editingWorkspace: Workspace?
    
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
        }
        .frame(width: 320)
        .frame(height: 350)
        // Note: Removed fixedSize and animations to prevent SwiftUI constraint crashes in MenuBarExtra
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
            
            Text("DevDock")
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
                .font(.system(size: 40))
                .foregroundColor(.secondary)
            
            Text("No Workspaces")
                .font(.headline)
                .foregroundColor(.secondary)
            
            Text("Add a project folder to get started")
                .font(.caption)
                .foregroundColor(.secondary)
            
            Button("Add Workspace") {
                showAddOverlay = true
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
    
    // MARK: - Workspaces Section
    
    private var workspacesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("WORKSPACES")
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)
            
            LazyVStack(spacing: 6) {
                ForEach(manager.workspaces) { workspace in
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
            }
        }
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
                
                // Show blocked count if any (fixed width to prevent layout shift)
                if !manager.settings.blockedPorts.isEmpty {
                    Text("\(manager.settings.blockedPorts.count) hidden")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .frame(minWidth: 60, alignment: .trailing)
                }
            }
            
            if manager.filteredGhostPorts.isEmpty {
                HStack {
                    Spacer()
                    VStack(spacing: 4) {
                        Image(systemName: "checkmark.circle")
                            .font(.title2)
                            .foregroundColor(.green)
                        Text("No ghost ports")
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
                            onUnallow: { manager.unallowPort(port.port) }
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
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.5))
    }
    
    // MARK: - Add Workspace Overlay
    
    private var addWorkspaceOverlay: some View {
        VStack(spacing: 0) {
            AddWorkspaceOverlay(
                isPresented: $showAddOverlay,
                onAdd: { nickname, path, command in
                    manager.addWorkspace(nickname: nickname, path: path, command: command)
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

struct AddWorkspaceOverlay: View {
    @Binding var isPresented: Bool
    let onAdd: (String, URL, String) -> Void
    
    @State private var nickname = ""
    @State private var selectedPath: URL?
    @State private var command = "npm run dev"
    @State private var errorMessage: String?
    
    private let commonCommands = [
        "npm run dev",
        "npm start",
        "yarn dev",
        "pnpm dev",
        "bun dev"
    ]
    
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
                
                Text("Add Workspace")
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
                        
                        if let path = selectedPath {
                            HStack {
                                Image(systemName: "folder.fill")
                                    .foregroundColor(.accentColor)
                                Text(path.lastPathComponent)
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
                        } else {
                            Button {
                                selectFolder()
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
                
                Button("Add Workspace") {
                    addWorkspace()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!isValid)
            }
            .padding()
        }
    }
    
    private var isValid: Bool {
        selectedPath != nil && !nickname.isEmpty && !command.isEmpty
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
            
            // Auto-generate nickname from folder name if empty
            if nickname.isEmpty {
                nickname = url.lastPathComponent
                    .replacingOccurrences(of: "-", with: " ")
                    .replacingOccurrences(of: "_", with: " ")
                    .capitalized
            }
            
            // Try to detect project type for command
            detectProjectType(at: url)
        }
    }
    
    private func detectProjectType(at url: URL) {
        let fileManager = FileManager.default
        
        if fileManager.fileExists(atPath: url.appendingPathComponent("package.json").path) {
            if let data = try? Data(contentsOf: url.appendingPathComponent("package.json")),
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let scripts = json["scripts"] as? [String: String] {
                if scripts.keys.contains("dev") {
                    command = "npm run dev"
                } else if scripts.keys.contains("start") {
                    command = "npm start"
                }
            }
            return
        }
        
        if fileManager.fileExists(atPath: url.appendingPathComponent("Cargo.toml").path) {
            command = "cargo run"
            return
        }
        
        if fileManager.fileExists(atPath: url.appendingPathComponent("go.mod").path) {
            command = "go run ."
            return
        }
    }
    
    private func addWorkspace() {
        guard let path = selectedPath else {
            errorMessage = "Please select a project folder"
            return
        }
        
        guard !nickname.isEmpty else {
            errorMessage = "Please enter a nickname"
            return
        }
        
        errorMessage = nil
        onAdd(nickname, path, command)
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
