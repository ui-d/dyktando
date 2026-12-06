import Foundation

/// A tool offered to AI agents. Every tool here only reads.
public struct MCPTool: Sendable {
    public let name: String
    public let title: String
    public let description: String
    /// A JSON Schema object describing the arguments.
    public let inputSchema: JSONValue

    public init(name: String, title: String, description: String, inputSchema: JSONValue) {
        self.name = name
        self.title = title
        self.description = description
        self.inputSchema = inputSchema
    }
}

public struct MCPToolResult: Equatable, Sendable {
    public let text: String
    public let isError: Bool

    public init(text: String, isError: Bool) {
        self.text = text
        self.isError = isError
    }
}

public protocol MCPToolProvider: Sendable {
    var tools: [MCPTool] { get }
    /// Nil when there is no tool with that name.
    func call(_ name: String, arguments: [String: JSONValue]) async -> MCPToolResult?
}

/// A minimal Model Context Protocol server for the stdio transport: one JSON-RPC message per
/// line in, at most one line out. Tools only.
///
/// It serves both protocol eras. Clients on 2026-07-28 send no handshake and put the protocol
/// version in each request's `_meta`; older clients start with `initialize`. The server keeps
/// no state between requests, so either kind can be answered at any time.
public struct MCPServer: Sendable {
    public static let modernVersions = ["2026-07-28"]
    public static let legacyVersions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    private enum Meta {
        static let protocolVersion = "io.modelcontextprotocol/protocolVersion"
        static let clientCapabilities = "io.modelcontextprotocol/clientCapabilities"
        static let serverInfo = "io.modelcontextprotocol/serverInfo"
    }

    private enum Code {
        static let parseError = -32700
        static let invalidRequest = -32600
        static let methodNotFound = -32601
        static let invalidParams = -32602
        static let unsupportedProtocolVersion = -32022
    }

    /// How long a client may cache the tool list and server description: they never change
    /// while the process runs.
    private static let cacheMilliseconds = 3_600_000

    private let name: String
    private let title: String
    private let version: String
    private let instructions: String
    private let provider: any MCPToolProvider

    public init(name: String, title: String, version: String, instructions: String, provider: any MCPToolProvider) {
        self.name = name
        self.title = title
        self.version = version
        self.instructions = instructions
        self.provider = provider
    }

    /// Handles one line from the client. Returns the line to send back, or nil when the message
    /// needs no reply (notifications, responses, blank lines).
    public func handle(_ line: Data) async -> Data? {
        guard line.contains(where: { !$0.isASCIIWhitespace }) else { return nil }
        guard let message = JSONValue.parse(line) else {
            return failure(id: .null, code: Code.parseError, message: "Parse error: invalid JSON")
        }
        guard let fields = message.objectValue else {
            return failure(id: .null, code: Code.invalidRequest, message: "A message must be a JSON object")
        }
        guard let method = fields["method"]?.stringValue else {
            // A response to something we never asked: ignore it.
            if fields["result"] != nil || fields["error"] != nil { return nil }
            return failure(id: fields["id"] ?? .null, code: Code.invalidRequest, message: "The request has no method")
        }
        // No id means a notification, which is never answered.
        guard let id = fields["id"] else { return nil }
        switch id {
        case .string, .integer, .null: break
        default: return failure(id: .null, code: Code.invalidRequest, message: "The request id must be a string or an integer")
        }
        let params = fields["params"] ?? .object([:])

        if method == "initialize" {
            return success(id: id, result: initializeResult(requested: params["protocolVersion"]?.stringValue))
        }

        var isModern = false
        if let requested = params["_meta"]?[Meta.protocolVersion]?.stringValue {
            guard Self.modernVersions.contains(requested) else {
                return failure(
                    id: id,
                    code: Code.unsupportedProtocolVersion,
                    message: "Unsupported protocol version",
                    data: [
                        "supported": .array((Self.modernVersions + Self.legacyVersions).map(JSONValue.string)),
                        "requested": .string(requested),
                    ]
                )
            }
            guard params["_meta"]?[Meta.clientCapabilities] != nil else {
                return failure(id: id, code: Code.invalidParams, message: "Missing \(Meta.clientCapabilities) in _meta")
            }
            isModern = true
        }

        switch method {
        case "ping":
            return success(id: id, result: finished([:], isModern: isModern))
        case "server/discover":
            return success(id: id, result: discoverResult())
        case "tools/list":
            var result: [String: JSONValue] = ["tools": .array(provider.tools.map(describe))]
            if isModern {
                result["ttlMs"] = .integer(Self.cacheMilliseconds)
                result["cacheScope"] = "public"
            }
            return success(id: id, result: finished(result, isModern: isModern))
        case "tools/call":
            return await callTool(id: id, params: params, isModern: isModern)
        default:
            return failure(id: id, code: Code.methodNotFound, message: "Method not found: \(method)")
        }
    }

