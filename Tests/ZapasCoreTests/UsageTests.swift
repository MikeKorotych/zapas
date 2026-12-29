import Foundation
import libzstd
import Testing
@testable import ZapasCore

private func data(_ text: String) -> Data { Data(text.utf8) }
private func moment(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

@Suite struct UsageLogTests {
    static func claude(_ id: String, output: Int, more: String = "", at: String = "2026-12-28T10:00:00.500Z") -> String {
        #"{"parentUuid":"p","message":{"model":"claude-opus-5-6","id":"\#(id)","type":"message","role":"assistant","content":[],"usage":{"input_tokens":2,"cache_creation_input_tokens":1000,"cache_read_input_tokens":5000,"output_tokens":\#(output),"cache_creation":{"ephemeral_1h_input_tokens":900,"ephemeral_5m_input_tokens":100},"speed":"standard"\#(more)}},"requestId":"r_\#(id)","type":"assistant","timestamp":"\#(at)"}"#
    }

    static func codex(_ id: String, at: String = "2026-12-28T11:16:03.800Z") -> String {
        #"{"timestamp":"\#(at)","type":"token_usage_record","payload":{"response_id":"\#(id)","model":"gpt-6.3-astra","usage":{"input_tokens":26809,"cached_input_tokens":11136,"cache_write_input_tokens":9,"output_tokens":88,"reasoning_output_tokens":8,"total_tokens":26897}}}"#
    }

    static func olderCodex(total: Int, last: Int, at: String = "2026-12-28T11:16:03.800Z") -> String {
        #"{"timestamp":"\#(at)","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"total_tokens":\#(total)},"last_token_usage":{"input_tokens":\#(last),"cached_input_tokens":0,"output_tokens":5}}}}"#
    }

    @Test func claudeAnswer() {
        let entries = UsageLogs.claude(data(Self.claude("m1", output: 70)))
        #expect(entries.count == 1)
        #expect(entries[0].tokens == Tokens(input: 2, write: 100, writeLong: 900, read: 5000, output: 70))
        #expect(entries[0].at == moment("2026-12-28T10:00:00Z"))
        #expect(!entries[0].isFast)
    }

    @Test func adviceOfAnotherModelIsCountedApart() {
        let more = #","iterations":[{"type":"message","input_tokens":2},{"type":"advisor_message","model":"claude-fable-5-2","input_tokens":300,"output_tokens":40}]"#
        let entries = UsageLogs.claude(data(Self.claude("m1", output: 70, more: more)))
        #expect(entries.map(\.model) == ["claude-opus-5-6", "claude-fable-5-2"])
        #expect(entries.last?.tokens == Tokens(input: 300, output: 40))
        #expect(Set(entries.map(\.id)).count == 2)
    }

    @Test func whatIsNoAnswerOfClaude() {
        #expect(UsageLogs.claude(data(#"{"type":"user","message":{"usage":{}}}"#)).isEmpty)
        #expect(UsageLogs.claude(data(Self.claude("m", output: 1).replacingOccurrences(of: "claude-opus-5-6", with: "<synthetic>"))).isEmpty)
        #expect(UsageLogs.claude(data("{")).isEmpty)
        func isForeign(_ line: String) -> Bool { data(line).withUnsafeBytes { UsageLogs.isNotOfClaude($0) } }
        #expect(isForeign(#"{"type":"user","message":{"role":"user","content":"x"}}"#))
        #expect(isForeign(#"{"type":"api-request-blob","sessionId":"s"}"#))
        #expect(!isForeign(Self.claude("m", output: 1)))
        // The words of a conversation inside an answer are not its role.
        #expect(!isForeign(#"{"message":{"role":"assistant","content":[{"input":{"role":"user"}}]}}"#))
    }

    @Test func codexRecord() {
        var state = LogState()
        let entry = UsageLogs.codex(data(Self.codex("r1")), &state)
        #expect(entry?.tokens == Tokens(input: 15_664, write: 9, read: 11_136, output: 88))
        // The older kind next to it says the same once more.
        #expect(UsageLogs.codex(data(Self.olderCodex(total: 26_897, last: 26_809)), &state) == nil)
    }

    @Test func olderCodexWithoutRecords() {
        var state = LogState()
        #expect(UsageLogs.codex(data(Self.olderCodex(total: 100, last: 95)), &state) == nil)
        #expect(UsageLogs.codex(data(#"{"timestamp":"2026-12-28T11:00:00Z","type":"turn_context","payload":{"model":"gpt-6.1-sol"}}"#), &state) == nil)
        let first = UsageLogs.codex(data(Self.olderCodex(total: 200, last: 95)), &state)
        #expect(first?.model == "gpt-6.1-sol")
        #expect(first?.tokens == Tokens(input: 95, output: 5))
        // Said again when only the limits have changed.
        #expect(UsageLogs.codex(data(Self.olderCodex(total: 200, last: 95, at: "2026-12-28T11:20:00Z")), &state) == nil)
        #expect(UsageLogs.codex(data(Self.olderCodex(total: 300, last: 95, at: "2026-12-28T11:21:00Z")), &state) != nil)
    }

    @Test func grokTurns() {
        let file = #"{"sessionId":"s","turns":[{"turnNumber":1,"endedAt":"2026-12-25T12:07:27.206287+00:00","modelUsage":{"grok-4.7-build":{"inputTokens":1000,"cachedReadTokens":800,"cacheCreationTokens":0,"outputTokens":50,"costUsdTicks":1832420000}}},{"turnNumber":2}]}"#
        let entries = UsageLogs.grok(data(file), session: "x")
        #expect(entries.count == 1)
        #expect(entries[0].tokens == Tokens(input: 200, read: 800, output: 50))
        #expect(entries[0].cost == 0.183242)
    }

    @Test func antigravityAnswer() {
        func varint(_ value: Int) -> [UInt8] { value < 128 ? [UInt8(value)] : [UInt8(value & 127) | 128] + varint(value >> 7) }
        func number(_ field: Int, _ value: Int) -> [UInt8] { varint(field << 3) + varint(value) }
        func bytes(_ field: Int, _ value: [UInt8]) -> [UInt8] { varint(field << 3 | 2) + varint(value.count) + value }
        let usage = number(2, 700) + number(5, 90_000) + number(9, 30) + number(10, 12) + bytes(11, Array("bot-1".utf8))
        let time = bytes(4, number(1, 1_798_000_000))
        let model = bytes(19, Array("gemini-4-neon".utf8))
        let entry = UsageLogs.antigravity(Data(bytes(1, bytes(4, usage) + bytes(9, time) + model)), key: "k") { _ in nil }
        #expect(entry?.tokens == Tokens(input: 700, read: 90_000, output: 42))
        #expect(entry?.at == Date(timeIntervalSince1970: 1_798_000_000))
        // Without a time of its own it is that of its step.
        let silent = Data(bytes(1, bytes(4, usage) + model) + bytes(4, Array("step".utf8)))
        #expect(UsageLogs.antigravity(silent, key: "k") { $0 == "step" ? moment("2026-12-28T10:00:00Z") : nil }?.at == moment("2026-12-28T10:00:00Z"))
        #expect(UsageLogs.antigravity(silent, key: "k") { _ in nil } == nil)
        #expect(UsageLogs.antigravity(silent.dropLast(30), key: "k") { _ in nil } == nil)
    }

    @Test func stamps() {
        #expect(JSON("2026-12-28T11:16:03.800Z").stamp == moment("2026-12-28T11:16:03Z"))
        #expect(JSON("2026-12-28T13:16:03+02:00").stamp == moment("2026-12-28T11:16:03Z"))
        #expect(JSON("yesterday").stamp == nil)
    }
}

@Suite struct PriceTests {
    private let prices = Prices(table: """
    claude-opus-5-6 4 20 0.2 5
    claude-haiku-5-5 0.1 0.5 0.01 0.125 > 100000 0.5 2.5 0.05 0.625
    gemini-3.1-pro-preview 2 12 0.2 -
    gemini-helium 1.5 7.5 0.075 -
    old-model-20250101 1 2 - -
    broken 1
    """)

    @Test func everyKindOfTokenHasItsPrice() {
        let million = 1_000_000
        let cost = prices["claude-opus-5-6"]?.cost(of: Tokens(input: million, write: million, writeLong: million, read: million, output: million))
        let sum: Double = 4 + 5 + 8 + 0.2 + 20
        #expect(cost == sum)
        #expect(prices["claude-opus-5-6"]?.cost(of: Tokens(input: million), isFast: true) == 8)
        #expect(prices["gemini-3.1-pro"]?.cost(of: Tokens(write: million)) == 2)
    }

    @Test func longPromptsCostMore() {
        let price = prices["claude-haiku-5-5"]!
        #expect(price.rates(for: Tokens(input: 40_000, read: 60_000)).input == 0.1)
        #expect(price.rates(for: Tokens(input: 40_000, read: 60_001)).input == 0.5)
        // The answer is not a part of the prompt.
        #expect(price.rates(for: Tokens(input: 90_000, output: 90_000)).input == 0.1)
    }

    @Test func namesOfOneModel() {
        for name in ["claude-opus-5-6[1m]", "claude-opus-5-6-20261220", "us.anthropic.claude-opus-5-6-20261220-v1:0", "anthropic/claude-opus-5-6", "claude-opus-5-6-high", "claude-opus-5-6@20261220"] {
            #expect(prices[name] != nil, "\(name)")
        }
        #expect(prices["gemini-4-helium"] == prices["gemini-helium"])
        #expect(prices["old-model"] != nil)
        #expect(prices["nobody-knows"] == nil)
        #expect(prices["broken"] == nil)
    }

    @Test func bundled() {
        for name in ["claude-opus-5-6", "claude-sonnet-5-6", "gpt-6.3-astra", "gpt-6.1-sol", "gemini-4-neon", "gemini-4-helium", "gemini-4-hydrogen-tiered-high", "grok-4.7-build"] {
            #expect(Prices.bundled[name] != nil, "\(name)")
        }
    }

    @Test func catalogue() {
        let models = (1...30).map { #""m\#($0)":{"cost":{"input":1,"output":2,"tiers":[{"input":3,"output":4,"tier":{"type":"context","size":200000}}]}}"# }.joined(separator: ",")
        let table = Prices.table(from: data(#"{"openai":{"models":{\#(models),"free":{"cost":{"input":0,"output":0}}}}}"#))
        let read = table.map(Prices.init(table:))
        #expect(read?["m7"]?.long.first?.over == 200_000)
        #expect(read?["free"] == nil)
        #expect(Prices.table(from: data("{}")) == nil)
    }
}

@Suite struct UsageReportTests {
    private var kyiv: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Kyiv")!
        return calendar
    }

    @Test func daysAreThoseOfTheCalendar() {
        // On 25 October 2026 the clock goes back, so the day has 25 hours.
        let edges = UsagePeriod.week.edges(at: moment("2026-10-27T10:00:00Z"), calendar: kyiv)
        #expect(edges.count == 8)
        #expect(edges.first == moment("2026-10-20T21:00:00Z"))
        #expect(edges.last == moment("2026-10-27T22:00:00Z"))
        #expect(edges[5].timeIntervalSince(edges[4]) == 25 * 3600)
        #expect(UsagePeriod.day.edges(at: moment("2026-10-27T10:20:00Z"), calendar: kyiv).last == moment("2026-10-27T11:00:00Z"))
    }

    @Test func sums() {
        let now = moment("2026-12-28T10:00:00Z")
        func entry(_ service: ServiceID, _ model: String, _ at: String, _ input: Int) -> UsageEntry {
            UsageEntry(key: "\(service) \(at)", service: service, at: moment(at), model: model, tokens: Tokens(input: input))
        }
        let entries = [
            entry(.claude, "claude-opus-5-6", "2026-12-28T09:00:00Z", 1_000_000), entry(.claude, "claude-opus-5-6[1m]", "2026-12-27T22:00:00Z", 1_000_000),
            entry(.codex, "gpt-new", "2026-12-27T21:59:59Z", 500), entry(.claude, "claude-opus-5-6", "2026-12-20T09:00:00Z", 1_000_000),
        ]
        let report = UsageReport(.week, entries: entries, prices: Prices(table: "claude-opus-5-6 4 20 0.2 5"), at: now, calendar: kyiv)
        #expect(report.total.dollars == 8)
        #expect(report.total.answers == 3)
        #expect(report.total.unpriced == 500)
        #expect(report.columns.last?.services[.claude]?.answers == 2)
        #expect(report.columns[5].services[.codex]?.tokens.total == 500)
        #expect(report.models[.claude]?.map(\.name) == ["claude-opus-5-6"])
    }
}

@Suite struct UsageHistoryTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "zapas-tests-\(UUID().uuidString)")
    private let now = moment("2026-12-28T12:00:00Z")

    private func history() throws -> (UsageHistory, claude: URL, codex: URL) {
        let claude = folder.appending(path: "claude/project"), codex = folder.appending(path: "codex/2026")
        try FileManager.default.createDirectory(at: claude, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: codex, withIntermediateDirectories: true)
        return (UsageHistory(file: folder.appending(path: "usage.db"), places: .init(folders: [.claude: [claude.deletingLastPathComponent()], .codex: [codex.deletingLastPathComponent()]])), claude, codex)
    }

    private func total(_ history: UsageHistory) async throws -> Spending {
        try await history.read([.claude, .codex], at: now)
        return try await history.report(.week, of: [.claude, .codex], prices: .bundled, at: now).total
    }

    @Test func growingLog() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (history, claude, _) = try history(), log = claude.appending(path: "a.jsonl")
        let whole = UsageLogTests.claude("m1", output: 10), next = UsageLogTests.claude("m2", output: 20)
        try data(whole + "\n" + next.prefix(100)).write(to: log)
        #expect(try await total(history).answers == 1)
        // The rest of the line, and the first answer again: longer, as while it is being written.
        let handle = try FileHandle(forWritingTo: log)
        try handle.seekToEnd()
        try handle.write(contentsOf: data(next.dropFirst(100) + "\n" + UsageLogTests.claude("m1", output: 15) + "\n"))
        try handle.close()
        #expect(try await total(history).tokens.output == 35)
        #expect(try await total(history).answers == 2)
    }

    @Test func copiesAndNewFilesUnderOldNames() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (history, claude, _) = try history()
        try data(UsageLogTests.claude("m1", output: 10) + "\n").write(to: claude.appending(path: "a.jsonl"))
        try data(UsageLogTests.claude("m1", output: 10) + "\n" + UsageLogTests.claude("m2", output: 20) + "\n").write(to: claude.appending(path: "fork.jsonl"))
        #expect(try await total(history).tokens.output == 30)
        // Shorter than what was read: another file now.
        try data(UsageLogTests.claude("m3", output: 5) + "\n").write(to: claude.appending(path: "fork.jsonl"))
        #expect(try await total(history).tokens.output == 35)
        // The tool has cleaned up after itself, and the numbers stay.
        try FileManager.default.removeItem(at: claude)
        #expect(try await total(history).tokens.output == 35)
        await history.forget()
        #expect(try await history.report(.week, of: [.claude], prices: .bundled, at: now).isEmpty)
    }

    @Test func packedCodex() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (history, _, codex) = try history(), log = codex.appending(path: "rollout-1.jsonl")
        // Longer than one portion of the unpacker.
        let filling = #"{"type":"other","text":""# + String(repeating: "x", count: 3 << 20) + #""}"#
        let text = data([UsageLogTests.codex("r1"), filling, UsageLogTests.codex("r2")].joined(separator: "\n") + "\n")
        try text.write(to: log)
        #expect(try await total(history).answers == 2)
        var packed = Data(count: ZSTD_compressBound(text.count))
        let size = packed.withUnsafeMutableBytes { room in text.withUnsafeBytes { ZSTD_compress(room.baseAddress, room.count, $0.baseAddress, $0.count, 3) } }
        try packed.prefix(size).write(to: codex.appending(path: "rollout-1.jsonl.zst"))
        try FileManager.default.removeItem(at: log)
        #expect(try await total(history).answers == 2)
        // One that is still being packed is left for the next time.
        try packed.prefix(size / 2).write(to: codex.appending(path: "rollout-2.jsonl.zst"))
        #expect(try await total(history).answers == 2)
    }

    @Test func aReportIsMadeAgainOnlyWhenSomethingIsNew() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (history, claude, _) = try history(), log = claude.appending(path: "a.jsonl")
        func report(_ services: [ServiceID] = [.claude, .codex], prices: Prices = .bundled, at now: Date) async throws -> UsageReport {
            try await history.report(.week, of: services, prices: prices, at: now)
        }
        #expect(try await history.isEmpty)
        try data(UsageLogTests.claude("m1", output: 10) + "\n").write(to: log)
        #expect(try await total(history).answers == 1)
        #expect(try await !history.isEmpty)
        // The rows are taken away behind its back: nothing new was read, so nobody looks at them again.
        try SQLite(folder.appending(path: "usage.db")).run("DELETE FROM usage")
        #expect(try await report(at: now.addingTimeInterval(60)).total.answers == 1)
        // Other services, prices or days are another report.
        #expect(try await report([.claude], at: now).isEmpty)
        #expect(try await report(prices: Prices(table: "claude-opus-5-6 1 1 1 1"), at: now).isEmpty)
        #expect(try await report(at: now.addingTimeInterval(86_400)).isEmpty)
        try data([1, 2, 3].map { UsageLogTests.claude("m\($0)", output: 10) + "\n" }.joined()).write(to: log)
        #expect(try await total(history).answers == 2)
    }

    @Test func switchedOffServicesAreNotCounted() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (history, claude, codex) = try history()
        try data(UsageLogTests.claude("m1", output: 10) + "\n").write(to: claude.appending(path: "a.jsonl"))
        try data(UsageLogTests.codex("r1") + "\n").write(to: codex.appending(path: "b.jsonl"))
        _ = try await total(history)
        #expect(try await history.report(.week, of: [.codex], prices: .bundled, at: now).services.keys.map(\.rawValue) == ["codex"])
    }
}

