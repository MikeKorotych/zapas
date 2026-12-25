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
    public static func items(_ readings: [ServiceID: Reading], now: Date) -> [Attention] {
        ServiceID.allCases.flatMap { service -> [Attention] in
            guard let reading = readings[service] else { return [] }
            var items: [Attention] = []
            if let tight = reading.headline(at: now), tight.remaining <= lowLimit, let resetsAt = tight.resetsAt {
                let left = tight.remaining > 0 ? "лишилося \(Format.percent(tight.remaining))" : "ліміт вичерпано"
                items.append(Attention(service: service, text: "\(left), скинеться \(Format.moment(resetsAt, now: now))", deadline: resetsAt))
            }
            if let date = reading.nextResetToBurn(after: now), date.timeIntervalSince(now) <= burnsWithin {
                items.append(Attention(service: service, text: "скидання ліміту згорить \(when(date, now))", deadline: date))
            }
            for balance in reading.balances {
                guard let burning = balance.nextExpiry(after: now), let date = burning.expiresAt,
                      date.timeIntervalSince(now) <= burnsWithin, burning.amount >= 1 else { continue }
                let sum = switch balance.unit {
                case .money(let currency): Format.money(burning.amount, currency)
                case .credits: "\(Format.count(burning.amount)) кредитів"
                }
                let whose = balance.title.map { " (\($0))" } ?? ""
                items.append(Attention(service: service, text: "\(sum)\(whose) згорить \(when(date, now))", deadline: date))
            }
            return items
        }
        .sorted { $0.deadline < $1.deadline }
    }

    /// In the last days the hour matters: «27 грудня» may well mean two in the morning.
    private static func when(_ date: Date, _ now: Date) -> String {
        let left = date.timeIntervalSince(now)
        return "\(left < 3 * 86_400 ? Format.moment(date, now: now) : Format.day(date, now: now)), за \(Format.duration(left))"
    }
}
