import Foundation
import Testing
@testable import ZapasCore

@Suite("What is worth a message", .inUkrainian)
struct NoticeTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let hour: TimeInterval = 3600, day: TimeInterval = 86_400

    private static func meter(_ id: String, _ title: String, _ remaining: Double, in seconds: TimeInterval, isHeadline: Bool = true) -> Meter {
        Meter(id: id, title: title, remaining: remaining, resetsAt: now.addingTimeInterval(seconds), isHeadline: isHeadline)
    }

    private static func settings(_ edit: (inout NoticeSettings) -> Void) -> NoticeSettings {
        var settings = NoticeSettings()
        edit(&settings)
        return settings
    }

    private static func due(_ reading: Reading, _ service: ServiceID = .codex, at time: Date = now, off: Set<ServiceID> = [], _ edit: (inout NoticeSettings) -> Void) -> [Notice] {
        var snapshot = Snapshot()
        snapshot[service].reading = reading
        return Notice.due(snapshot, of: Arrangement(off: off), settings: settings(edit), at: time)
    }

    private static let full = Reading(takenAt: now, meters: [meter("5h", "5 год", 0, in: hour), meter("7d", "Тиждень", 0.04, in: day)], balances: [
        Balance(id: "c", amount: 100, unit: .money("USD"), grants: [Grant(amount: 40, expiresAt: now.addingTimeInterval(20 * hour))]),
    ], resetCards: [ResetCard(id: "a", expiresAt: now.addingTimeInterval(5 * hour))])

    @Test func nothingIsToldUntilAsked() {
        #expect(!NoticeSettings().isSilent && NoticeSettings().cards)
        #expect(Self.settings { $0.cards = false }.isSilent)
        #expect(Self.due(Self.full) { _ in }.isEmpty)
    }

    @Test func aServiceThatIsOffIsSilent() {
        #expect(!Self.due(Self.full) { $0.burning = true }.isEmpty)
        #expect(Self.due(Self.full, off: [.codex]) { $0.burning = true }.isEmpty)
    }

    @Test("Money and saved up resets, as many days before as the user wants")
    func burning() {
        let notices = Self.due(Self.full) { $0.burning = true }
        #expect(notices.map(\.title) == ["Codex: згорить скидання ліміту", "Codex: згорить $40,00"])
        #expect(notices[1].text.hasSuffix("за 20 год."))
        let later = Reading(takenAt: Self.now, balances: [Balance(id: "c", title: "First", amount: 5, unit: .credits, grants: [Grant(amount: 5, expiresAt: Self.now.addingTimeInterval(2.5 * Self.day))])])
        #expect(Self.due(later) { $0.burning = true }.isEmpty)
        #expect(Self.due(later) { $0.burning = true; $0.daysBefore = 3 }.map(\.title) == ["Codex, First: згорить 5 кредитів"])
        // Pennies are not worth it.
        let pennies = Reading(takenAt: Self.now, balances: [Balance(id: "c", amount: 0.5, unit: .money("USD"), grants: [Grant(amount: 0.5, expiresAt: Self.now.addingTimeInterval(Self.hour))])])
        #expect(Self.due(pennies) { $0.burning = true }.isEmpty)
    }

    @Test("Little left: only of the limits that can stop the whole service")
    func low() {
        let reading = Reading(takenAt: Self.now, meters: [
            Self.meter("5h", "5 год", 0, in: Self.hour), Self.meter("7d", "Тиждень", 0.12, in: Self.day), Self.meter("m", "Spark", 0, in: Self.day, isHeadline: false),
        ])
        #expect(Self.due(reading) { $0.low = true }.map(\.title) == ["Codex: ліміт вичерпано"])
        #expect(Self.due(reading) { $0.low = true; $0.lowLimit = 0.15 }.map(\.title) == ["Codex: ліміт вичерпано", "Codex: лишилося 12 %"])
        // Exactly at the threshold, the way the parsers count it.
        for (used, limit) in [(85.0, 0.15), (95, 0.05), (90, 0.1), (75, 0.25)] {
            let edge = Reading(takenAt: Self.now, meters: [Self.meter("7d", "Тиждень", 1 - used / 100, in: Self.day)])
            #expect(Self.due(edge) { $0.low = true; $0.lowLimit = limit }.count == 1)
        }
    }

    @Test("Full again: the long window always, the short one only when it was in the way")
    func renewed() {
        func over(_ short: Double, _ long: Double) -> Reading {
            Reading(takenAt: Self.now.addingTimeInterval(-Self.hour), meters: [Self.meter("5h", "5 год", short, in: -60), Self.meter("7d", "Тиждень", long, in: -60)])
        }
        #expect(Self.due(over(0.05, 0.8)) { $0.week = true }.map(\.subject) == ["7d"])
        #expect(Self.due(over(0.05, 0.8)) { $0.hours = true }.map(\.subject) == ["5h"])
        #expect(Self.due(over(0.5, 0.8)) { $0.hours = true }.isEmpty)
        // Nothing had been spent, so nothing came back.
        #expect(Self.due(over(1, 1)) { $0.week = true; $0.hours = true }.isEmpty)
        // After a night it is still news, after a week away it is not.
        #expect(Self.due(over(0, 0), at: Self.now.addingTimeInterval(8 * Self.hour)) { $0.week = true }.count == 1)
        #expect(Self.due(over(0, 0), at: Self.now.addingTimeInterval(7 * Self.day)) { $0.week = true }.isEmpty)
    }

    @Test("A limit given back before its time")
    func early() {
        func reading(_ remaining: Double, _ end: TimeInterval) -> Reading { Reading(takenAt: Self.now, meters: [Self.meter("7d", "Тиждень", remaining, in: end)]) }
        func early(_ old: Reading, _ new: Reading) -> [Notice] { Notice.early(from: old, to: new, of: .claude, settings: Self.settings { $0.week = true }, at: Self.now) }
        #expect(early(reading(0.1, 3 * Self.day), reading(1, 7 * Self.day)).map(\.title) == ["Claude: ліміт оновили достроково"])
        // Full again with the same end, or with none until the first request.
        #expect(early(reading(0.1, 3 * Self.day), reading(1, 3 * Self.day)).count == 1)
        #expect(early(reading(0.1, 3 * Self.day), Reading(takenAt: Self.now, meters: [Meter(id: "7d", title: "Тиждень", remaining: 1, isHeadline: true)])).count == 1)
        // The same window with a little more in it, the same with less, an ordinary new one, and a window that only moved.
        #expect(early(reading(0.1, 3 * Self.day), reading(0.3, 3 * Self.day)).isEmpty)
        #expect(early(reading(0.5, 3 * Self.day), reading(0.4, 3 * Self.day)).isEmpty)
        #expect(early(reading(0.1, -60), reading(1, 7 * Self.day)).isEmpty)
        #expect(early(reading(0.5, 3 * Self.day), reading(0.5, 4 * Self.day)).isEmpty)
    }

    @Test("A new limit reset, whether Codex names the cards or only counts them")
    func granted() {
        func reading(_ cards: [ResetCard]?) -> Reading { Reading(takenAt: Self.now, meters: [Self.meter("7d", "Тиждень", 0.04, in: Self.day)], resetCards: cards) }
        func granted(_ old: [ResetCard]?, _ new: [ResetCard]?, _ edit: (inout NoticeSettings) -> Void = { _ in }) -> Notice? {
            Notice.granted(from: reading(old), to: reading(new), of: .codex, settings: Self.settings(edit), at: Self.now)
        }
        let a = ResetCard(id: "a", expiresAt: Self.now + 9 * Self.day), b = ResetCard(id: "b", expiresAt: Self.now + 3 * Self.day)
        #expect(granted([], [a])?.title == "Codex: вам дали скидання ліміту")
        #expect(granted([], [a])?.text.hasPrefix("Зараз лишилося 4 %. Діє до ") == true)
        #expect(granted([a], [a, b])?.subject == "b")
        // One used and another one given.
        #expect(granted([a], [b])?.subject == "b")
        #expect(granted([], [ResetCard(), ResetCard()])?.title == "Codex: вам дали 2 скидання")
        #expect(granted([a, b], [a]) == nil && granted([a], [a]) == nil && granted([ResetCard()], [ResetCard()]) == nil)
        // After an update from a version that did not count them.
        #expect(granted(nil, [a]) == nil)
        #expect(granted([], [a]) { $0.cards = false } == nil)
    }

    @Test("The same event with a slightly different time is told once")
    func sameEvent() {
        let first = Self.due(Self.full) { $0.low = true }
        var again = first[1]
        again.date += 40
        again.title = "Codex: лишилося 3 %"
        #expect(again.isSame(as: first[1]) && !again.isSame(as: first[0]))
        again.date += Self.day * 7
        #expect(!again.isSame(as: first[1]))
    }

    @Test func settingsOfAnotherVersion() throws {
        let read = try JSONDecoder().decode(NoticeSettings.self, from: Data(#"{"burning":true,"daysBefore":"many","weather":true,"lowLimit":0.25}"#.utf8))
        #expect(read == Self.settings { $0.burning = true; $0.lowLimit = 0.25 })
        #expect(try JSONDecoder().decode(NoticeSettings.self, from: JSONEncoder().encode(read)) == read)
    }

    /// The length of a window is known only from its title, so the titles of the parsers have to agree with it.
    @Test func hoursAndDays() {
        #expect([windowTitle(minutes: 300), "Gemini · 5 год"].allSatisfy { Self.meter("a", $0, 1, in: 0).isShort })
        #expect([windowTitle(minutes: 10080), windowTitle(minutes: 43200), windowTitle(minutes: 4320), "День", "Кредити"].allSatisfy { !Self.meter("a", $0, 1, in: 0).isShort })
    }
}
