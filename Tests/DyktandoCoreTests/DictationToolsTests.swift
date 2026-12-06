import Foundation
import Testing
@testable import DyktandoCore

private actor Recorder {
    private(set) var records: [AgentAccessRecord] = []
    func add(_ record: AgentAccessRecord) { records.append(record) }
}

private struct AccessOff: Error, LocalizedError {
    var errorDescription: String? { "Agent access is off." }
}

@Suite struct DictationToolsTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Warsaw")!
        return calendar
    }

    private func entry(_ text: String, day: Int, hour: Int = 10, app: String? = "Slack", window: String? = nil) -> HistoryEntry {
        HistoryEntry(
            date: calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!,
            rawText: "raw " + text,
            cleanedText: text,
            timings: StageTimings(audioStop: 0.01, transcription: 1.2, cleanup: 0.4, paste: 0.005),
            context: app.map { DictationContext(appName: $0, bundleID: nil, windowTitle: window) }
        )
    }

    private var sample: [HistoryEntry] {
        [
            entry("deploy the api", day: 4, app: "Terminal", window: "dyktando — zsh"),
            entry("lunch at noon", day: 5),
            entry("deploy notes for the team", day: 6, hour: 9),
            entry("no context here", day: 6, hour: 15, app: nil),
        ]
    }

    private func tools(_ entries: [HistoryEntry]? = nil, recorder: Recorder = Recorder()) -> DictationTools {
        let entries = entries ?? sample
        return DictationTools(source: "test", calendar: calendar, entries: { entries }, record: { await recorder.add($0) })
    }

    private func call(_ tools: DictationTools, _ name: String, _ arguments: [String: JSONValue] = [:]) async throws -> (JSONValue, Bool) {
        let result = try #require(await tools.call(name, arguments: arguments))
        return (JSONValue.parse(Data(result.text.utf8)) ?? .string(result.text), result.isError)
    }

    @Test func advertisesTwoReadOnlyToolsWithObjectSchemas() {
        let listed = tools().tools
        #expect(listed.map(\.name) == ["search_dictations", "list_apps"])
        #expect(listed.allSatisfy { $0.inputSchema["type"] == "object" })
    }

    @Test func searchWithoutArgumentsReturnsNewestFirst() async throws {
        let (json, isError) = try await call(tools(), "search_dictations")
        #expect(!isError)
        #expect(json["total_matches"] == 4)
        #expect(json["returned"] == 4)
        let first = try #require(json["dictations"]?[0])
        #expect(first["text"] == "no context here")
        #expect(first["date"] == "2026-12-06T15:00:00+01:00")
        #expect(first["app"] == nil)
        let last = try #require(json["dictations"]?[3])
        #expect(last["app"] == "Terminal")
        #expect(last["window"] == "dyktando — zsh")
        #expect(last["text"] == "deploy the api")
    }

    @Test func searchFiltersByTextAppAndInclusiveDays() async throws {
        let (byText, _) = try await call(tools(), "search_dictations", ["text": "deploy"])
        #expect(byText["total_matches"] == 2)
        let (byApp, _) = try await call(tools(), "search_dictations", ["app": "terminal"])
        #expect(byApp["total_matches"] == 1)
        let (byDay, _) = try await call(tools(), "search_dictations", ["from": "2026-12-05", "to": "2026-12-05"])
        #expect(byDay["dictations"]?[0]?["text"] == "lunch at noon")
        #expect(byDay["total_matches"] == 1)
        let (byTime, _) = try await call(tools(), "search_dictations", ["from": "2026-12-06T10:00:00+01:00"])
        #expect(byTime["total_matches"] == 1)
    }

    @Test func limitDefaultsToTwentyAndIsCapped() async throws {
        let many = (0..<300).map { entry("entry \($0)", day: 1 + $0 % 20, hour: $0 % 24) }
        let (byDefault, _) = try await call(tools(many), "search_dictations")
        #expect(byDefault["returned"] == 20)
        #expect(byDefault["total_matches"] == 300)
        let (capped, _) = try await call(tools(many), "search_dictations", ["limit": 5000])
        #expect(capped["returned"] == 200)
        let (two, _) = try await call(tools(many), "search_dictations", ["limit": 2])
        #expect(two["returned"] == 2)
    }

    @Test func badArgumentsAreToolErrors() async throws {
        let (date, dateIsError) = try await call(tools(), "search_dictations", ["from": "yesterday"])
        #expect(dateIsError)
        #expect(date.stringValue?.contains("from") == true)
        let (_, impossibleDateIsError) = try await call(tools(), "search_dictations", ["to": "2026-13-45"])
        #expect(impossibleDateIsError)
        let (_, limitIsError) = try await call(tools(), "search_dictations", ["limit": 0])
        #expect(limitIsError)
        let (_, typeIsError) = try await call(tools(), "search_dictations", ["text": 5])
        #expect(typeIsError)
    }

    @Test func listAppsCountsAndSortsByMostRecent() async throws {
        let (json, isError) = try await call(tools(), "list_apps")
        #expect(!isError)
        #expect(json["apps"]?[0] == ["app": "Slack", "dictations": 2, "last": "2026-12-06T09:00:00+01:00"])
        #expect(json["apps"]?[1]?["app"] == "Terminal")
        #expect(json["without_app"] == 1)
    }

    @Test func unknownToolIsNil() async {
        #expect(await tools().call("delete_everything", arguments: [:]) == nil)
    }

    @Test func aRefusedArchiveIsAToolErrorWithItsReason() async throws {
        let recorder = Recorder()
        let refused = DictationTools(source: "test", calendar: calendar, entries: { throw AccessOff() }, record: { await recorder.add($0) })
        let result = try #require(await refused.call("search_dictations", arguments: [:]))
        #expect(result.isError)
        #expect(result.text == "Agent access is off.")
        #expect(await recorder.records.first?.error == "Agent access is off.")
    }

    @Test func everyCallIsRecordedWithoutTheResultText() async throws {
        let recorder = Recorder()
        _ = try await call(tools(recorder: recorder), "search_dictations", ["text": "deploy", "limit": 1])
        _ = try await call(tools(recorder: recorder), "list_apps")
        let records = await recorder.records
        #expect(records.map(\.tool) == ["search_dictations", "list_apps"])
        #expect(records[0].source == "test")
        #expect(records[0].arguments == ["text": "deploy", "limit": 1])
        #expect(records[0].results == 1)
        #expect(records[0].error == nil)
        #expect(records[1].results == 2)
    }

    @Test func theLogKeepsOnlyKnownArgumentsAndShortensLongOnes() async throws {
        let recorder = Recorder()
        let long = String(repeating: "x", count: 5000)
        _ = try await call(tools(recorder: recorder), "search_dictations", ["text": .string(long), "surprise": .string(long), "limit": 3])
        let logged = try #require(await recorder.records.first?.arguments)
        #expect(Set(logged.keys) == ["text", "limit"])
        #expect(logged["text"]?.stringValue?.count == 201)
        #expect(logged["text"]?.stringValue?.hasSuffix("…") == true)
        #expect(logged["limit"] == 3)
    }
}

@Suite struct AgentAccessLogTests {
    private let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("dyktando-log-\(UUID().uuidString)", isDirectory: true)
        .appendingPathComponent("agent-access.log")

    @Test func appendsOneJSONLinePerRecordReadableByOwnerOnly() async throws {
        let log = AgentAccessLog(url: url)
        let record = AgentAccessRecord(
            date: Date(timeIntervalSince1970: 1_800_000_000),
            source: "mcp",
            tool: "search_dictations",
            arguments: ["text": "deploy"],
            results: 3,
            error: nil
        )
        await log.append(record)
        await log.append(record)
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 2)
        let parsed = try #require(JSONValue.parse(Data(lines[0].utf8)))
        #expect(parsed["tool"] == "search_dictations")
        #expect(parsed["source"] == "mcp")
        #expect(parsed["results"] == 3)
        #expect(parsed["arguments"] == ["text": "deploy"])
        let permissions = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        #expect(permissions == 0o600)
    }
}