struct ModelNameTests {
    @Test(arguments: [("claude-opus-5-5-high", "claude-opus-5-5"), ("gemini-4-hydrogen-tiered-high", "gemini-4-hydrogen"), ("gpt-5.6-max", "gpt-5.6-max"), ("claude-sonnet-5-6", "claude-sonnet-5-6"), ("gpt-4.1-2025-04-14", "gpt-4.1")])
    func depthOfThinkingIsNotAnotherModel(name: String, family: String) { #expect(Prices.family(name) == family) }
}

struct PackedLogTests {
    /// The room for unpacking is a mebibyte: a log of exactly that size ends together with it.
    @Test(arguments: [1 << 20, 2 << 20, (1 << 20) + 1]) func aLogOfAnySizeIsReadWhole(size: Int) throws {
        let line = Data(#"{"word":1}"#.utf8) + Data([10])
        let text = line + Data(repeating: 32, count: size - 2 * line.count - 1) + Data([10]) + line
        var packed = Data(count: ZSTD_compressBound(text.count))
        let length = packed.withUnsafeMutableBytes { room in text.withUnsafeBytes { ZSTD_compress(room.baseAddress, room.count, $0.baseAddress, $0.count, 3) } }
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try packed.prefix(length).write(to: file)
        var found = 0
        try LineReader.readPacked(file, words: ["word"]) { _ in found += 1 }
        #expect(found == 2)
    }
}
