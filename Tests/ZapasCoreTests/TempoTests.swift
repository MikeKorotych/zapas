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

    @Test func onlyASureForecastIsAWarning() throws {
        // Half in two days of seven: it ends three days early. Rounded to the hour.
        let end = try #require(week(0.5, daysAhead: 5).runsOutEarly(at: now))
        #expect(abs(end.timeIntervalSince(now) - 2 * day) <= 1800 && end.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 3600) == 0)
        // Lasts; ends only two hours early; the first hours of a window; one long request; no length.
        #expect(week(0.8, daysAhead: 3.5).runsOutEarly(at: now) == nil)
        #expect(week(0.495, daysAhead: 3.5).runsOutEarly(at: now) == nil)
        #expect(week(0.85, daysAhead: 6.5).runsOutEarly(at: now) == nil)
        #expect(week(0.5, daysAhead: 5, length: nil).runsOutEarly(at: now) == nil)
    }

    @Test func attentionTellsWhenALimitEnds() {
        func texts(_ meters: [Meter], withForecast: Bool = true) -> [String] { Attention.items([.codex: Reading(takenAt: now, meters: meters)], now: now, withForecast: withForecast).map(\.text) }
        let fast = texts([week(0.5, daysAhead: 5)]), low = texts([week(0.08, daysAhead: 2.1)])
        #expect(fast.count == 1 && fast[0].contains("закінчиться") && fast[0].contains("оновиться") || fast[0].contains("runs out"))
        #expect(low.count == 1 && (low[0].hasPrefix("лишилося 8 %, закінчиться") || low[0].hasPrefix("8% left, runs out")))
        #expect(texts([week(0.5, daysAhead: 5)], withForecast: false).isEmpty)
        #expect(texts([week(0.08, daysAhead: 2.1)], withForecast: false).count == 1 && texts([week(0.8, daysAhead: 3)]).isEmpty)
        // Empty: there is nothing left to run out, only the reset to wait for.
        let empty = texts([week(0, daysAhead: 2)])
        #expect(empty.count == 1 && !empty[0].contains("закінчиться") && !empty[0].contains("runs out"))
    }

    @Test func theForecastIsNeverInThePast() throws {
        // Four minutes past a full ten: rounded down, the end would be before now.
        let now = Date(timeIntervalSinceReferenceDate: (now.timeIntervalSinceReferenceDate / 600).rounded(.down) * 600 + 240)
        let meter = Meter(id: "5h", title: "5h", remaining: 0.01, resetsAt: now.addingTimeInterval(4 * Meter.hour), isHeadline: true, length: 5 * Meter.hour)
        let end = try #require(meter.runsOutEarly(at: now))
        #expect(end > now && end.timeIntervalSince(now) < 600)
    }

    @Test func theForecastIsToldOnceInAWindow() throws {
        var snapshot = Snapshot(), settings = NoticeSettings()
        func due() -> [Notice] { Notice.due(snapshot, of: Arrangement(), settings: settings, at: now) }
        snapshot[.codex].reading = Reading(takenAt: now, meters: [week(0.5, daysAhead: 5)])
        #expect(due().isEmpty)
        settings.pace = true
        let first = try #require(due().first)
        #expect(first.kind == .pace && due().count == 1)
        // Later in the same window it is the same news, and in the next one it is new.
        snapshot[.codex].reading = Reading(takenAt: now, meters: [week(0.3, daysAhead: 5.001)])
        #expect(due().allSatisfy(first.isSame))
        snapshot[.codex].reading = Reading(takenAt: now, meters: [week(0.2, daysAhead: 6)])
        #expect(due().count == 1 && !due()[0].isSame(as: first))
        // Below the line of «almost used up» only that is told.
        settings.low = true
        snapshot[.codex].reading = Reading(takenAt: now, meters: [week(0.05, daysAhead: 5)])
        #expect(due().map(\.kind) == [.low])
        let saved = try JSONDecoder().decode(NoticeSettings.self, from: JSONEncoder().encode(settings))
        #expect(saved == settings)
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
