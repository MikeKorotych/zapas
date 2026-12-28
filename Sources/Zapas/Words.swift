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
            return Trouble(text: record.problem ?? t("Чекаю на відповідь…", "Waiting for an answer…"), help: record.problem ?? "", isWaiting: record.problem == nil)
        }
        guard isStale(service) else { return nil }
        return Trouble(text: t("станом на \(Format.moment(reading.takenAt, now: now).replacingOccurrences(of: "о ", with: ""))", "as of \(Format.moment(reading.takenAt, now: now).replacingOccurrences(of: "at ", with: ""))"),
                       help: record.problem ?? t("Давно не оновлювалося", "Not updated for long"))
    }

    // MARK: Limits

    func resetText(_ meter: Meter) -> String {
        guard let resetsAt = meter.resetsAt else { return "" }
        return meter.isOver(at: now) ? t("оновився", "reset") : Format.duration(resetsAt.timeIntervalSince(now))
    }

    func resetHelp(_ meter: Meter) -> String {
        [meter.detail.map { t("Лишилося \($0)", "\($0) left") }, meter.resetsAt.map { t("Оновиться \(Format.moment($0, now: now))", "Resets \(Format.moment($0, now: now))") }, tempo(meter)].compactMap { $0 }.joined(separator: ". ")
    }

    /// Where the tick stands. Nil when it is switched off.
    func timeLeft(_ meter: Meter) -> Double? { arrangement.showsTime ? meter.timeLeft(at: now) : nil }

    /// The same with an explanation of the tick on the bar.
    func meterHelp(_ meter: Meter) -> String {
        guard let left = timeLeft(meter) else { return resetHelp(meter) }
        return resetHelp(meter) + "\n" + t("Риска: до оновлення лишилося \(Format.percent(left)) часу", "The tick: \(Format.percent(left)) of the time is left until the reset")
    }

    private func tempo(_ meter: Meter) -> String? {
        switch meter.forecast(at: now) {
        case .runsOut(let date): t("З таким темпом закінчиться \(Format.moment(date, now: now))", "At this pace it runs out \(Format.moment(date, now: now))")
        case .lasts: t("З таким темпом вистачить до оновлення", "At this pace it lasts until the reset")
        case nil: nil
        }
    }

    // MARK: Sums

    var dollars: Double? { snapshot.dollars(at: now, in: arrangement.watched) }

    func isTyped(_ balance: Balance, of service: ServiceID) -> Bool { typed(balance, of: service) != nil }

    func burnsSoon(_ grant: Grant?) -> Bool {
        grant?.expiresAt.map { $0.timeIntervalSince(now) < Attention.burnsWithin } ?? false
    }

    /// "до 27 груд.", "згоріло 24 груд."
    func termText(_ balance: Balance) -> String {
        if let date = balance.nextExpiry(after: now)?.expiresAt { return t("до \(Format.day(date, now: now))", "until \(Format.day(date, now: now))") }
        return balance.burnedAt.map { t("згоріло \(Format.day($0, now: now))", "expired \(Format.day($0, now: now))") } ?? ""
    }

    func balanceHelp(_ balance: Balance, of service: ServiceID) -> String {
        var lines: [String] = []
        if let expiry = balance.nextExpiry(after: now), let date = expiry.expiresAt, expiry.amount < balance.amount - 0.004 {
            let part = balance.unit == .credits ? t("\(Format.count(expiry.amount)) кредитів", "\(Format.count(expiry.amount)) credits") : Format.amount(Balance(id: "", amount: expiry.amount, unit: balance.unit))
            lines.append(t("З них \(part) згорить \(Format.day(date, now: now))", "\(part) of it expires \(Format.day(date, now: now))"))
        }
        if let burnedAt = balance.burnedAt { lines.append(t("\(balance.amount > 0 ? "Частина згоріла" : "Згоріло") \(Format.moment(burnedAt, now: now))", "\(balance.amount > 0 ? "A part expired" : "Expired") \(Format.moment(burnedAt, now: now))")) }
        if let typed = typed(balance, of: service) {
            lines.append(t("Внесено вручну \(Format.day(typed.asOf, now: now))", "Typed in by hand on \(Format.day(typed.asOf, now: now))"))
        } else if let reading = snapshot[service].reading {
            lines.append(t("Оновлено \(Format.moment(reading.takenAt, now: now))", "Updated \(Format.moment(reading.takenAt, now: now))"))
        }
        if let problem = snapshot[service].problem { lines.append(problem) }
        return lines.joined(separator: "\n")
    }

    private func typed(_ balance: Balance, of service: ServiceID) -> ManualBalance? {
        snapshot.manual.first { $0.service == service && $0.id.uuidString == balance.id }
    }
}
