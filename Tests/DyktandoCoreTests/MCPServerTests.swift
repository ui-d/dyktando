import Foundation
import Testing
@testable import DyktandoCore

private struct EchoTools: MCPToolProvider {
    let tools = [
        MCPTool(
            name: "echo",
            title: "Echo",
            description: "Returns its input.",
            inputSchema: ["type": "object", "properties": ["text": ["type": "string"]]]
        ),
    ]

    func call(_ name: String, arguments: [String: JSONValue]) async -> MCPToolResult? {
        guard name == "echo" else { return nil }
        guard let text = arguments["text"]?.stringValue else {
            return MCPToolResult(text: "text is required", isError: true)
        }
        return MCPToolResult(text: text, isError: false)
    }
}

@Suite struct MCPServerTests {
    private let modernMeta: JSONValue = [
        "io.modelcontextprotocol/protocolVersion": "2026-07-28",
        "io.modelcontextprotocol/clientCapabilities": [:],
    ]

    private func makeServer() -> MCPServer {
        MCPServer(name: "dyktando", title: "Dyktando", version: "1.0", instructions: "Search dictations.", provider: EchoTools())
    }

    private func send(_ server: MCPServer, _ message: JSONValue) async throws -> JSONValue {
        let reply = try #require(await server.handle(message.serialized()))
        #expect(!reply.contains(UInt8(ascii: "\n")))
        return try #require(JSONValue.parse(reply))
    }

    private func request(_ id: JSONValue, _ method: String, _ params: JSONValue? = nil) -> JSONValue {
        var fields: [String: JSONValue] = ["jsonrpc": "2.0", "id": id, "method": .string(method)]
        if let params { fields["params"] = params }
        return .object(fields)
    }

    // MARK: Legacy handshake (2025-11-25 and earlier)

    @Test func initializeEchoesASupportedLegacyVersion() async throws {
        let reply = try await send(makeServer(), request(1, "initialize", ["protocolVersion": "2025-06-18", "capabilities": [:]]))
        #expect(reply["id"] == 1)
        let result = try #require(reply["result"])
        #expect(result["protocolVersion"] == "2025-06-18")
        #expect(result["capabilities"] == ["tools": [:]])
        #expect(result["serverInfo"]?["name"] == "dyktando")
        #expect(result["serverInfo"]?["version"] == "1.0")
        #expect(result["instructions"] == "Search dictations.")
        #expect(result["resultType"] == nil)
    }

    @Test func initializeAnswersAnUnknownVersionWithTheLatestLegacyOne() async throws {
        let reply = try await send(makeServer(), request(1, "initialize", ["protocolVersion": "1999-01-01"]))
        #expect(reply["result"]?["protocolVersion"] == "2025-11-25")
    }

    @Test func legacySessionListsAndCallsToolsWithoutModernFields() async throws {
        let server = makeServer()
        _ = try await send(server, request(1, "initialize", ["protocolVersion": "2025-11-25"]))
        #expect(await server.handle(JSONValue.object(["jsonrpc": "2.0", "method": "notifications/initialized"]).serialized()) == nil)

        let list = try await send(server, request(2, "tools/list"))
        let tool = try #require(list["result"]?["tools"]?[0])
        #expect(tool["name"] == "echo")
        #expect(tool["inputSchema"]?["type"] == "object")
        #expect(tool["annotations"]?["readOnlyHint"] == true)
        #expect(list["result"]?["resultType"] == nil)

        let call = try await send(server, request("abc", "tools/call", ["name": "echo", "arguments": ["text": "cześć"]]))
        #expect(call["id"] == "abc")
        #expect(call["result"]?["content"] == [["type": "text", "text": "cześć"]])
        #expect(call["result"]?["isError"] == false)
    }

    @Test func modernPingCarriesResultType() async throws {
        let reply = try await send(makeServer(), request(7, "ping", ["_meta": modernMeta]))
        #expect(reply["result"]?["resultType"] == "complete")
    }

    @Test func idsMustBeStringsIntegersOrNull() async throws {
        let server = makeServer()
        for id: JSONValue in [1.5, ["a": 1], [1], true] {
            let reply = try await send(server, request(id, "ping"))
            #expect(reply["error"]?["code"] == -32600)
            #expect(reply["id"] == .null)
        }
        let nullID = try await send(server, request(.null, "ping"))
        #expect(nullID["result"] == [:])
    }

    @Test func pingIsAnsweredWithAnEmptyResult() async throws {
        let reply = try await send(makeServer(), request(7, "ping"))
        #expect(reply["result"] == [:])
    }

    // MARK: Stateless requests (2026-07-28)

    @Test func discoverDescribesTheServer() async throws {
        let reply = try await send(makeServer(), request("d1", "server/discover", ["_meta": modernMeta]))
        let result = try #require(reply["result"])
        #expect(result["resultType"] == "complete")
        #expect(result["supportedVersions"] == ["2026-07-28"])
        #expect(result["capabilities"] == ["tools": [:]])
        #expect(result["_meta"]?["io.modelcontextprotocol/serverInfo"]?["name"] == "dyktando")
        #expect(result["ttlMs"] != nil)
        #expect(result["cacheScope"] == "public")
    }

