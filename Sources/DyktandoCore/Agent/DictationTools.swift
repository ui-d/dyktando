import Foundation

/// The read-only tools agents get over the dictation archive: search it, and list its apps.
public struct DictationTools: MCPToolProvider {
    public static let defaultLimit = 20
    public static let maxLimit = 200

    private struct BadArgument: Error {
        let message: String
    }

    private let source: String
    private let calendar: Calendar
    private let entries: @Sendable () async throws -> [HistoryEntry]
    private let record: @Sendable (AgentAccessRecord) async -> Void

    /// - Parameters:
    ///   - source: who is asking (`mcp` or `cli`), for the access log.
    ///   - entries: loads the archive; throws when access is off or the key is unavailable.
    ///   - record: receives one access record per call.
    public init(
        source: String,
        calendar: Calendar = .autoupdatingCurrent,
        entries: @escaping @Sendable () async throws -> [HistoryEntry],
        record: @escaping @Sendable (AgentAccessRecord) async -> Void = { _ in }
    ) {
        self.source = source
        self.calendar = calendar
        self.entries = entries
        self.record = record
    }

    public var tools: [MCPTool] {
        [
            MCPTool(
                name: "search_dictations",
                title: "Search dictations",
                description: "Search what the user dictated with Dyktando: the text that was pasted, with the time, "
                    + "the app and the window title it went to. Newest first. All arguments are optional; with "
                    + "none, the most recent dictations are returned.",
                inputSchema: [
                    "type": "object",
                    "properties": [
                        "text": ["type": "string", "description": "Words that must all appear in the dictation or its window title. Case and diacritics are ignored."],
                        "app": ["type": "string", "description": "Only dictations pasted into this app (name as returned by list_apps, or a bundle identifier)."],
                        "from": ["type": "string", "description": "Earliest date, as YYYY-MM-DD (local time) or an ISO 8601 timestamp."],
                        "to": ["type": "string", "description": "Latest date. YYYY-MM-DD includes that whole day; a timestamp is exclusive."],
                        "limit": ["type": "integer", "minimum": 1, "maximum": .integer(Self.maxLimit), "description": "Maximum number of dictations to return. Default 20."],
                    ],
                    "additionalProperties": false,
                ]
            ),
            MCPTool(
                name: "list_apps",
                title: "List apps",
                description: "List the apps the user dictated into, with how many dictations each has and when the last one was.",
                inputSchema: ["type": "object", "additionalProperties": false]
            ),
        ]
    }

    public func call(_ name: String, arguments: [String: JSONValue]) async -> MCPToolResult? {
        guard tools.contains(where: { $0.name == name }) else { return nil }
        do {
            let (output, count) = try await run(name, arguments: arguments)
            await log(name, arguments, results: count, error: nil)
            return MCPToolResult(text: String(decoding: output.serialized(), as: UTF8.self), isError: false)
        } catch {
            let message = (error as? BadArgument)?.message ?? error.localizedDescription
            await log(name, arguments, results: nil, error: message)
            return MCPToolResult(text: message, isError: true)
        }
    }

    private static let loggedArguments = ["text", "app", "from", "to", "limit"]
    private static let loggedTextLength = 200

    private func log(_ tool: String, _ arguments: [String: JSONValue], results: Int?, error: String?) async {
        await record(AgentAccessRecord(
            date: Date(), source: source, tool: tool, arguments: Self.forLog(arguments), results: results, error: error
        ))
    }

    /// The log is for the user to read: keep only the arguments the tools know, and keep them short.
    private static func forLog(_ arguments: [String: JSONValue]) -> [String: JSONValue] {
        var logged: [String: JSONValue] = [:]
        for key in loggedArguments {
            switch arguments[key] {
            case .string(let text)? where text.count > loggedTextLength:
                logged[key] = .string(text.prefix(loggedTextLength) + "…")
            case .string(let text)?: logged[key] = .string(text)
            case .integer(let number)?: logged[key] = .integer(number)
            default: break
            }
        }
        return logged
    }

