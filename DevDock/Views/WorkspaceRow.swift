import SwiftUI

struct WorkspaceRow: View {
    let workspace: Workspace
    let isHovered: Bool
    let onToggle: () -> Void
    let onDelete: () -> Void
    let onShowLogs: () -> Void
    let onEdit: () -> Void
    
    @State private var isExpanded = false
    @State private var isConfirmingDelete = false
    @State private var isAnimating = false  // Debounce flag
    
    var body: some View {
        VStack(spacing: 0) {
            // Main row
            HStack(spacing: 10) {
                // Status indicator
                statusDot
                
                // Info
                VStack(alignment: .leading, spacing: 2) {
                    Text(workspace.nickname)
                        .font(.system(.body, design: .rounded))
                        .fontWeight(.medium)
                    
                    HStack(spacing: 4) {
                        if let port = workspace.port {
                            Text(":\(port)")
                                .font(.caption)
                                .fontWeight(.semibold)
                                .foregroundColor(.accentColor)
                        }
                        
                        Text(workspace.path.lastPathComponent)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }
                
                Spacer()
                
                // Action buttons (show on hover or when expanded)
                if isHovered || isExpanded || workspace.isRunning {
                    actionButtons
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
            .onTapGesture(count: 1) {
                // Debounce rapid clicks to prevent crash
                guard !isAnimating else { return }
                isAnimating = true
                
                // No animation to avoid SwiftUI constraint layout crash in MenuBarExtra
                isExpanded.toggle()
                isConfirmingDelete = false
                
                // Reset debounce after a short delay
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                    isAnimating = false
                }
            }
            
            // Expanded content
            if isExpanded {
                expandedContent
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isHovered || isExpanded ? Color(nsColor: .selectedContentBackgroundColor).opacity(0.3) : Color.clear)
        )
    }
    
    // MARK: - Status Dot
    
    private var statusDot: some View {
        Circle()
            .fill(statusColor)
            .frame(width: 10, height: 10)
            .overlay(
                Circle()
                    .stroke(statusColor.opacity(0.5), lineWidth: 2)
                    .scaleEffect(workspace.isRunning ? 1.5 : 1)
                    .opacity(workspace.isRunning ? 0 : 1)
            )
            .animation(workspace.isRunning ? .easeInOut(duration: 1).repeatForever(autoreverses: true) : .default, value: workspace.isRunning)
    }
    
    private var statusColor: Color {
        workspace.isRunning ? .green : .gray
    }
    
    // MARK: - Action Buttons
    
    private var actionButtons: some View {
        HStack(spacing: 8) {
            // Toggle button
            Button {
                onToggle()
            } label: {
                Image(systemName: workspace.isRunning ? "stop.fill" : "play.fill")
                    .font(.caption)
                    .foregroundColor(workspace.isRunning ? .red : .green)
            }
            .buttonStyle(.plain)
            .help(workspace.isRunning ? "Stop Server" : "Start Server")
        }
    }
    
    // MARK: - Expanded Content
    
    private var expandedContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
                .padding(.horizontal, 10)
            
            // Command
            HStack {
                Image(systemName: "terminal")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(workspace.command)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            
            // Path
            HStack {
                Image(systemName: "folder")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Text(workspace.path.path)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .help(workspace.path.path)
            }
            .padding(.horizontal, 10)
            
            // Actions
            HStack(spacing: 12) {
                if workspace.isRunning, let port = workspace.port {
                    Button {
                        if let url = URL(string: "http://localhost:\(port)") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        Label("Open", systemImage: "safari")
                            .font(.caption)
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.accentColor)
                }
                
                Button {
                    onEdit()
                } label: {
                    Label("Edit", systemImage: "pencil")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                
                Button {
                    onShowLogs()
                } label: {
                    Label("Logs", systemImage: "doc.text")
                        .font(.caption)
                }
                .buttonStyle(.plain)
                
                Spacer()
                
                // Inline delete confirmation
                if isConfirmingDelete {
                    HStack(spacing: 6) {
                        Text("Delete?")
                            .font(.caption)
                            .foregroundColor(.red)
                        
                        Button {
                            onDelete()
                        } label: {
                            Text("Yes")
                                .font(.caption)
                                .fontWeight(.semibold)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.red)
                        
                        Button {
                            withAnimation {
                                isConfirmingDelete = false
                            }
                        } label: {
                            Text("No")
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.red.opacity(0.1))
                    .cornerRadius(4)
                } else {
                    Button {
                        withAnimation {
                            isConfirmingDelete = true
                        }
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                    .buttonStyle(.plain)
                    .help("Remove Workspace")
                }
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
        }
    }
}

#Preview {
    VStack {
        WorkspaceRow(
            workspace: Workspace(
                nickname: "Analytico Backend",
                path: URL(fileURLWithPath: "/Users/rayan/code/analytico"),
                command: "npm run dev"
            ),
            isHovered: true,
            onToggle: {},
            onDelete: {},
            onShowLogs: {},
            onEdit: {}
        )
    }
    .padding()
    .frame(width: 300)
}
