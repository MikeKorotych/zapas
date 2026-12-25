import Foundation
import ZapasCore

/// What is wrong with the numbers of a service.
struct Trouble {
    var text: String
    var help: String
    var needsSignIn = false
    /// Nothing is wrong yet: the first answer is on its way.
    var isWaiting = false
}

/// The words around the numbers. They are the same in every look of a block.
extension Store {
    func trouble(_ service: ServiceID) -> Trouble? {
        let record = snapshot[service]
        if record.needsSignIn, let problem = record.problem { return Trouble(text: problem, help: problem, needsSignIn: true) }
        guard let reading = record.reading else {
            return Trouble(text: record.problem ?? "Чекаю на відповідь…", help: record.problem ?? "", isWaiting: record.problem == nil)
        }
        guard isStale(service) else { return nil }
        return Trouble(text: "станом на \(Format.moment(reading.takenAt, now: now).replacingOccurrences(of: "о ", with: ""))",
                       help: record.problem ?? "Давно не оновлювалося")
    }

    // MARK: Limits

    func resetText(_ meter: Meter) -> String {
        guard let resetsAt = meter.resetsAt else { return "" }
        return meter.isOver(at: now) ? "оновився" : Format.duration(resetsAt.timeIntervalSince(now))
    }

    func resetHelp(_ meter: Meter) -> String {
        [meter.detail.map { "Лишилося \($0)" }, meter.resetsAt.map { "Оновиться \(Format.moment($0, now: now))" }].compactMap { $0 }.joined(separator: ". ")
    }

    // MARK: Sums

    var dollars: Double? { snapshot.dollars(at: now, in: arrangement.watched) }

    func isTyped(_ balance: Balance, of service: ServiceID) -> Bool { typed(balance, of: service) != nil }

    func burnsSoon(_ grant: Grant?) -> Bool {
        grant?.expiresAt.map { $0.timeIntervalSince(now) < Attention.burnsWithin } ?? false
    }

    /// "до 27 груд.", "згоріло 24 груд."
    func termText(_ balance: Balance) -> String {
        if let date = balance.nextExpiry(after: now)?.expiresAt { return "до \(Format.day(date, now: now))" }
        return balance.burnedAt.map { "згоріло \(Format.day($0, now: now))" } ?? ""
    }

    func balanceHelp(_ balance: Balance, of service: ServiceID) -> String {
        var lines: [String] = []
        if let expiry = balance.nextExpiry(after: now), let date = expiry.expiresAt, expiry.amount < balance.amount - 0.004 {
            let part = balance.unit == .credits ? "\(Format.count(expiry.amount)) кредитів" : Format.amount(Balance(id: "", amount: expiry.amount, unit: balance.unit))
            lines.append("З них \(part) згорить \(Format.day(date, now: now))")
        }
        if let burnedAt = balance.burnedAt { lines.append("\(balance.amount > 0 ? "Частина згоріла" : "Згоріло") \(Format.moment(burnedAt, now: now))") }
        if let typed = typed(balance, of: service) {
            lines.append("Внесено вручну \(Format.day(typed.asOf, now: now))")
        } else if let reading = snapshot[service].reading {
            lines.append("Оновлено \(Format.moment(reading.takenAt, now: now))")
        }
        if let problem = snapshot[service].problem { lines.append(problem) }
        return lines.joined(separator: "\n")
    }

    private func typed(_ balance: Balance, of service: ServiceID) -> ManualBalance? {
        snapshot.manual.first { $0.service == service && $0.id.uuidString == balance.id }
    }
}
