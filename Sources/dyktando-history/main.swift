import DyktandoCore
import Foundation

// Read-only access to the Dyktando dictation archive, for the terminal and for AI agents (MCP).

let usage = """
Usage:
  \(AgentAccess.toolName) search [words…] [--app NAME] [--from DATE] [--to DATE] [--limit N]
  \(AgentAccess.toolName) apps
  \(AgentAccess.toolName) check
  \(AgentAccess.toolName) mcp

  search   Print matching dictations as JSON, newest first. DATE is YYYY-MM-DD or an ISO 8601 timestamp.
  apps     Print the apps you dictated into.
  check    Test that the history can be read. Run it once to answer the Keychain prompt.
  mcp      Run as a Model Context Protocol server on stdin/stdout, for AI agents.

Reading is allowed only after you turn on "Let AI agents search History" in Dyktando's Settings.
Every search is recorded in ~/Library/Application Support/Dyktando/agent-access.log.
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func makeTools(source: String) -> DictationTools {
    let log = AgentAccessLog()
    return DictationTools(source: source, entries: { try await AgentAccess.entries() }, record: { await log.append($0) })
}

/// Turns `search` arguments into tool arguments: bare words are the text, `--name value` the rest.
func searchArguments(_ arguments: [String]) -> [String: JSONValue] {
    var result: [String: JSONValue] = [:]
    var words: [String] = []
    var index = 0
    while index < arguments.count {
        let argument = arguments[index]
        index += 1
        guard argument.hasPrefix("--") else {
            words.append(argument)
            continue
        }
        let name = String(argument.dropFirst(2))
        guard ["app", "from", "to", "limit"].contains(name) else { fail("Unknown option \(argument).\n\n\(usage)") }
        guard index < arguments.count else { fail("\(argument) needs a value.") }
        let value = arguments[index]
        index += 1
        if name == "limit" {
            guard let number = Int(value) else { fail("--limit needs a whole number.") }
            result[name] = .integer(number)
        } else {
            result[name] = .string(value)
        }
    }
    if !words.isEmpty { result["text"] = .string(words.joined(separator: " ")) }
    return result
}

func printTool(_ name: String, _ arguments: [String: JSONValue]) async {
    guard let outcome = await makeTools(source: "cli").call(name, arguments: arguments) else { fail("Unknown tool \(name).") }
    guard !outcome.isError else { fail(outcome.text) }
    // Re-indent the tool's one-line JSON for reading in a terminal.
    let data = Data(outcome.text.utf8)
    let pretty = (try? JSONSerialization.jsonObject(with: data))
        .flatMap { try? JSONSerialization.data(withJSONObject: $0, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) }
    print(String(decoding: pretty ?? data, as: UTF8.self))
}

func runServer() async {
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    let server = MCPServer(
        name: "dyktando",
        title: "Dyktando",
        version: version,
        instructions: "Read-only access to what the user dictated with Dyktando on this Mac: each dictation's text, "
            + "time, app and window title. Use search_dictations to find earlier messages, notes and prompts.",
        provider: makeTools(source: "mcp")
    )
    // Exits when the client closes stdin.
    while let line = readLine(strippingNewline: true) {
        guard let reply = await server.handle(Data(line.utf8)) else { continue }
        FileHandle.standardOutput.write(reply + Data("\n".utf8))
    }
}

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "search": await printTool("search_dictations", searchArguments(Array(arguments.dropFirst())))
case "apps": await printTool("list_apps", [:])
case "check":
    do {
        print("OK: \(try await AgentAccess.entries().count) dictations can be read.")
    } catch {
        fail(error.localizedDescription)
    }
case "mcp": await runServer()
case "--help", "-h", "help", nil: print(usage)
default: fail("Unknown command \(arguments[0]).\n\n\(usage)")
}
