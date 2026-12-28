import Foundation
import Testing
@testable import ZapasCore

/// The tick on the bars, and whose resets stand next to them.
@Suite struct TempoTests {
    private let now = Date(timeIntervalSince1970: 1_798_200_000), day: TimeInterval = 86_400

    private func week(_ left: Double, daysAhead: Double, length: TimeInterval? = Meter.week) -> Meter {
        Meter(id: "7d", title: "Week", remaining: left, resetsAt: now.addingTimeInterval(daysAhead * day), isHeadline: true, length: length)
    }

    @Test func theTickIsTheTimeLeft() {
        #expect(week(0.5, daysAhead: 3.5).timeLeft(at: now) == 0.5)
        // The clocks differ a little: a window that has just begun is not longer than itself.
        #expect(week(1, daysAhead: 7.01).timeLeft(at: now) == 1)
        #expect(week(0.5, daysAhead: -0.1).timeLeft(at: now) == nil && week(0.5, daysAhead: 3, length: nil).timeLeft(at: now) == nil)
    }

    @Test func theForecastFollowsThePace() {
        // Half of the limit in two days of seven: two more days.
        #expect(week(0.5, daysAhead: 5).forecast(at: now) == .runsOut(now.addingTimeInterval(2 * day)))
        #expect(week(0.8, daysAhead: 3.5).forecast(at: now) == .lasts && week(1, daysAhead: 3.5).forecast(at: now) == .lasts)
        // Too early to tell, already empty, already over.
        #expect(week(0.9, daysAhead: 6.9).forecast(at: now) == nil && week(0, daysAhead: 3).forecast(at: now) == nil && week(0.5, daysAhead: -1).forecast(at: now) == nil)
    }

    @Test func claudeKeepsItsLimitsAndGetsTheResets() throws {
        var snapshot = Snapshot()
        snapshot.claudeResets.reading = Reading(takenAt: now, resetCards: [ResetCard(id: "a", expiresAt: now.addingTimeInterval(3 * day), model: "Fable", isIdle: true)])
        // Without the limits there is nothing to show the resets next to.
        #expect(snapshot.reading(.claude, at: now) == nil)
        let fable = Meter(id: "model-Fable", title: "Fable", remaining: 0.4, resetsAt: now.addingTimeInterval(day), isHeadline: false)
        snapshot[.claude].reading = Reading(takenAt: now, meters: [week(1, daysAhead: 4), fable])
        let saved = try Storage.decoder.decode(Snapshot.self, from: Storage.encoder.encode(snapshot))
        let reading = try #require(saved.reading(.claude, at: now)), card = try #require(reading.resetCards(at: now).first)
        #expect(reading.meters.count == 2 && reading.meter(for: card, at: now)?.title == "Fable")
        // The limit was read no earlier than the card, so it is right.
        #expect(!reading.isIdle(card, at: now) && reading.isIdle(ResetCard(), at: now))
        #expect(Attention.items([.claude: reading], now: now).count == 1)
        // After a reset the website knows about it first.
        snapshot[.claude].reading?.takenAt = now - 60
        let later = try #require(snapshot.reading(.claude, at: now))
        #expect(later.isIdle(later.resetCards(at: now)[0], at: now))
    }

    @Test func aNewResetOfClaudeIsNews() {
        func reading(_ ids: [String]) -> Reading { Reading(takenAt: now, resetCards: ids.map { ResetCard(id: $0) }) }
        #expect(Notice.granted(from: reading([]), to: reading(["a#1"]), of: .claude, settings: NoticeSettings(), at: now) != nil)
        #expect(Notice.granted(from: reading(["a#1", "a#2"]), to: reading(["a#1"]), of: .claude, settings: NoticeSettings(), at: now) == nil)
    }
}
