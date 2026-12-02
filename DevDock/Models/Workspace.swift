import Foundation

/// Represents a workspace/project with a dev server
struct Workspace: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var nickname: String
    var path: URL
    var command: String = "npm run dev"
    var isRunning: Bool = false
    var processId: pid_t? = nil
    var port: Int? = nil
    var logs: [String] = []

    /// Projects that belong together (for example a frontend and its
    /// backend) share a group id and a group name. Nil for a project that
    /// stands on its own.
    var groupID: UUID? = nil
    var groupName: String? = nil

    // Codable conformance - processId, isRunning, logs are runtime state
    enum CodingKeys: String, CodingKey {
        case id, nickname, path, command, groupID, groupName
}
    
    init(id: UUID = UUID(), nickname: String, path: URL, command: String = "npm run dev",
         groupID: UUID? = nil, groupName: String? = nil) {
        self.id = id
        self.nickname = nickname
        self.path = path
        self.command = command
        self.groupID = groupID
        self.groupName = groupName
    }
    
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        nickname = try container.decode(String.self, forKey: .nickname)
        path = try container.decode(URL.self, forKey: .path)
        command = try container.decode(String.self, forKey: .command)
        // Older save files have no group fields
        groupID = try container.decodeIfPresent(UUID.self, forKey: .groupID)
        groupName = try container.decodeIfPresent(String.self, forKey: .groupName)
// Runtime state defaults
        isRunning = false
        processId = nil
        port = nil
        logs = []
    }
    
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(nickname, forKey: .nickname)
        try container.encode(path, forKey: .path)
        try container.encode(command, forKey: .command)
        try container.encodeIfPresent(groupID, forKey: .groupID)
        try container.encodeIfPresent(groupName, forKey: .groupName)
}
}
