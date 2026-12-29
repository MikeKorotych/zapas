import Foundation
import Testing
@testable import ZapasCore

@Suite("What the user chose to see", .inUkrainian)
struct ArrangementTests {
    @Test func everythingIsThereAtFirst() {
        let arrangement = Arrangement()
        #expect(arrangement.items.map(\.block) == Block.allCases && arrangement.items.allSatisfy(\.isShown))
        #expect(arrangement.items.map(\.style) == [.card, .bars, .columns, .list, .list])
        // Those that came later wait until somebody asks for them.
        #expect(arrangement.off == [.copilot, .cursor])
        #expect(arrangement.watched == ServiceID.allCases.filter { !Arrangement.newcomers.contains($0) })
        #expect(arrangement.inBar == [.claude, .codex, .antigravity, .grok])
    }

    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// Dollars that burn in two days, at every named service.
    private static func burning(_ services: ServiceID...) -> Snapshot {
        var snapshot = Snapshot()
        for service in services {
            snapshot[service].reading = Reading(takenAt: now, balances: [
                Balance(id: "a", amount: 10, unit: .money("USD"), grants: [Grant(amount: 10, expiresAt: now.addingTimeInterval(2 * 86_400))]),
            ])
        }
        return snapshot
    }

    @Test("A hidden block is only not drawn: its services are still watched and warned about")
    func hiddenBlock() {
        let snapshot = Self.burning(.claudeAPI)
        var arrangement = Arrangement()
        arrangement.setShown(.credits, false)
        #expect(snapshot.blocks(of: arrangement, at: Self.now).map(\.block) == [.attention, .subscriptions, .studios])
        #expect(snapshot.attention(of: arrangement, at: Self.now).map(\.service) == [.claudeAPI])
        #expect(arrangement.watched == Arrangement().watched)
        #expect(arrangement.inBar == Arrangement().inBar)
    }

    @Test("A service that is switched off is gone everywhere, whatever is chosen for the menu bar")
    func serviceOff() {
        var arrangement = Arrangement()
        arrangement.setOn(.grok, false)
        arrangement.setOn(.openRouter, false)
        arrangement.setInBar(.codex, false)
        #expect(!arrangement.watched.contains(.grok) && !arrangement.watched(.credits).contains(.openRouter))
        #expect(arrangement.inBar == [.claude, .antigravity])
        arrangement.setOn(.grok, true)
        #expect(arrangement.inBar == [.claude, .antigravity, .grok])
        // Codex is only out of the menu bar.
        #expect(arrangement.watched(.subscription) == [.claude, .codex, .antigravity, .grok])
    }

    @Test("A service that is switched off takes its warning with it, and with the last warning goes the whole card")
    func warningOfServiceOff() {
        let snapshot = Self.burning(.claudeAPI, .openAI)
        var arrangement = Arrangement()
        arrangement.setOn(.claudeAPI, false)
        #expect(snapshot.attention(of: arrangement, at: Self.now).map(\.service) == [.openAI])
        arrangement.setOn(.openAI, false)
        #expect(snapshot.blocks(of: arrangement, at: Self.now).map(\.block) == [.subscriptions, .credits, .studios])
    }

    @Test("A block without a single service is not drawn")
    func emptyBlocks() {
        var arrangement = Arrangement()
        ServiceID.allCases.filter { $0.group == .studio }.forEach { arrangement.setOn($0, false) }
        #expect(Snapshot().blocks(of: arrangement, at: Self.now).map(\.block) == [.subscriptions, .credits])
        Block.allCases.forEach { arrangement.setShown($0, false) }
        #expect(Self.burning(.claudeAPI).blocks(of: arrangement, at: Self.now).isEmpty)
    }

    @Test("The credits of a subscription keep the block when every API is switched off, and go away with the subscription")
    func wallets() {
        let snapshot = Self.burning(.codex)
        var arrangement = Arrangement()
        #expect(snapshot.services(in: .credits, of: arrangement, at: Self.now) == [.claudeAPI, .openAI, .googleCloud, .openRouter, .codex])
        ServiceID.allCases.filter { $0.group == .credits }.forEach { arrangement.setOn($0, false) }
        #expect(snapshot.services(in: .credits, of: arrangement, at: Self.now) == [.codex])
        #expect(snapshot.blocks(of: arrangement, at: Self.now).contains { $0.block == .credits })
        arrangement.setOn(.codex, false)
        #expect(!snapshot.blocks(of: arrangement, at: Self.now).contains { $0.block == .credits })
    }

    @Test func moving() {
        var arrangement = Arrangement()
        arrangement.move(.studios, to: .subscriptions)
        #expect(arrangement.items.map(\.block) == [.attention, .studios, .subscriptions, .spending, .credits])
        arrangement.move(.attention, to: .credits)
        #expect(arrangement.items.map(\.block) == [.studios, .subscriptions, .spending, .credits, .attention])
        #expect(!arrangement.isPanelUntouched)
        arrangement.setOn(.grok, false)
        arrangement.resetPanel()
        // The look starts over; which services there are does not.
        #expect(arrangement.isPanelUntouched && arrangement.off == [.grok, .copilot, .cursor])
    }