    private func run(_ name: String, arguments: [String: JSONValue]) async throws -> (JSONValue, Int) {
        if name == "list_apps" {
            return listApps(try await entries())
        }
        // Check the arguments before touching the archive.
        let query = HistoryQuery(
            text: try string("text", in: arguments),
            app: try string("app", in: arguments),
            from: try date("from", in: arguments, endOfDay: false),
            to: try date("to", in: arguments, endOfDay: true)
        )
        let limit = try limit(in: arguments)
        let matches = query.filter(try await entries())
        let returned = matches.prefix(limit)
        let output: JSONValue = [
            "total_matches": .integer(matches.count),
            "returned": .integer(returned.count),
            "dictations": .array(returned.map(describe)),
        ]
        return (output, returned.count)
    }

    private func describe(_ entry: HistoryEntry) -> JSONValue {
        var fields: [String: JSONValue] = ["date": .string(timestamp(entry.date)), "text": .string(entry.text)]
        if let app = entry.context?.appName { fields["app"] = .string(app) }
        if let window = entry.context?.windowTitle { fields["window"] = .string(window) }
        return .object(fields)
    }

    private func listApps(_ entries: [HistoryEntry]) -> (JSONValue, Int) {
        let byApp = Dictionary(grouping: entries.filter { $0.context?.appName != nil }) { $0.context?.appName ?? "" }
        let apps = byApp
            .map { name, items in (name: name, count: items.count, last: items.map(\.date).max() ?? .distantPast) }
            .sorted { ($0.last, $1.name) > ($1.last, $0.name) }
            .map { app -> JSONValue in
                ["app": .string(app.name), "dictations": .integer(app.count), "last": .string(timestamp(app.last))]
            }
        let output: JSONValue = ["apps": .array(apps), "without_app": .integer(entries.count - byApp.values.map(\.count).reduce(0, +))]
        return (output, apps.count)
    }

    // MARK: Arguments

    private func string(_ key: String, in arguments: [String: JSONValue]) throws -> String? {
        switch arguments[key] {
        case nil, .null?: return nil
        case .string(let value)?: return value
        default: throw BadArgument(message: "'\(key)' must be a string.")
        }
    }

    private func limit(in arguments: [String: JSONValue]) throws -> Int {
        switch arguments["limit"] {
        case nil, .null?: return Self.defaultLimit
        case .integer(let value)? where value >= 1: return min(value, Self.maxLimit)
        default: throw BadArgument(message: "'limit' must be a whole number from 1 to \(Self.maxLimit).")
        }
    }

    /// `YYYY-MM-DD` means that local day: its start as a lower bound, the start of the next day
    /// as an (exclusive) upper bound. A full timestamp is used as it is.
    private func date(_ key: String, in arguments: [String: JSONValue], endOfDay: Bool) throws -> Date? {
        guard let text = try string(key, in: arguments) else { return nil }
        let parts = text.split(separator: "-").map { Int($0) }
        if text.count == 10, parts.count == 3, let year = parts[0], let month = parts[1], let day = parts[2] {
            let wanted = DateComponents(year: year, month: month, day: day)
            // `date(from:)` rolls impossible dates over (month 13 becomes January); refuse those.
            guard let start = calendar.date(from: wanted),
                  calendar.dateComponents([.year, .month, .day], from: start) == wanted,
                  let bound = endOfDay ? calendar.date(byAdding: .day, value: 1, to: start) : start
            else { throw BadArgument(message: "'\(key)' is not a real date: \(text).") }
            return bound
        }
        for options: ISO8601DateFormatter.Options in [[.withInternetDateTime], [.withInternetDateTime, .withFractionalSeconds]] {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = options
            if let date = formatter.date(from: text) { return date }
        }
        throw BadArgument(message: "'\(key)' must be a date like 2026-12-06 or a timestamp like 2026-12-06T14:00:00+01:00.")
    }

    private func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = calendar.timeZone
        return formatter.string(from: date)
    }
}
