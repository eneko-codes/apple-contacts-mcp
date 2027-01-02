import Foundation

public enum ContactsMCPServer {

    public static let name = "apple-contacts-mcp"
    public static let version = "3.1.0"

    public static func run(
        store: any ContactStore = SystemContactStore(), person: (any PersonStore)? = nil
    ) async {
        Diagnostics.started(version: version)
        await serveStandardStreams(
            handler: handler(tools: ContactTools(store: store, person: person), log: CallLog(server: name).append))
    }

    public static func handler(tools: ContactTools, log: @escaping @Sendable (String) -> Void) -> MCPHandler {
        MCPHandler(
            name: name, version: version,
            catalog: ToolCatalog.all(), tools: FolderChoosing(tools, server: name), log: log)
    }
}
