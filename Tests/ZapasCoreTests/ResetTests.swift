import Foundation
import Testing
@testable import ZapasCore

/// The use of a saved reset against a made-up Codex: a real card is spent for good.
@Suite("Limit resets", .serialized, .inUkrainian)
struct ResetTests {
    /// Answers like `codex app-server` and writes down what it was asked.
    private static func codex(answering answer: String) throws -> (tool: URL, log: URL) {
        let folder = FileManager.default.temporaryDirectory.appending(path: "zapas-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let tool = folder.appending(path: "codex"), log = folder.appending(path: "log")
        try """
        #!/bin/bash
        while read -r line; do
          echo "$line" >> "\(log.path)"
          case "$line" in
            *'"id":1'*) echo '{"id":1,"result":{}}' ;;
            *'"id":2'*) echo '{"method":"account/rateLimits/updated","params":{}}'; echo '{"id":2,\(answer)}' ;;
            *'"id":3'*) echo '{"id":3,"result":{"rateLimits":{"primary":{"usedPercent":0,"windowDurationMins":10080}},"rateLimitResetCredits":{"availableCount":0,"credits":[]}}}' ;;
          esac
        done
        """.write(to: tool, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        return (tool, log)
    }

    private static func requests(_ log: URL) throws -> [[String: Any]] {
        try String(contentsOf: log, encoding: .utf8).split(separator: "\n").compactMap { try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    }

    @Test func aCardIsUsedOnceAndTheLimitsAreReadAgain() async throws {
        let (tool, log) = try Self.codex(answering: #""result":{"outcome":"reset"}"#)
        let (outcome, reading) = try await ToolSource.useCodexReset("card-1", key: "key-1", tool: tool)
        #expect(outcome == .reset)
        #expect(reading?.meters.first?.remaining == 1 && reading?.resetCards == [])
        let asked = try Self.requests(log).filter { $0["method"] as? String == "account/rateLimitResetCredit/consume" }
        #expect(asked.count == 1)
        #expect(asked.first?["params"] as? [String: String] == ["creditId": "card-1", "idempotencyKey": "key-1"])
    }

    @Test("Without a name Codex chooses the card itself")
    func noName() async throws {
        let (tool, log) = try Self.codex(answering: #""result":{"outcome":"nothingToReset"}"#)
        #expect(try await ToolSource.useCodexReset(nil, key: "key-2", tool: tool).outcome == .nothingToReset)
        #expect(try Self.requests(log).compactMap { $0["params"] as? [String: String] }.contains(["idempotencyKey": "key-2"]))
    }

    @Test("A refusal and an unknown answer are not taken for a success", arguments: [#""error":{"code":-32601,"message":"Method not found"}"#, #""result":{"outcome":"later"}"#])
    func refused(answer: String) async throws {
        let (tool, _) = try Self.codex(answering: answer)
        await #expect(throws: SourceError.self) { try await ToolSource.useCodexReset("card-1", key: "key-3", tool: tool) }
    }

    @Test func aLostAnswerNeverTakesASecondCard() {
        let now = Date(timeIntervalSince1970: 1_798_200_000), others = [ResetCard(id: "card-2")]
        let lost = ResetAttempt(card: "card-1", key: "key-1", at: now)
        // The first card is gone from the list, so it may well have worked.
        #expect(ResetAttempt.next(after: lost, cards: others, at: now + 600) == lost && ResetAttempt.next(after: lost, cards: [], at: now + 600) == lost)
        #expect(ResetAttempt.next(after: lost, cards: others, at: now + 2 * 86_400)?.card == "card-2")
        #expect(ResetAttempt.next(after: nil, cards: others, at: now)?.card == "card-2" && ResetAttempt.next(after: nil, cards: [], at: now) == nil)
    }

    @Test func theNumberOfResets() { #expect([1, 2, 5, 11, 21].map(Format.resets) == ["1 скидання", "2 скидання", "5 скидань", "11 скидань", "21 скидання"]) }
}
