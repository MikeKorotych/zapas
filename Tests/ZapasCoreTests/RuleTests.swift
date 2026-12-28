import Foundation
import Testing
@testable import ZapasCore

private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
private let now = date("2026-12-24T16:00:00Z")
private let kyiv: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Kyiv")!
    return calendar
}()

@Suite(.inUkrainian) struct ScheduleTests {
    private let pace = Pace(background: 900, opened: 300, byHand: 180)

    @Test func eachReasonHasItsOwnPatience() {
        let attempts = Attempts(last: now)
        func due(_ after: TimeInterval, _ trigger: Trigger) -> Bool { attempts.isDue(at: now.addingTimeInterval(after), pace: pace, trigger: trigger) }
        #expect(!due(179, .byHand) && due(180, .byHand))
        #expect(!due(299, .opened) && due(300, .opened))
        #expect(!due(899, .background) && due(900, .background))
        #expect(Attempts().isDue(at: now, pace: pace, trigger: .background))
    }

    @Test func theServiceMayAskToWait() {
        var attempts = Attempts()
        attempts.failed(at: now, notBefore: now.addingTimeInterval(2000))
        #expect(!attempts.isDue(at: now.addingTimeInterval(1999), pace: pace, trigger: .byHand))
        #expect(attempts.isDue(at: now.addingTimeInterval(2001), pace: pace, trigger: .byHand))
    }

    @Test func failuresAreRetriedMoreAndMoreSeldom() {
        #expect((1...6).map(Attempts.pause) == [300, 600, 1200, 2400, 3600, 3600])
        var attempts = Attempts()
        attempts.failed(at: now)
        #expect(attempts.isDue(at: now.addingTimeInterval(300), pace: pace, trigger: .background))
        attempts.succeeded(at: now)
        #expect(attempts.failures == 0)
    }

    @Test func theRateSlowsDownOnlyTheBackground() {
        #expect(RefreshRate.usual.pace(pace).background == 900 && RefreshRate.seldom.pace(pace).background == 2700)
        #expect(RefreshRate.seldom.pace(pace).opened == 300 && RefreshRate.seldom.pace(pace).byHand == 180)
    }

    @Test func aClockMovedBackDoesNotFreezeTheApp() {
        #expect(Attempts(last: now.addingTimeInterval(86_400)).isDue(at: now, pace: pace, trigger: .background))
    }
}

@Suite(.inUkrainian) struct AttentionTests {
    @Test func burningMoneyAndLowLimitsByDate() {
        let readings: [ServiceID: Reading] = [
            .claudeAPI: Reading(takenAt: now, balances: [Balance(id: "a", amount: 150, unit: .money("USD"), grants: [Grant(amount: 120, expiresAt: date("2026-12-27T00:00:00Z"))])]),
            .openAI: Reading(takenAt: now, balances: [
                Balance(id: "b", title: "First", amount: 10, unit: .money("USD"), grants: [Grant(amount: 10, expiresAt: date("2027-01-06T00:00:00Z"))]),
                Balance(id: "c", title: "Second", amount: 10, unit: .money("USD"), grants: [Grant(amount: 10, expiresAt: date("2027-08-01T00:00:00Z"))]),
                Balance(id: "d", title: "Pennies", amount: 0.4, unit: .money("USD"), grants: [Grant(amount: 0.4, expiresAt: date("2026-12-25T00:00:00Z"))]),
            ]),
            .codex: Reading(takenAt: now, meters: [Meter(id: "w", title: "Тиждень", remaining: 0.09, resetsAt: date("2026-12-28T06:30:00Z"), isHeadline: true)]),
            .claude: Reading(takenAt: now, meters: [Meter(id: "m", title: "Fable", remaining: 0, resetsAt: date("2026-12-30T00:00:00Z"), isHeadline: false)]),
        ]
        let items = Attention.items(readings, now: now)
        #expect(items.map(\.service) == [.claudeAPI, .codex, .openAI])
        #expect(items[0].text.hasPrefix("$120,00 згорить"))
        // The hour is there only when it already matters.
        #expect(items[0].text.contains(" о ") && !items[2].text.contains(" о "))
        #expect(items[1].text.hasPrefix("лишилося 9 %"))
        #expect(items[2].text.contains("(First)"))
    }

