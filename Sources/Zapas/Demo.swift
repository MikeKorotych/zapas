import Foundation
import ZapasCore

extension Snapshot {
    /// Made-up numbers with every state the panel can be in: fresh, stale, running out, burning, burned, not connected.
    static var demo: Snapshot {
        let now = Date(), hour: TimeInterval = 3600, day = 24 * hour
        func week(_ left: Double, _ days: Double, _ title: String = t("Тиждень", "Week")) -> Meter {
            Meter(id: title, title: title, remaining: left, resetsAt: now.addingTimeInterval(days * day), isHeadline: true, length: Meter.week)
        }
        var snapshot = Snapshot()
        func put(_ service: ServiceID, _ reading: Reading, problem: String? = nil, needsSignIn: Bool = false) {
            snapshot[service].reading = reading
            snapshot[service].problem = problem
            snapshot[service].needsSignIn = needsSignIn
            snapshot[service].isConnected = true
        }
        put(.claude, Reading(takenAt: now, plan: "Ultra", meters: [
            Meter(id: "5h", title: t("5 год", "5 h"), remaining: 0.62, resetsAt: now.addingTimeInterval(2.4 * hour), isHeadline: true, length: 5 * hour), week(0.71, 4.3),
            Meter(id: "model", title: "Fable", remaining: 0.31, resetsAt: now.addingTimeInterval(4.3 * day), isHeadline: false, length: Meter.week),
        ]))
        snapshot.claudeResets.reading = Reading(takenAt: now, resetCards: [ResetCard(id: "f", expiresAt: now.addingTimeInterval(41 * day), model: "Fable")])
        snapshot.claudeResets.isConnected = true
        put(.codex, Reading(takenAt: now, plan: "Pro 100", meters: [week(0.08, 2.1)], balances: [Balance(id: "c", amount: 2400, unit: .credits, worth: 96)],
                            resetCards: [ResetCard(id: "1", expiresAt: now.addingTimeInterval(20 * day)), ResetCard(id: "2", expiresAt: now.addingTimeInterval(25 * day))]))
        put(.antigravity, Reading(takenAt: now.addingTimeInterval(-1.2 * hour), meters: [
            Meter(id: "g5", title: t("Gemini · 5 год", "Gemini · 5 h"), remaining: 0.9, resetsAt: now.addingTimeInterval(-0.2 * hour), isHeadline: true, length: 5 * hour), week(0.34, 3.2, t("Gemini · тиждень", "Gemini · week")),
            Meter(id: "3p", title: t("Claude і GPT · тиждень", "Claude and GPT · week"), remaining: 0.88, resetsAt: now.addingTimeInterval(2 * day), isHeadline: false, length: Meter.week),
        ]), problem: t("Немає інтернету", "No internet"))
        put(.grok, Reading(takenAt: now, plan: "SuperGrok", meters: [week(0.93, 0.7)], balances: [Balance(id: "p", amount: 0, unit: .money("USD"))]))
        put(.claudeAPI, Reading(takenAt: now, balances: [Balance(id: "a", amount: 150, unit: .money("USD"), grants: [Grant(amount: 120, expiresAt: now.addingTimeInterval(3 * day))])]))
        put(.openAI, Reading(takenAt: now, balances: [
            Balance(id: "o1", title: "Personal", amount: 80, unit: .money("USD"), grants: [Grant(amount: 80, expiresAt: now.addingTimeInterval(12 * day))]),
        ]))
        put(.openRouter, Reading(takenAt: now, balances: [Balance(id: "r", amount: 21.4, unit: .money("USD"))]))
        put(.elevenLabs, Reading(takenAt: now, plan: "Starter", meters: [
            Meter(id: "k", title: t("Кредити", "Credits"), remaining: 0.54, resetsAt: now.addingTimeInterval(16 * day), isHeadline: true, detail: t("54 000 з 100 000", "54,000 of 100,000"), length: 30 * day),
        ]))
        put(.miniMax, Reading(takenAt: now, balances: [Balance(id: "w", amount: 1520, unit: .credits, grants: [Grant(amount: 500, expiresAt: now.addingTimeInterval(40 * day))])]),
            problem: t("Потрібно увійти знову", "Sign in again"), needsSignIn: true)
        snapshot.manual = [
            ManualBalance(service: .openAI, title: t("Старий", "Old"), amount: 12, expiresAt: now.addingTimeInterval(-day), asOf: now.addingTimeInterval(-5 * day)),
            ManualBalance(service: .googleCloud, amount: 25, expiresAt: now.addingTimeInterval(300 * day), asOf: now.addingTimeInterval(-day)),
        ]
        return snapshot
    }
}
