import Foundation

/// Whether a limit is being spent faster than time passes.
extension Meter {
    public static let hour: TimeInterval = 3600, week: TimeInterval = 7 * 86_400

    /// How much of the window is still ahead, 0...1. A limit spent evenly would have just as much left.
    public func timeLeft(at now: Date) -> Double? {
        guard let length, length > 0, let resetsAt, resetsAt > now else { return nil }
        return min(1, resetsAt.timeIntervalSince(now) / length)
    }

    public enum Forecast: Equatable, Sendable {
        /// At the present rate it is used up at this moment, before the reset.
        case runsOut(Date)
        case lasts
    }

    /// What comes of the present rate. Nil at the very start of a window, where one long request would look like a disaster.
    public func forecast(at now: Date) -> Forecast? {
        guard let length, let resetsAt, let ahead = timeLeft(at: now), remaining > 0 else { return nil }
        let passed = (1 - ahead) * length, spent = 1 - remaining
        guard passed >= length * 0.05 else { return nil }
        guard spent > 0 else { return .lasts }
        let end = now.addingTimeInterval(remaining * passed / spent)
        return end < resetsAt ? .runsOut(end) : .lasts
    }

    /// The forecast that is worth a warning: enough of the window has passed to trust the pace, and the limit ends well before
    /// the reset. To the hour, or to ten minutes on the last day: nobody knows it better. Always up, or it could be in the past.
    public func runsOutEarly(at now: Date) -> Date? {
        guard let length, let resetsAt, let ahead = timeLeft(at: now), 1 - ahead >= 0.1, 1 - remaining >= 0.1,
              case .runsOut(let end) = forecast(at: now), resetsAt.timeIntervalSince(end) >= length * 0.05 else { return nil }
        let step: TimeInterval = end.timeIntervalSince(now) > 86_400 ? 3600 : 600
        return Date(timeIntervalSinceReferenceDate: (end.timeIntervalSinceReferenceDate / step).rounded(.up) * step)
    }
}