    @Test("Services change places everywhere at once, past those that are switched off")
    func movingServices() {
        var arrangement = Arrangement()
        arrangement.setOn(.codex, false)
        arrangement.move(.grok, to: .claude)
        #expect(arrangement.services(.subscription) == [.grok, .claude, .codex, .antigravity, .copilot, .cursor])
        arrangement.move(.claude, to: .antigravity)
        #expect(arrangement.watched(.subscription) == [.grok, .antigravity, .claude] && arrangement.inBar == [.grok, .antigravity, .claude])
        arrangement.move(.openRouter, to: .openAI)
        #expect(arrangement.services(.credits) == [.claudeAPI, .openRouter, .openAI, .googleCloud])
        #expect(arrangement.services(.studio) == [.elevenLabs, .higgsfield, .miniMax])
        #expect(Self.burning(.claudeAPI, .openRouter).services(in: .credits, of: arrangement, at: Self.now).prefix(2) == [.claudeAPI, .openRouter])
        // One the saved order has never heard of goes to its usual place, and no service is there twice.
        #expect(Arrangement(order: [.grok, .grok, .miniMax]).services(.subscription) == [.claude, .codex, .antigravity, .grok, .copilot, .cursor])
        #expect(Set(Arrangement(order: [.grok, .miniMax]).order) == Set(ServiceID.allCases))
    }

    /// A short window with 60 % left, a long one with 20 %, one of a single model with nothing, and a wallet.
    private static var limits: Snapshot {
        var snapshot = Snapshot()
        snapshot[.codex].reading = Reading(takenAt: now, meters: [
            Meter(id: "5h", title: "5 год", remaining: 0.6, resetsAt: now.addingTimeInterval(3 * 3600), isHeadline: true),
            Meter(id: "7d", title: "Тиждень", remaining: 0.2, resetsAt: now.addingTimeInterval(4 * 86_400), isHeadline: true),
            Meter(id: "model", title: "Spark", remaining: 0, resetsAt: now.addingTimeInterval(86_400), isHeadline: false),
        ], balances: [Balance(id: "c", amount: 2400, unit: .credits, worth: 96.4)])
        return snapshot
    }

    @Test("The menu bar shows the weekly limit until the user picks others")
    func barChoices() {
        var arrangement = Arrangement()
        func values(at time: Date = Self.now) -> [BarValue] { Self.limits.barValues(.codex, of: arrangement, at: time) }
        #expect(values() == [.limit(0.2)])
        arrangement.setBarChoice(.codex, BarChoice(limits: ["model", "5h"], reset: true, credits: true))
        // In the order of the service, and the time is of the nearest one.
        #expect(values() == [.limit(0.6), .limit(0), .text("3 год"), .text("$96")])
        // A window that has started over has no number until the next answer.
        #expect(values(at: Self.now.addingTimeInterval(4 * 3600)) == [.limit(nil), .limit(0), .text("20 год"), .text("$96")])
        // The plan has lost the chosen window.
        arrangement.setBarChoice(.codex, BarChoice(limits: ["gone"]))
        #expect(values() == [.limit(0.2)])
        #expect(Self.limits.barValues(.grok, of: arrangement, at: Self.now) == [.limit(nil)])
        arrangement.setBarChoice(.codex, BarChoice())
        #expect(arrangement == Arrangement())
    }

    @Test("A limit of a few hours stands in the menu bar only when it is asked for or there is no other")
    func weeklyInBar() {
        func snapshot(_ meters: Meter...) -> Snapshot {
            var snapshot = Snapshot()
            snapshot[.claude].reading = Reading(takenAt: Self.now, meters: meters)
            return snapshot
        }
        func meter(_ id: String, _ title: String, _ left: Double, _ hours: Double) -> Meter {
            Meter(id: id, title: title, remaining: left, resetsAt: Self.now.addingTimeInterval(hours * 3600), isHeadline: true)
        }
        let short = meter("5h", "5 год", 0.1, 3), both = snapshot(short, meter("7d", "Тиждень", 0.7, 90))
        var arrangement = Arrangement()
        #expect(both.barValues(.claude, of: arrangement, at: Self.now) == [.limit(0.7)])
        #expect(snapshot(short).barValues(.claude, of: arrangement, at: Self.now) == [.limit(0.1)])
        // The week has started over and nobody has asked since: a dash, not the number of the short one.
        #expect(snapshot(short, meter("7d", "Тиждень", 0.7, 1)).barValues(.claude, of: arrangement, at: Self.now.addingTimeInterval(2 * 3600)) == [.limit(nil)])
        arrangement.setBarChoice(.claude, BarChoice(lowest: true))
        #expect(both.barValues(.claude, of: arrangement, at: Self.now) == [.limit(0.1)])
    }

    @Test("A style of another block is refused")
    func foreignStyle() {
        var arrangement = Arrangement()
        arrangement.setStyle(.credits, .rings)
        #expect(arrangement[.credits].style == .list)
        arrangement.setStyle(.credits, .total)
        #expect(arrangement[.credits].style == .total)
        #expect(Arrangement.Item(.studios, style: .card).style == .list)
    }

