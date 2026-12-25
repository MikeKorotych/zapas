import Foundation

/// How numbers, money and time read on the screen.
public enum Format {
    static let ukrainian = Locale(identifier: "uk_UA")
    private static let signs = ["USD": "$", "EUR": "€", "GBP": "£", "UAH": "₴"]

    /// "76 %", and never "0 %" while something is left.
    public static func percent(_ fraction: Double) -> String {
        percentDigits(fraction) + " %"
    }

    /// The same without the sign, for the menu bar. A half goes down: the services round what is *used*, so 25,5 %
    /// used is 26 % on their screens and 74 % left here.
    public static func percentDigits(_ fraction: Double) -> String {
        let value = Int((fraction * 100 - 0.5 - 1e-6).rounded(.up))
        return value == 0 && fraction > 0 ? "<1" : String(value)
    }

    public static func count(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)).rounded(rule: .down).locale(ukrainian))
    }

    /// "$12,50": the sign first, as in the services' own dashboards.
    public static func money(_ amount: Double, _ currency: String) -> String {
        let digits = abs(amount).formatted(.number.precision(.fractionLength(2)).locale(ukrainian))
        let minus = amount < -0.004 ? "−" : ""
        return signs[currency].map { minus + $0 + digits } ?? "\(minus)\(digits) \(currency)"
    }

    public static func amount(_ balance: Balance) -> String {
        switch balance.unit {
        case .money(let currency): money(balance.amount, currency)
        case .credits: count(balance.amount)
        }
    }

    /// "5 дн 22 год", "4 год 7 хв", "47 хв"
    public static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        let days = minutes / 1440, hours = minutes % 1440 / 60, rest = minutes % 60
        if days >= 10 { return "\(days) дн" }
        if days > 0 { return hours > 0 ? "\(days) дн \(hours) год" : "\(days) дн" }
        if hours > 0 { return rest > 0 ? "\(hours) год \(rest) хв" : "\(hours) год" }
        return minutes > 0 ? "\(minutes) хв" : "менше хвилини"
    }

    /// "5 дн", "36 год", "12 хв": one number, for the menu bar.
    public static func brief(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if minutes >= 2 * 1440 { return "\(minutes / 1440) дн" }
        return minutes >= 60 ? "\(minutes / 60) год" : "\(max(1, minutes)) хв"
    }

    /// "$96", "1520": whole and without spaces, for the menu bar.
    public static func brief(_ balance: Balance) -> String {
        func whole(_ value: Double) -> String { String(Int(value.rounded(.down))) }
        if let worth = balance.worth { return "$" + whole(worth) }
        guard case .money(let currency) = balance.unit else { return whole(balance.amount) }
        return signs[currency].map { $0 + whole(balance.amount) } ?? "\(whole(balance.amount)) \(currency)"
    }

    /// "27 груд.", with the year only when it is not this one.
    public static func day(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let style = Date.FormatStyle(locale: ukrainian, calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated)
        guard calendar.component(.year, from: date) != calendar.component(.year, from: now) else { return date.formatted(style) }
        return "\(date.formatted(style)) \(calendar.component(.year, from: date))"
    }

    /// "о 10:59" today, "27 груд. о 10:59" on another day
    public static func moment(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let time = Date.FormatStyle(locale: ukrainian, calendar: calendar, timeZone: calendar.timeZone).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)
        return calendar.isDate(date, inSameDayAs: now) ? "о \(date.formatted(time))" : "\(day(date, now: now, calendar: calendar)) о \(date.formatted(time))"
    }

    /// "щойно", "7 хв тому", "2 дн тому"
    public static func age(_ date: Date, now: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        return seconds < 60 ? "щойно" : "\(duration(seconds)) тому"
    }
}
