import Foundation

public enum Trigger: Sendable {
    /// The clock, waking from sleep, the network coming back.
    case background
    /// The user opened the panel.
    case opened
    /// The user pressed «Оновити».
    case byHand
}

/// How often to ask when nobody is looking. Every question to a subscription starts its command-line tool.
public enum RefreshRate: String, Codable, CaseIterable, Sendable, Identifiable {
    case usual, seldom, onlyOpened

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .usual: t("Звичайно, раз на 5–15 хв", "Usual, every 5–15 min")
        case .seldom: t("Рідше, раз на 15–45 хв", "Less often, every 15–45 min")
        case .onlyOpened: t("Лише коли відкрито панель", "Only when the panel is open")
        }
    }

    /// The pace of a service with this rate. Opening the panel and the button work as always.
    public func pace(_ usual: Pace) -> Pace {
        var pace = usual
        if self == .seldom { pace.background *= 3 }
        return pace
    }
}

/// How long the last answer counts as fresh, for each reason to ask.
public struct Pace: Sendable {
    public var background: TimeInterval
    public var opened: TimeInterval
    /// Never more often than this, however much the button is pressed.
    public var byHand: TimeInterval
}

extension ServiceID {
    public var pace: Pace {
        switch self {
        // Anthropic answers frequent questions with a long refusal, and Claude Code itself asks the same endpoint.
        case .claude: Pace(background: 15 * 60, opened: 5 * 60, byHand: 3 * 60)
        case .codex: Pace(background: 5 * 60, opened: 2 * 60, byHand: 20)
        case .antigravity, .grok: Pace(background: 10 * 60, opened: 2 * 60, byHand: 20)
        case .copilot, .openRouter, .elevenLabs, .higgsfield: Pace(background: 15 * 60, opened: 2 * 60, byHand: 20)
        // A whole web page is loaded for each of these, and the balances change slowly.
        case .cursor, .claudeAPI, .openAI, .googleCloud, .miniMax: Pace(background: 60 * 60, opened: 20 * 60, byHand: 60)
        }
    }
}

/// What is remembered about asking a service. Kept on disk, so a restart does not start the count again.
public struct Attempts: Codable, Equatable, Sendable {
    public var last: Date?
    public var failures = 0
    /// The service asked not to come back before this.
    public var notBefore: Date?

    public init(last: Date? = nil, failures: Int = 0, notBefore: Date? = nil) {
        self.last = last
        self.failures = failures
        self.notBefore = notBefore
    }

    public func isDue(at now: Date, pace: Pace, trigger: Trigger) -> Bool {
        if let notBefore, notBefore > now { return false }
        // A last attempt in the future means the clock was moved back.
        guard let last, last <= now else { return true }
        let passed = now.timeIntervalSince(last)
        switch trigger {
        case .background: return passed >= (failures > 0 ? Self.pause(after: failures) : pace.background)
        case .opened: return passed >= pace.opened
        case .byHand: return passed >= pace.byHand
        }
    }

    public mutating func succeeded(at now: Date) {
        self = Attempts(last: now)
    }

    public mutating func failed(at now: Date, notBefore: Date? = nil) {
        last = now
        failures += 1
        self.notBefore = notBefore
    }

    /// 5, 10, 20, 40 minutes, then an hour.
    static func pause(after failures: Int) -> TimeInterval {
        min(3600, 300 * pow(2, Double(min(failures, 10) - 1)))
    }
}