    @Test func aSavedResetBurnsLikeMoney() {
        let soon = now.addingTimeInterval(2 * 86_400 + 3600)
        let reading = Reading(takenAt: now, resetCards: [now.addingTimeInterval(-60), soon.addingTimeInterval(86_400), soon].map { ResetCard(expiresAt: $0) })
        let items = Attention.items([.codex: reading], now: now)
        #expect(items.map(\.deadline) == [soon] && items[0].text.hasPrefix("скидання ліміту згорить ") && items[0].text.hasSuffix("за 2 дн 1 год"))
        #expect(Attention.items([.codex: Reading(takenAt: now, resetCards: [ResetCard(expiresAt: now.addingTimeInterval(30 * 86_400))])], now: now).isEmpty)
    }

    @Test func packsOfOneDayBurnTogether() {
        let day = date("2026-12-27T00:00:00Z")
        let balance = Balance(id: "a", amount: 30, unit: .money("USD"), grants: [
            Grant(amount: 5, expiresAt: day), Grant(amount: 7, expiresAt: day.addingTimeInterval(3600)), Grant(amount: 18, expiresAt: day.addingTimeInterval(90_000)),
        ])
        #expect(balance.nextExpiry(after: now)?.amount == 12)
        #expect(balance.nextExpiry(after: day.addingTimeInterval(4000))?.amount == 18)
        #expect(balance.nextExpiry(after: day.addingTimeInterval(200_000)) == nil)
        // Over several days, and never more than there is.
        #expect(balance.burning(after: now, before: day.addingTimeInterval(80_000)) == 12)
        #expect(balance.burning(after: now, before: day.addingTimeInterval(100_000)) == 30)
        #expect(Balance(id: "a", amount: 20, unit: .credits, grants: balance.grants).burning(after: now, before: .distantFuture) == 20)
    }
}

@Suite(.inUkrainian) struct FormatTests {
    @Test func numbers() {
        #expect(Format.percent(1 - 25.5 / 100) == "74 %")
        #expect(Format.percent(1 - 25.3 / 100) == "75 %")
        #expect(Format.percent(1 - 93.0 / 100) == "7 %")
        #expect(Format.percent(1) == "100 %")
        #expect(Format.percent(0.005) == "<1 %")
        #expect(Format.percent(0.003) == "<1 %")
        #expect(Format.percent(0) == "0 %")
        #expect(Format.money(12.5, "USD") == "$12,50")
        #expect(Format.money(-3.5, "USD") == "−$3,50")
        #expect(Format.money(12, "PLN") == "12,00 PLN")
        #expect(Format.count(2345.9) == "2\u{00A0}345")
    }

    @Test func briefForTheMenuBar() {
        #expect(Format.brief(5.9 * 86_400) == "5 дн" && Format.brief(47.5 * 3600) == "47 год" && Format.brief(3600) == "1 год")
        #expect(Format.brief(59 * 60 + 59) == "59 хв" && Format.brief(5) == "1 хв")
        #expect(Format.brief(Balance(id: "a", amount: 2400, unit: .credits, worth: 96.9)) == "$96")
        #expect(Format.brief(Balance(id: "a", amount: 12_345.6, unit: .credits)) == "12345")
        #expect(Format.brief(Balance(id: "a", amount: 7.99, unit: .money("EUR"))) == "€7" && Format.brief(Balance(id: "a", amount: 7, unit: .money("PLN"))) == "7 PLN")
    }

