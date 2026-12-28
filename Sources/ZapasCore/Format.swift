import Foundation

/// How numbers, money and time read on the screen.
public enum Format {
    private static var locale: Locale { Language.current.locale }
    private static let signs = ["USD": "$", "EUR": "€", "GBP": "£", "UAH": "₴"]

    /// "76 %", and never "0 %" while something is left.
    /// "1 скидання", "2 скидання", "5 скидань"
    public static func resets(_ count: Int) -> String {
        let isFew = (1...4).contains(count % 10) && !(11...14).contains(count % 100)
        return t("\(count) \(isFew ? "скидання" : "скидань")", "\(count) \(count == 1 ? "reset" : "resets")")
    }

    public static func percent(_ fraction: Double) -> String {
        percentDigits(fraction) + t(" %", "%")
    }

    /// The same without the sign, for the menu bar. A half goes down: the services round what is *used*, so 25,5 %
    /// used is 26 % on their screens and 74 % left here.
    public static func percentDigits(_ fraction: Double) -> String {
        let value = Int((fraction * 100 - 0.5 - 1e-6).rounded(.up))
        return value == 0 && fraction > 0 ? "<1" : String(value)
    }

    public static func count(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)).rounded(rule: .down).locale(locale))
    }

    /// "$12,50": the sign first, as in the services' own dashboards.
    public static func money(_ amount: Double, _ currency: String) -> String {
        let digits = abs(amount).formatted(.number.precision(.fractionLength(2)).locale(locale))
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
        if days >= 10 { return t("\(days) дн", "\(days) d") }
        if days > 0 { return hours > 0 ? t("\(days) дн \(hours) год", "\(days) d \(hours) h") : t("\(days) дн", "\(days) d") }
        if hours > 0 { return rest > 0 ? t("\(hours) год \(rest) хв", "\(hours) h \(rest) min") : t("\(hours) год", "\(hours) h") }
        return minutes > 0 ? t("\(minutes) хв", "\(minutes) min") : t("менше хвилини", "less than a minute")
    }

    /// "5 дн", "36 год", "12 хв": one number, for the menu bar.
    public static func brief(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if minutes >= 2 * 1440 { return t("\(minutes / 1440) дн", "\(minutes / 1440) d") }
        return minutes >= 60 ? t("\(minutes / 60) год", "\(minutes / 60) h") : t("\(max(1, minutes)) хв", "\(max(1, minutes)) min")
    }

    /// "$96", "1520": whole and without spaces, for the menu bar.
    public static func brief(_ balance: Balance) -> String {
        func whole(_ value: Double) -> String { String(Int(value.rounded(.down))) }
        if let worth = balance.worth { return "$" + whole(worth) }
        guard case .money(let currency) = balance.unit else { return whole(balance.amount) }
        return signs[currency].map { $0 + whole(balance.amount) } ?? "\(whole(balance.amount)) \(currency)"
    }

    /// "27 груд.", with the year only when it is another one and half a year away: at the end of December "9 січ." needs none.
    public static func day(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated)
        guard calendar.component(.year, from: date) != calendar.component(.year, from: now), abs(date.timeIntervalSince(now)) > 183 * 86_400 else { return date.formatted(style) }
        return "\(date.formatted(style))\(t("", ",")) \(calendar.component(.year, from: date))"
    }

    /// "о 10:59" today, "27 груд. о 10:59" on another day
    public static func moment(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        let clock = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let time = Language.current == .ukrainian ? clock.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits) : clock.hour().minute()
        return calendar.isDate(date, inSameDayAs: now) ? t("о \(date.formatted(time))", "at \(date.formatted(time))") : t("\(day(date, now: now, calendar: calendar)) о \(date.formatted(time))", "\(day(date, now: now, calendar: calendar)) at \(date.formatted(time))")
    }

    /// t("щойно", "just now"), "7 хв тому", "2 дн тому"
    public static func age(_ date: Date, now: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        return seconds < 60 ? t("щойно", "just now") : t("\(duration(seconds)) тому", "\(duration(seconds)) ago")
    }
}