    @Test func modernRequestsNeedNoHandshakeAndCarryResultType() async throws {
        let server = makeServer()
        let list = try await send(server, request(1, "tools/list", ["_meta": modernMeta]))
        #expect(list["result"]?["resultType"] == "complete")
        #expect(list["result"]?["ttlMs"] != nil)
        #expect(list["result"]?["cacheScope"] == "public")
        #expect(list["result"]?["tools"]?[0]?["name"] == "echo")

        let call = try await send(server, request(2, "tools/call", ["name": "echo", "arguments": ["text": "hi"], "_meta": modernMeta]))
        #expect(call["result"]?["resultType"] == "complete")
        #expect(call["result"]?["content"]?[0]?["text"] == "hi")
        #expect(call["result"]?["_meta"]?["io.modelcontextprotocol/serverInfo"]?["name"] == "dyktando")
    }

    @Test func anUnsupportedModernVersionListsTheSupportedOnes() async throws {
        let meta: JSONValue = [
            "io.modelcontextprotocol/protocolVersion": "2030-01-01",
            "io.modelcontextprotocol/clientCapabilities": [:],
        ]
        let reply = try await send(makeServer(), request(1, "tools/list", ["_meta": meta]))
        #expect(reply["error"]?["code"] == -32022)
        #expect(reply["error"]?["data"]?["requested"] == "2030-01-01")
        #expect(reply["error"]?["data"]?["supported"] == ["2026-07-28", "2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"])
    }

    @Test func aModernRequestWithoutClientCapabilitiesIsInvalid() async throws {
        let meta: JSONValue = ["io.modelcontextprotocol/protocolVersion": "2026-07-28"]
        let reply = try await send(makeServer(), request(1, "tools/list", ["_meta": meta]))
        #expect(reply["error"]?["code"] == -32602)
    }

    // MARK: Errors

    @Test func toolFailuresAreResultsNotProtocolErrors() async throws {
        let reply = try await send(makeServer(), request(1, "tools/call", ["name": "echo", "arguments": [:]]))
        #expect(reply["error"] == nil)
        #expect(reply["result"]?["isError"] == true)
        #expect(reply["result"]?["content"]?[0]?["text"] == "text is required")
    }

    @Test func unknownToolAndBadArgumentsAreInvalidParams() async throws {
        let server = makeServer()
        let unknown = try await send(server, request(1, "tools/call", ["name": "nope"]))
        #expect(unknown["error"]?["code"] == -32602)
        #expect(unknown["error"]?["message"] == "Unknown tool: nope")
        let bad = try await send(server, request(2, "tools/call", ["name": "echo", "arguments": "text"]))
        #expect(bad["error"]?["code"] == -32602)
        let nameless = try await send(server, request(3, "tools/call", [:]))
        #expect(nameless["error"]?["code"] == -32602)
    }

    @Test func unknownMethodIsMethodNotFound() async throws {
        let reply = try await send(makeServer(), request(1, "resources/list"))
        #expect(reply["error"]?["code"] == -32601)
        #expect(reply["id"] == 1)
    }

    @Test func invalidJSONIsAParseErrorWithNullID() async throws {
        let server = makeServer()
        let reply = try #require(await server.handle(Data("{not json".utf8)))
        let parsed = try #require(JSONValue.parse(reply))
        #expect(parsed["error"]?["code"] == -32700)
        #expect(parsed["id"] == .null)
    }

    @Test func nonRequestsGetNoReply() async {
        let server = makeServer()
        #expect(await server.handle(JSONValue.object(["jsonrpc": "2.0", "method": "notifications/cancelled", "params": ["requestId": 1]]).serialized()) == nil)
        #expect(await server.handle(JSONValue.object(["jsonrpc": "2.0", "id": 5, "result": [:]]).serialized()) == nil)
        #expect(await server.handle(Data("   ".utf8)) == nil)
    }

    @Test func aRequestThatIsNotAnObjectIsInvalid() async throws {
        let reply = try #require(await makeServer().handle(Data("[1,2]".utf8)))
        #expect(JSONValue.parse(reply)?["error"]?["code"] == -32600)
    }
}

@Suite struct JSONValueTests {
    @Test func roundTripsThroughOneLineOfJSON() throws {
        let value: JSONValue = ["a": [1, 2.5, "x\ny", true, .null], "b": ["c": "ż/ó"]]
        let data = value.serialized()
        #expect(!data.contains(UInt8(ascii: "\n")))
        #expect(JSONValue.parse(data) == value)
        #expect(String(decoding: data, as: UTF8.self).contains("ż/ó"))
    }

    @Test func unicodeLineSeparatorsAreEscaped() {
        let value: JSONValue = ["text": "a\u{2028}b\u{2029}c\u{85}d"]
        let text = String(decoding: value.serialized(), as: UTF8.self)
        #expect(text == #"{"text":"a\u2028b\u2029c\u0085d"}"#)
        #expect(JSONValue.parse(value.serialized()) == value)
    }

    @Test func integersStayIntegers() {
        #expect(JSONValue.parse(Data(#"{"id":12345678901}"#.utf8))?["id"] == .integer(12_345_678_901))
        #expect(String(decoding: JSONValue.integer(7).serialized(), as: UTF8.self) == "7")
    }

    @Test func accessorsReturnNilForOtherTypes() {
        let value: JSONValue = ["n": 3, "s": "text"]
        #expect(value["n"]?.intValue == 3)
        #expect(value["n"]?.stringValue == nil)
        #expect(value["s"]?.intValue == nil)
        #expect(value["missing"] == nil)
        #expect(value[0] == nil)
    }
}
