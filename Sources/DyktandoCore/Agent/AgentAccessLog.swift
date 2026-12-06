import Foundation

/// One search an agent or the command-line tool ran against the archive. The log records what
/// was asked and how much came back, never the dictations themselves.
public struct AgentAccessRecord: Equatable, Codable, Sendable {
    public let date: Date
    /// `mcp` or `cli`.
    public let source: String
    public let tool: String
    public let arguments: [String: JSONValue]
    /// Number of dictations returned; nil when the call failed.
    public let results: Int?
    public let error: String?

    public init(date: Date, source: String, tool: String, arguments: [String: JSONValue], results: Int?, error: String?) {
        self.date = date
        self.source = source
        self.tool = tool
        self.arguments = arguments
        self.results = results
        self.error = error
    }
}

/// Appends access records to a local file, one JSON object per line.
public actor AgentAccessLog {
    public static var defaultURL: URL {
        AppPaths.supportDirectory.appendingPathComponent("agent-access.log")
    }

    private let url: URL

    public init(url: URL = AgentAccessLog.defaultURL) {
        self.url = url
    }

    /// Logging must never break a search, so failures go to the system log only.
    public func append(_ record: AgentAccessRecord) {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let line = try encoder.encode(record) + Data("\n".utf8)
            if !FileManager.default.fileExists(atPath: url.path) {
                try AppPaths.ensureDirectory(url.deletingLastPathComponent())
                FileManager.default.createFile(atPath: url.path, contents: nil, attributes: [.posixPermissions: 0o600])
            }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
        } catch {
            Log.pipeline.error("Could not write the agent access log: \(error.localizedDescription)")
        }
    }
}