    @Test func time() {
        #expect(Format.duration(5 * 86_400 + 22 * 3600 + 59) == "5 дн 22 год")
        #expect(Format.duration(3 * 3600) == "3 год")
        #expect(Format.duration(4 * 3600 + 7 * 60) == "4 год 7 хв")
        #expect(Format.duration(16.4 * 86_400) == "16 дн")
        #expect(Format.duration(20) == "менше хвилини")
        #expect(Format.day(date("2026-12-27T10:00:00Z"), now: now, calendar: kyiv) == "27 груд.")
        #expect(Format.day(date("2027-01-09T10:00:00Z"), now: now, calendar: kyiv) == "9 січ.")
        #expect(Format.day(date("2027-08-01T10:00:00Z"), now: now, calendar: kyiv) == "1 серп. 2027")
        #expect(Format.moment(date("2026-12-28T06:30:49Z"), now: now, calendar: kyiv) == "28 груд. о 08:30")
        #expect(Format.moment(date("2026-12-24T21:15:00Z"), now: now, calendar: kyiv) == "о 23:15")
        #expect(Format.age(now.addingTimeInterval(-30), now: now) == "щойно")
    }
}

@Suite(.inUkrainian) struct BurningTests {
    private let end = date("2026-12-27T00:00:00Z")

    private func snapshot(typedAt: Date = now) -> Snapshot {
        var snapshot = Snapshot()
        snapshot.manual = [ManualBalance(service: .claudeAPI, amount: 50, expiresAt: end, asOf: typedAt), ManualBalance(service: .openRouter, amount: 4, asOf: typedAt)]
        let grants = [Grant(amount: 20, expiresAt: end), Grant(amount: 7, expiresAt: date("2026-12-01T00:00:00Z"))]
        snapshot[.openAI].reading = Reading(takenAt: now, balances: [Balance(id: "o", amount: 30, unit: .money("USD"), grants: grants)])
        return snapshot
    }

    @Test func burnedMoneyLeavesEverySum() {
        let before = end.addingTimeInterval(-1), after = end.addingTimeInterval(1)
        #expect(snapshot().dollars(at: before) == 84)
        #expect(snapshot().dollars(at: after) == 14)
        #expect(snapshot().reading(.claudeAPI, at: before)?.balances.first?.nextExpiry(after: before)?.amount == 50)
        let typed = snapshot().reading(.claudeAPI, at: after)?.balances.first
        #expect(typed?.amount == 0)
        #expect(typed?.burnedAt == end)
        // The service had already left out the part that burned before it answered.
        #expect(snapshot().reading(.openAI, at: after)?.balances.first?.amount == 10)
    }

    @Test func editingTheRowLaterDoesNotBringTheMoneyBack() {
        let later = end.addingTimeInterval(86_400)
        #expect(snapshot(typedAt: later).reading(.claudeAPI, at: later)?.balances.first?.amount == 0)
    }

    @Test func dollarsShrinkTogetherWithTheCredits() {
        let balance = Balance(id: "c", amount: 1000, unit: .credits, worth: 40, grants: [Grant(amount: 250, expiresAt: end)])
        let rest = balance.settled(readAt: now, now: end)
        #expect(rest.amount == 750)
        #expect(rest.worth == 30)
        #expect(rest.settled(readAt: now, now: end) == rest)
    }

    @Test func aDebtStaysADebt() {
        let balance = Balance(id: "d", amount: -3, unit: .money("USD"), grants: [Grant(amount: 5, expiresAt: end)])
        #expect(balance.settled(readAt: now, now: end).amount == -3)
    }
}

@Suite(.inUkrainian) struct ManualTests {
    @Test func studiosAreTypedInCredits() {
        var snapshot = Snapshot()
        snapshot.manual = [ManualBalance(service: .miniMax, amount: 1500, asOf: now), ManualBalance(service: .openAI, amount: 5, asOf: now), ManualBalance(service: .googleCloud, amount: 6, asOf: now)]
        #expect(snapshot.reading(.miniMax, at: now)?.balances.first?.unit == .credits)
        #expect(snapshot.dollars(at: now) == 11)
    }