    @Test func savedAndReadBack() throws {
        var arrangement = Arrangement()
        arrangement.setStyle(.subscriptions, .rings)
        arrangement.setShown(.studios, false)
        arrangement.move(.credits, to: .subscriptions)
        arrangement.move(.grok, to: .codex)
        arrangement.setBarChoice(.claude, BarChoice(limits: ["7d", "5h"], reset: true))
        arrangement.setBarChoice(.antigravity, BarChoice(lowest: true))
        arrangement.setOn(.miniMax, false)
        arrangement.setInBar(.grok, false)
        arrangement.barStyle = .levels
        arrangement.showsTime = false
        arrangement.showsForecast = false
        #expect(try JSONDecoder().decode(Arrangement.self, from: JSONEncoder().encode(arrangement)) == arrangement)
    }

    @Test("What another version of the app has saved loses only what this one does not know")
    func otherVersions() throws {
        func read(_ text: String) throws -> Arrangement { try JSONDecoder().decode(Arrangement.self, from: Data(text.utf8)) }
        let newer = try read("""
        {"items":[{"block":"weather","isShown":true,"style":"sun"},{"block":"credits","isShown":false,"style":"globe"},
         {"block":"attention"},{"block":"credits","isShown":true}],"barStyle":"hologram","off":["grok","someoneNew"],"offInBar":7}
        """)
        let blocks: [String] = newer.items.map(\.block.rawValue).sorted()
        #expect(blocks == ["attention", "credits", "spending", "studios", "subscriptions"])
        #expect(!newer[.credits].isShown && newer[.credits].style == .list)
        // The tick is there until it is switched off.
        #expect(newer.showsTime && newer.showsForecast)
        #expect(newer.barStyle == .oneRow && newer.off == [.grok, .copilot, .cursor] && newer.offInBar.isEmpty)
        let odd = try read(#"{"order":["miniMax","someoneNew","grok"],"barChoices":{"claude":{"limits":["7d"],"colour":"red"},"someoneNew":{},"codex":{"reset":true}}}"#)
        #expect(odd.barChoice(.claude) == BarChoice(limits: ["7d"]) && odd.barChoice(.codex) == BarChoice(reset: true) && odd.barChoices.count == 2)
        #expect(odd.order.count == ServiceID.allCases.count)
        #expect(try read(#"{"order":1,"barChoices":[]}"#) == Arrangement())
        #expect(try read("{}") == Arrangement())
        #expect(try read(#"{"items":"broken"}"#) == Arrangement())
    }

    @Test("The total counts only the services that are switched on")
    func total() {
        let now = Self.now
        var snapshot = Snapshot()
        for (service, amount) in [(ServiceID.claudeAPI, 10.0), (.openAI, 5), (.openRouter, 2)] {
            snapshot[service].reading = Reading(takenAt: now, balances: [Balance(id: "a", amount: amount, unit: .money("USD"))])
        }
        var arrangement = Arrangement()
        #expect(snapshot.dollars(at: now, in: arrangement.watched) == 17)
        arrangement.setOn(.openAI, false)
        #expect(snapshot.dollars(at: now, in: arrangement.watched) == 12)
    }
}

@Suite struct NewcomerTests {
    @Test func theFirstLaunchShowsOnlyWhatIsThere() {
        let first = Arrangement.first(with: [.codex, .grok])
        #expect(first.watched == [.codex, .grok])
        #expect(first.counted == [.codex, .grok])
        #expect(Arrangement.first(with: []).watched.isEmpty)
    }

    private func read(_ text: String) throws -> Arrangement { try JSONDecoder().decode(Arrangement.self, from: Data(text.utf8)) }

    @Test func anUpdateSwitchesNothingOnOrOff() throws {
        let saved = try read(#"{"off":["grok"],"order":["codex","claude","antigravity","grok","claudeAPI","openAI","googleCloud","openRouter","elevenLabs","higgsfield","miniMax"]}"#)
        #expect(saved.off == [.grok, .copilot, .cursor])
        #expect(saved.services(.subscription).first == .codex)
        // Without an order, or with a spoiled one, all that was there before stays on.
        #expect(try read("{}").off == [.copilot, .cursor])
        #expect(try read(#"{"order":7}"#).off == [.copilot, .cursor])
    }

    @Test func switchedOnTheyStayOn() throws {
        var arrangement = try read("{}")
        arrangement.setOn(.copilot, true)
        let again = try JSONDecoder().decode(Arrangement.self, from: JSONEncoder().encode(arrangement))
        #expect(again.off == [.cursor])
    }

    @Test func spendingNeedsSomethingToCount() {
        let snapshot = Snapshot(), now = Date()
        #expect(!snapshot.blocks(of: Arrangement(), at: now).contains { $0.block == .spending })
        #expect(snapshot.blocks(of: Arrangement(), at: now, hasUsage: true).contains { $0.block == .spending })
    }
}
