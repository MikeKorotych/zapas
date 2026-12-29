import Foundation
import Testing
@testable import Zapas
@testable import ZapasCore

/// All four periods, counted every two minutes behind a closed panel, were once half of the work of the whole app.
@MainActor @Suite("When the spending is counted", .serialized) struct LedgerTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "zapas-tests-\(UUID().uuidString)")
    private var log: URL { folder.appending(path: "logs/a.jsonl") }

    private func ledger() throws -> Ledger {
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
        let places = UsageHistory.Places(folders: [.claude: [log.deletingLastPathComponent()]])
        let ledger = Ledger(isDemo: false, places: places, history: UsageHistory(file: folder.appending(path: "usage.db"), places: places), saved: UserDefaults(suiteName: folder.appending(path: "settings").path)!)
        ledger.allow()
        return ledger
    }

    private func clean() { try? FileManager.default.removeItem(at: folder) }

    /// The log with so many answers in it.
    private func write(_ answers: Int) throws {
        let at = Date().addingTimeInterval(-60).formatted(.iso8601)
        let lines = (1...answers).map { #"{"type":"assistant","timestamp":"\#(at)","message":{"id":"m\#($0)","model":"claude-opus-5-6","role":"assistant","usage":{"input_tokens":2,"output_tokens":10}}}"# + "\n" }
        try Data(lines.joined().utf8).write(to: log)
    }

    /// The periods that have come to so many answers. What is not going to come has a moment to come after all.
    private func periods(of ledger: Ledger, with answers: Int, awaited: Int) async throws -> Set<UsagePeriod> {
        func ready() -> Set<UsagePeriod> { Set(ledger.reports.filter { $1.total.answers == answers }.keys) }
        for _ in 1...1000 where ready().count < awaited { try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(150))
        return ready()
    }

    @Test("Behind a closed panel only what stands on it") func closed() async throws {
        defer { clean() }
        let ledger = try ledger()
        try write(1)
        ledger.update([.claude])
        #expect(try await periods(of: ledger, with: 1, awaited: 1) == [ledger.period])
    }

    @Test("An open one has both of its periods, the window has all") func open() async throws {
        defer { clean() }
        let ledger = try ledger()
        try write(1)
        ledger.appeared(.panel)
        ledger.update([.claude])
        #expect(try await periods(of: ledger, with: 1, awaited: 2) == [.week, .month])
        ledger.appeared(.window)
        ledger.disappeared(.panel)
        #expect(ledger.isSeen && ledger.isWindowOpen)
        ledger.update([.claude])
        #expect(try await periods(of: ledger, with: 1, awaited: 4) == Set(UsagePeriod.allCases))
        ledger.disappeared(.window)
        #expect(!ledger.isSeen)
    }

    @Test("Whoever opens the panel sees at once what was read behind it, and then what is new") func opened() async throws {
        defer { clean() }
        let ledger = try ledger()
        try write(1)
        ledger.update([.claude])
        #expect(try await periods(of: ledger, with: 1, awaited: 1) == [.week])
        try write(3)
        // It is not the time to read yet.
        ledger.update([.claude], atMostEvery: 600)
        #expect(try await periods(of: ledger, with: 1, awaited: 1) == [.week])
        ledger.appeared(.panel)
        ledger.update([.claude], atMostEvery: 600)
        #expect(try await periods(of: ledger, with: 1, awaited: 2) == [.week, .month])
        ledger.update([.claude], atMostEvery: 0)
        #expect(try await periods(of: ledger, with: 3, awaited: 2) == [.week, .month])
    }

    @Test("A service that is switched on is counted at once") func another() async throws {
        defer { clean() }
        let ledger = try ledger()
        try write(2)
        ledger.update([])
        #expect(try await periods(of: ledger, with: 0, awaited: 1) == [.week])
        ledger.update([.claude], atMostEvery: 600)
        #expect(try await periods(of: ledger, with: 2, awaited: 1) == [.week])
    }
}
