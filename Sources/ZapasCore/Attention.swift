import Foundation

/// Something with a date worth knowing about before it comes: money that burns, a limit that is almost gone.
public struct Attention: Equatable, Identifiable, Sendable {
    public var service: ServiceID
    public var text: String
    public var deadline: Date

    public var id: String { service.rawValue + text }

    public static let burnsWithin: TimeInterval = 14 * 86_400
    static let lowLimit = 0.15

    /// The nearest date first.
    public static func items(_ readings: [ServiceID: Reading], now: Date, withForecast: Bool = true) -> [Attention] {
        ServiceID.allCases.flatMap { service -> [Attention] in
            guard let reading = readings[service] else { return [] }
            var items: [Attention] = []
            let tight = reading.headline(at: now), isLow = tight.map { $0.remaining <= lowLimit && $0.resetsAt != nil } ?? false
            // The limit that ends first of all, when it does not last until its reset.
            let ending = !withForecast ? nil : reading.meters.filter(\.isHeadline).compactMap { meter in meter.runsOutEarly(at: now).map { (meter: meter, end: $0) } }.min { $0.end < $1.end }
            if let ending, let resetsAt = ending.meter.resetsAt, !isLow || ending.meter.id == tight?.id {
                let end = Format.moment(ending.end, now: now), reset = Format.moment(resetsAt, now: now), left = Format.percent(ending.meter.remaining)
                items.append(Attention(service: service, text: isLow
                    ? t("лишилося \(left), закінчиться \(end), оновиться \(reset)", "\(left) left, runs out \(end), resets \(reset)")
                    : t("з таким темпом закінчиться \(end), оновиться \(reset)", "at this pace runs out \(end), resets \(reset)"), deadline: ending.end))
            } else if isLow, let tight, let resetsAt = tight.resetsAt {
                let left = tight.remaining > 0 ? t("лишилося \(Format.percent(tight.remaining))", "\(Format.percent(tight.remaining)) left") : t("ліміт вичерпано", "limit used up")
                items.append(Attention(service: service, text: t("\(left), скинеться \(Format.moment(resetsAt, now: now))", "\(left), resets \(Format.moment(resetsAt, now: now))"), deadline: resetsAt))
            }
            if let date = reading.nextResetToBurn(after: now), date.timeIntervalSince(now) <= burnsWithin {
                items.append(Attention(service: service, text: t("скидання ліміту згорить \(when(date, now))", "a saved limit reset expires \(when(date, now))"), deadline: date))
            }
            for balance in reading.balances {
                guard let burning = balance.nextExpiry(after: now), let date = burning.expiresAt,
                      date.timeIntervalSince(now) <= burnsWithin, burning.amount >= 1 else { continue }
                let sum = switch balance.unit {
                case .money(let currency): Format.money(burning.amount, currency)
                case .credits: t("\(Format.count(burning.amount)) кредитів", "\(Format.count(burning.amount)) credits")
                }
                let whose = balance.title.map { " (\($0))" } ?? ""
                items.append(Attention(service: service, text: t("\(sum)\(whose) згорить \(when(date, now))", "\(sum)\(whose) expires \(when(date, now))"), deadline: date))
            }
            return items
        }
        .sorted { $0.deadline < $1.deadline }
    }

    /// In the last days the hour matters: «27 грудня» may well mean two in the morning.
    private static func when(_ date: Date, _ now: Date) -> String {
        let left = date.timeIntervalSince(now)
        return t("\(left < 3 * 86_400 ? Format.moment(date, now: now) : Format.day(date, now: now)), за \(Format.duration(left))", "\(left < 3 * 86_400 ? Format.moment(date, now: now) : Format.day(date, now: now)), in \(Format.duration(left))")
    }
}