    // MARK: Results

    private var serverInfo: JSONValue {
        ["name": .string(name), "title": .string(title), "version": .string(version)]
    }

    /// The legacy handshake: echo the client's version when we support it, else offer our newest.
    private func initializeResult(requested: String?) -> JSONValue {
        let negotiated = requested.flatMap { Self.legacyVersions.contains($0) ? $0 : nil } ?? Self.legacyVersions[0]
        return [
            "protocolVersion": .string(negotiated),
            "capabilities": ["tools": [:]],
            "serverInfo": serverInfo,
            "instructions": .string(instructions),
        ]
    }

    private func discoverResult() -> JSONValue {
        finished([
            "supportedVersions": .array(Self.modernVersions.map(JSONValue.string)),
            "capabilities": ["tools": [:]],
            "instructions": .string(instructions),
            "ttlMs": .integer(Self.cacheMilliseconds),
            "cacheScope": "public",
        ], isModern: true)
    }

    private func describe(_ tool: MCPTool) -> JSONValue {
        [
            "name": .string(tool.name),
            "title": .string(tool.title),
            "description": .string(tool.description),
            "inputSchema": tool.inputSchema,
            "annotations": ["readOnlyHint": true, "openWorldHint": false],
        ]
    }

    private func callTool(id: JSONValue, params: JSONValue, isModern: Bool) async -> Data {
        guard let toolName = params["name"]?.stringValue else {
            return failure(id: id, code: Code.invalidParams, message: "Invalid params for tools/call: 'name' must be a string")
        }
        let arguments: [String: JSONValue]
        switch params["arguments"] {
        case nil, .null?: arguments = [:]
        case .object(let fields)?: arguments = fields
        default:
            return failure(id: id, code: Code.invalidParams, message: "Invalid params for tools/call: 'arguments' must be an object")
        }
        guard let outcome = await provider.call(toolName, arguments: arguments) else {
            return failure(id: id, code: Code.invalidParams, message: "Unknown tool: \(toolName)")
        }
        let result: [String: JSONValue] = [
            "content": [["type": "text", "text": .string(outcome.text)]],
            "isError": .bool(outcome.isError),
        ]
        return success(id: id, result: finished(result, isModern: isModern))
    }

    /// Adds the fields 2026-07-28 requires on every result. Older clients get results without them.
    private func finished(_ result: [String: JSONValue], isModern: Bool) -> JSONValue {
        guard isModern else { return .object(result) }
        var result = result
        result["resultType"] = "complete"
        result["_meta"] = [Meta.serverInfo: serverInfo]
        return .object(result)
    }

    // MARK: Envelopes

    private func success(id: JSONValue, result: JSONValue) -> Data {
        JSONValue.object(["jsonrpc": "2.0", "id": id, "result": result]).serialized()
    }

    private func failure(id: JSONValue, code: Int, message: String, data: JSONValue? = nil) -> Data {
        var error: [String: JSONValue] = ["code": .integer(code), "message": .string(message)]
        if let data { error["data"] = data }
        return JSONValue.object(["jsonrpc": "2.0", "id": id, "error": .object(error)]).serialized()
    }
}

private extension UInt8 {
    var isASCIIWhitespace: Bool { self == 0x20 || self == 0x09 || self == 0x0A || self == 0x0D }
}
