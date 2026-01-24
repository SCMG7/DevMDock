import SwiftUI

struct GhostPortRow: View {
    let port: ListeningPort
    let isAllowed: Bool
    let onKill: () -> Void
    let onAllow: () -> Void
    let onBlock: () -> Void
    let onUnallow: () -> Void
    
    @State private var isHovered = false
    @State private var isConfirmingKill = false
    
    var body: some View {
        HStack(spacing: 8) {
            // Status indicator
            Circle()
                .fill(isAllowed ? Color.green : Color.orange)
                .frame(width: 10, height: 10)
            
            // Port info
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(":\(port.port)")
                        .font(.system(.body, design: .rounded))
                        .fontWeight(.semibold)
                        .foregroundColor(isAllowed ? .green : .orange)
                    
                    if isAllowed {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundColor(.yellow)
                    }
                    
                    Text(port.processName)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                
                Text("PID: \(port.pid)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            // Actions
            if isHovered || isConfirmingKill {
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
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isHovered ? (isAllowed ? Color.green.opacity(0.1) : Color.orange.opacity(0.1)) : Color.clear)
        )
        .onHover { hovering in
            isHovered = hovering
            if !hovering {
                isConfirmingKill = false
            }
        }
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