    /// A file that cannot be read would cost the user every row typed by hand.
    @Test func theFileOfTheFirstVersionStillOpens() throws {
        let file = #"""
        {"manual":[{"amount":5,"asOf":"2026-12-23T12:00:00Z","currency":"USD","expiresAt":"2027-01-06T00:00:00Z","id":"6E6F7472-6561-4C00-8000-000000000001","service":"openAI","title":"First"}],
         "records":{"codex":{"attempts":{"failures":0,"last":"2026-12-24T17:00:00Z"},"isConnected":true,"needsSignIn":false,
          "reading":{"balances":[{"amount":100,"grants":[],"id":"credits","unit":{"credits":{}},"worth":4}],"meters":[{"id":"main-primary","isHeadline":true,"remaining":0.5,"title":"Тиждень"}],
          "notes":[],"plan":"Pro","takenAt":"2026-12-24T17:00:00Z"}}}}
        """#
        let snapshot = try Storage.decoder.decode(Snapshot.self, from: Data(file.utf8))
        #expect(snapshot.manual.first?.title == "First")
        #expect(snapshot[.codex].reading?.balances.first?.worth == 4)
    }

    private func typed(_ titles: String...) -> Snapshot {
        var snapshot = Snapshot()
        snapshot.manual = titles.map { ManualBalance(service: .openAI, title: $0, amount: 5, asOf: now) } + [ManualBalance(service: .googleCloud, amount: 5, asOf: now)]
        return snapshot
    }

    private func live(_ titles: String?...) -> Reading {
        Reading(takenAt: now, balances: titles.enumerated().map { Balance(id: "\($0)", title: $1, amount: 1, unit: .money("USD")) })
    }

    private func left(_ snapshot: Snapshot, after reading: Reading) -> [String] {
        var snapshot = snapshot
        snapshot.replaceManual(of: .openAI, with: reading)
        return snapshot.manual.map { "\($0.service.rawValue) \($0.title)" }
    }

    @Test func liveBalanceTakesThePlaceOfTheSameAccountsOnly() {
        #expect(left(typed("First", "Second"), after: live("first")) == ["openAI Second", "googleCloud "])
        #expect(left(typed("First", "Second"), after: live("A", "B")) == ["googleCloud "])
        #expect(left(typed(""), after: live(nil)) == ["googleCloud "])
        // A service with limits and no balance: the limit is what replaces the row.
        #expect(left(typed("Any"), after: live()) == ["googleCloud "])
    }
}

/// The tools run on a queue of their own, which speaks the language of the Mac and not the one of a test.
@Suite struct ChildProcessTests {
    /// The second one waits for the first, which goes on until the second has started.
    @Test func whoeverStandsInLineIsLetInWhenSomebodyWaits() async throws {
        let line = ChildProcess.line(at: .userInitiated)
        let shell = URL(filePath: "/bin/sh"), mark = "started-\(UUID().uuidString)"
        async let first = ChildProcess.run(shell, ["-c", "for i in $(seq 100); do [ -f \(mark) ] && { rm \(mark); echo together; exit; }; sleep 0.1; done"], timeout: 15, on: line) { try $0.wholeOutput() }
        try await Task.sleep(for: .seconds(0.3))
        async let second = ChildProcess.run(shell, ["-c", "touch \(mark); echo two"], timeout: 15, on: line) { try $0.wholeOutput() }
        try await Task.sleep(for: .seconds(0.5))
        #expect(line.operationCount == 2)
        line.maxConcurrentOperationCount = 4
        #expect(String(decoding: try await first, as: UTF8.self).contains("together"))
        _ = try await second
    }

    private let shell = URL(filePath: "/bin/sh")

    /// The answer is several times longer than a pipe holds, and there is noise before it.
    @Test func findsTheAnswerAmongTheNoise() async throws {
        let tool = #"$| = 1; while (<STDIN>) { print "starting...\n{\"method\":\"noise\"}\n{\"id\":2,\"text\":\"" . ("a" x 300000) . "\"}\n" }"#
        let answer = try await ChildProcess.run(URL(filePath: "/usr/bin/perl"), ["-e", tool], timeout: 10) { child in
            try child.send(["id": 2, "method": "ask"])
            return try child.answer { $0["id"] as? Int == 2 }
        }
        #expect((answer["text"] as? String)?.count == 300_000)
    }

    @Test func aSilentToolIsStopped() async throws {
        let started = Date()
        await #expect(throws: SourceError.self) {
            // It ignores both a closed stdin and SIGTERM.
            try await ChildProcess.run(shell, ["-c", "trap '' TERM; echo $$ > stubborn.pid; while true; do sleep 0.2; done"], timeout: 1) { try $0.wholeOutput() }
        }
        #expect(Date().timeIntervalSince(started) < 9)
        let file = Storage.folder.appending(path: "tools/stubborn.pid")
        let pid = try #require(Int32(try String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
        try? FileManager.default.removeItem(at: file)
        #expect(kill(pid, 0) == -1)
    }

    @Test func aToolThatQuitsEarlyIsAnErrorNotACrash() async {
        await #expect(throws: SourceError.failed(t("true завершився без відповіді", "true quit without an answer"))) {
            try await ChildProcess.run(URL(filePath: "/usr/bin/true"), [], timeout: 5) { child in
                usleep(200_000)
                try child.send(["id": 1])
                return try child.answer { _ in true }
            }
        }
    }

    @Test func theToolSaysItIsSignedOut() async {
        await #expect(throws: SourceError.signedOut(t("Потрібно знову увійти в sh", "Sign in to sh again"))) {
            try await ChildProcess.run(shell, ["-c", "echo 'Error: Not logged in' >&2; exit 1"], timeout: 5) { try $0.answer { _ in true } }
        }
    }

    @Test func aNetworkErrorIsNotASignOut() async {
        // The address in it has both «auth» and «token».
        let words = "failed to refresh: error sending request for url (https://auth.example.com/oauth/token)"
        await #expect(throws: SourceError.failed(t("Немає зв'язку із сервісом", "No connection to the service"))) {
            try await ChildProcess.run(shell, ["-c", "echo '\(words)' >&2; exit 1"], timeout: 5) { try $0.answer { _ in true } }
        }
    }

    @Test func aToolThatKeepsComplainingDoesNotHoldTheOthersUp() async throws {
        let start = Date()
        let output = try await ChildProcess.run(URL(filePath: "/bin/sh"), ["-c", "echo done; exec 1>&-; while true; do echo noise >&2; sleep 0.1; done"], timeout: 1, on: ChildProcess.line(at: .userInitiated)) { try $0.wholeOutput() }
        #expect(String(decoding: output, as: UTF8.self) == "done\n")
        #expect(Date().timeIntervalSince(start) < 8)
    }

    @Test func aToolFindsTheProgramsNextToIt() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for (name, text) in [("tool", "#!/usr/bin/env neighbour-of-tool\n"), ("neighbour-of-tool", "#!/bin/sh\necho found\n")] {
            let file = folder.appending(path: name)
            try Data(text.utf8).write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        }
        let output = try await ChildProcess.run(folder.appending(path: "tool"), [], timeout: 5) { try $0.wholeOutput() }
        #expect(String(decoding: output, as: UTF8.self) == "found\n")
    }

    @Test func inheritsNothing() async throws {
        let output = try await ChildProcess.run(URL(filePath: "/usr/bin/env"), [], timeout: 5) { try $0.wholeOutput() }
        let names = Set(String(decoding: output, as: UTF8.self).split(separator: "\n").compactMap { $0.split(separator: "=").first.map(String.init) })
        #expect(names.subtracting(ChildProcess.environment.keys).subtracting(["__CF_USER_TEXT_ENCODING"]).isEmpty)
    }
}
