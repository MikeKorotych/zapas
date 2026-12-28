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
}
