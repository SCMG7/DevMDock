import SwiftUI

struct GhostPortRow: View {
    let port: ListeningPort
    let isAllowed: Bool
    let onKill: () -> Void
    let onAllow: () -> Void
    let onBlock: () -> Void
    let onUnallow: () -> Void
    var customName: String? = nil
    var isActive: Bool = false
    var onOpen: () -> Void = {}
    var onRename: (String) -> Void = { _ in }
    
    @State private var isHovered = false
    @State private var isConfirmingKill = false
    @State private var isRenaming = false
    @State private var draftName = ""
    @FocusState private var nameFieldFocused: Bool
    
    var body: some View {
        HStack(spacing: 8) {
            // Status indicator
            // Green while data is moving through the port, grey when idle
            Circle()
                .fill(isActive ? Color.green : Color.secondary.opacity(0.4))
                .frame(width: 9, height: 9)
                .help(isActive ? "Traffic in the last few seconds" : "Listening, no traffic right now")
            
            // Port info
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(":\(port.port)")
                        .font(.system(.subheadline, design: .rounded))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundColor(isActive ? .green : .secondary)
                    
                    if isAllowed {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundColor(.yellow)
                    }
                    
                    if isRenaming {
                        TextField(port.processName, text: $draftName)
                            .textFieldStyle(.roundedBorder)
                            .font(.body)
                            .focused($nameFieldFocused)
                            .onSubmit { commitRename() }
                            .onExitCommand { isRenaming = false }
                    } else if let customName {
                        Text(customName)
                            .font(.body)
                            .fontWeight(.semibold)
                            .lineLimit(1)
                    } else {
                        Text(port.processName)
                            .font(.body)
                            .lineLimit(1)
                    }
                }
                
                Text(customName == nil ? "PID: \(port.pid)" : "\(port.processName) · PID: \(port.pid)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            
            Spacer()
            
            // Actions
            if isRenaming {
                HStack(spacing: 6) {
                    Button {
                        commitRename()
                    } label: {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                    .buttonStyle(.plain)
                    .help("Save name (leave empty to reset)")
                    
                    Button {
                        isRenaming = false
                    } label: {
                        Image(systemName: "xmark.circle")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Cancel")
                }
            } else if isHovered || isConfirmingKill {
                if isConfirmingKill {
                    // Inline kill confirmation
                    HStack(spacing: 4) {
                        Text("Kill?")
                            .font(.caption2)
                            .foregroundColor(.red)
                        
                        Button {
                            onKill()
                            isConfirmingKill = false
                        } label: {
                            Text("Yes")
                                .font(.caption2)
                                .fontWeight(.semibold)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.red)
                        
                        Button {
                            withAnimation {
                                isConfirmingKill = false
                            }
                        } label: {
                            Text("No")
                                .font(.caption2)
                        }
                        .buttonStyle(.plain)
                        .foregroundColor(.secondary)
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(Color.red.opacity(0.1))
                    .cornerRadius(4)
                } else {
                    HStack(spacing: 6) {
                        // Rename button
                        Button {
                            draftName = customName ?? ""
                            isRenaming = true
                            nameFieldFocused = true
                        } label: {
                            Image(systemName: "pencil")
                                .font(.caption)
                                .foregroundColor(.accentColor)
                        }
                        .buttonStyle(.plain)
                        .help("Rename")
                        
                        // Star/Unstar button
                        if isAllowed {
                            Button {
                                onUnallow()
                            } label: {
                                Image(systemName: "star.slash.fill")
                                    .font(.caption)
                                    .foregroundColor(.yellow)
                            }
                            .buttonStyle(.plain)
                            .help("Remove from favorites")
                        } else {
                            Button {
                                onAllow()
                            } label: {
                                Image(systemName: "star")
                                    .font(.caption)
                                    .foregroundColor(.yellow)
                            }
                            .buttonStyle(.plain)
                            .help("Add to favorites (always show)")
                        }
                        
                        // Ban button
                        Button {
                            onBlock()
                        } label: {
                            Image(systemName: "nosign")
                                .font(.caption)
                                .foregroundColor(.orange)
                        }
                        .buttonStyle(.plain)
                        .help("Block (never show)")
                        
                        // Kill button
                        Button {
                            withAnimation {
                                isConfirmingKill = true
                            }
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                        .buttonStyle(.plain)
                        .help("Kill process")
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture {
            // Clicking the row opens its activity log
            if !isRenaming && !isConfirmingKill {
                onOpen()
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isHovered ? (isActive ? Color.green.opacity(0.12) : Color.secondary.opacity(0.12)) : Color.clear)
        )
        .onHover { hovering in
            isHovered = hovering
            if !hovering {
                isConfirmingKill = false
            }
        }
    }
    
    private func commitRename() {
        onRename(draftName)
        isRenaming = false
    }
}

#Preview {
    VStack {
        GhostPortRow(
            port: ListeningPort(port: 3000, processName: "node", pid: 12345),
            isAllowed: true,
            onKill: {},
            onAllow: {},
            onBlock: {},
            onUnallow: {}
        )
        GhostPortRow(
            port: ListeningPort(port: 8080, processName: "python3", pid: 67890),
            isAllowed: false,
            onKill: {},
            onAllow: {},
            onBlock: {},
            onUnallow: {}
        )
    }
    .padding()
    .frame(width: 300)
}
