import Foundation

/// Every account the app watches. The order here is the order on the screen.
public enum ServiceID: String, Codable, CaseIterable, Sendable, Identifiable {
    case claude, codex, antigravity, grok, copilot, cursor
    case claudeAPI, openAI, googleCloud, openRouter
    case elevenLabs, higgsfield, miniMax

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .claude: "Claude"
        case .codex: "Codex"
        case .antigravity: "Antigravity"
        case .grok: "Grok"
        case .copilot: "Copilot"
        // Until December 2026 it was called Cursor.
        case .cursor: "Grok Build"
        case .claudeAPI: "Claude API"
        case .openAI: "OpenAI API"
        case .googleCloud: "Google Cloud"
        case .openRouter: "OpenRouter"
        case .elevenLabs: "ElevenLabs"
        case .higgsfield: "Higgsfield"
        case .miniMax: "MiniMax Design"
        }
    }

    /// The name where services are chosen: there "Grok" and "Grok Build" stand side by side and are easy to mix up.
    public var fullName: String { self == .cursor ? "\(name) (Cursor)" : name }

    public var group: ServiceGroup {
        switch self {
        case .claude, .codex, .antigravity, .grok, .copilot, .cursor: .subscription
        case .claudeAPI, .openAI, .googleCloud, .openRouter: .credits
        case .elevenLabs, .higgsfield, .miniMax: .studio
        }
    }

    public var connection: Connection {
        switch self {
        case .claude, .codex, .antigravity, .grok, .copilot, .higgsfield: .cli
        case .openRouter, .elevenLabs: .key
        case .cursor, .claudeAPI, .openAI, .googleCloud, .miniMax: .web
        }
    }

    /// Their numbers stand in the menu bar.
    public static let menuBar: [ServiceID] = allCases.filter { $0.group == .subscription }
}

public enum ServiceGroup: String, CaseIterable, Sendable {
    case subscription, credits, studio
}

/// How the app gets the numbers of a service.
public enum Connection: Sendable {
    /// The service's own command-line tool, already signed in. The app never sees its token.
    case cli
    /// An API key, kept in the Keychain.
    case key
    /// The service's own website, in a separate window with its own cookies.
    case web
}

/// One limit window. Always what is *left*, whatever the service reports.
public struct Meter: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    public var title: String
    /// 0...1
    public var remaining: Double
    public var resetsAt: Date?
    /// Whether running out of this one stops the whole service. Only these compete for the menu bar.
    public var isHeadline: Bool
    public var detail: String?
    /// How long the window lasts from one reset to the next. Optional: nil when nobody says, and in the readings saved before it was here.
    public var length: TimeInterval?

    public init(id: String, title: String, remaining: Double, resetsAt: Date? = nil, isHeadline: Bool, detail: String? = nil, length: TimeInterval? = nil) {
        self.id = id
        self.title = title
        // 1 − 0.85 is a little more than 0.15, and a limit of exactly 15 % would not count as low.
        self.remaining = (min(1, max(0, remaining)) * 10_000).rounded() / 10_000
        self.resetsAt = resetsAt
        self.isHeadline = isHeadline
        self.detail = detail
        self.length = length
    }

    /// The window has already started over, so the number describes the previous one.
    public func isOver(at now: Date) -> Bool {
        resetsAt.map { $0 <= now } ?? false
    }
}

public enum Unit: Codable, Equatable, Sendable {
    case money(String)
    case credits
}

/// A part of a balance with its own expiry.
public struct Grant: Codable, Equatable, Sendable {
    public var amount: Double
    public var expiresAt: Date?

    public init(amount: Double, expiresAt: Date?) {
        self.amount = amount
        self.expiresAt = expiresAt
    }
}

public struct Balance: Codable, Equatable, Sendable, Identifiable {
    public var id: String
    /// Which account it is, when the service has several.
    public var title: String?
    public var amount: Double
    public var unit: Unit
    /// What the credits are worth in dollars, when that is known.
    public var worth: Double?
    /// The parts that expire. Their sum may be less than `amount`: the rest has no term.
    public var grants: [Grant]
    /// When a part of this sum burned after it had been read. Set by `settled`, never saved.
    public var burnedAt: Date?

    public init(id: String, title: String? = nil, amount: Double, unit: Unit, worth: Double? = nil, grants: [Grant] = []) {
        self.id = id
        self.title = title
        self.amount = amount
        self.unit = unit
        self.worth = worth
        self.grants = grants
    }

    /// What burns first: everything that expires on the nearest day.
    public func nextExpiry(after now: Date) -> Grant? {
        let live = grants.filter { $0.amount > 0 && ($0.expiresAt ?? .distantPast) > now }
        guard let first = live.compactMap(\.expiresAt).min() else { return nil }
        let sameDay = live.filter { $0.expiresAt!.timeIntervalSince(first) < 86_400 }
        return Grant(amount: min(amount, sameDay.reduce(0) { $0 + $1.amount }), expiresAt: first)
    }

    /// How much of it burns before a certain day, on however many days.
    public func burning(after now: Date, before end: Date) -> Double {
        min(amount, grants.filter { grant in grant.expiresAt.map { $0 > now && $0 < end } ?? false }.reduce(0) { $0 + $1.amount })
    }

    /// What is left of it now. Only what burned after the reading is taken away: the service itself has already left
    /// out everything older.
    public func settled(readAt: Date, now: Date) -> Balance {
        let burned = grants.filter { grant in grant.expiresAt.map { $0 > readAt && $0 <= now } ?? false }
        guard amount > 0, !burned.isEmpty else { return self }
        var rest = self
        rest.amount = max(0, amount - burned.reduce(0) { $0 + $1.amount })
        rest.worth = worth.map { $0 * rest.amount / amount }
        rest.grants.removeAll(where: burned.contains)
        rest.burnedAt = burned.compactMap(\.expiresAt).max()
        return rest
    }
}

/// A saved up limit reset: used once, it makes the limits full again.
public struct ResetCard: Codable, Equatable, Sendable {
    /// Unknown when the service has told only how many there are.
    public var id: String?
    public var expiresAt: Date?
    /// The one model whose limit it resets. Nil when it resets the main limits.
    public var model: String?
    /// Nothing has been spent of what it resets, so using it now would waste it. Nil when the service does not say.
    public var isIdle: Bool?

    public init(id: String? = nil, expiresAt: Date? = nil, model: String? = nil, isIdle: Bool? = nil) {
        self.id = id
        self.expiresAt = expiresAt
        self.model = model
        self.isIdle = isIdle
    }
}

/// What a service said the last time it answered.
public struct Reading: Codable, Equatable, Sendable {
    public var takenAt: Date
    public var plan: String?
    public var meters: [Meter]
    public var balances: [Balance]
    /// Short facts that fit neither a meter nor a balance.
    public var notes: [String]
    /// The saved up limit resets. Optional: nil when the service has no such thing, and in the readings saved before it was here.
    public var resetCards: [ResetCard]?

    public init(takenAt: Date, plan: String? = nil, meters: [Meter] = [], balances: [Balance] = [], notes: [String] = [], resetCards: [ResetCard]? = nil) {
        self.takenAt = takenAt
        self.plan = plan
        self.meters = meters
        self.balances = balances
        self.notes = notes
        self.resetCards = resetCards
    }

    /// The nearest day a saved up reset burns.
    public func nextResetToBurn(after now: Date) -> Date? { resetCards(at: now).compactMap(\.expiresAt).first }

    /// The limit that a card resets.
    public func meter(for card: ResetCard, at now: Date) -> Meter? {
        guard let model = card.model else { return headline(at: now) }
        return meters.first { $0.title == model && !$0.isOver(at: now) }
    }

    /// Whether there is nothing to reset with this card now.
    public func isIdle(_ card: ResetCard, at now: Date) -> Bool {
        card.isIdle ?? meter(for: card, at: now).map { $0.remaining >= 0.995 } ?? false
    }

    /// The resets that can still be used, the one that burns first in front.
    public func resetCards(at now: Date) -> [ResetCard] {
        (resetCards ?? []).filter { $0.expiresAt.map { $0 > now } ?? true }
            .sorted { ($0.expiresAt ?? .distantFuture) < ($1.expiresAt ?? .distantFuture) }
    }

    /// The tightest window that can stop the whole service, or nothing when every such window has started over.
    public func headline(at now: Date) -> Meter? {
        meters.filter { $0.isHeadline && !$0.isOver(at: now) }.min { $0.remaining < $1.remaining }
    }

    /// The same without the windows of a few hours, unless the service has no others. One that has started over is still
    /// the answer: a number of another window in its place would be taken for the weekly one.
    public func longHeadline(at now: Date) -> Meter? {
        let long = meters.filter { $0.isHeadline && !$0.isShort }
        return long.filter { !$0.isOver(at: now) }.min { $0.remaining < $1.remaining } ?? long.first ?? headline(at: now)
    }
}

/// A balance typed in by hand: the fallback for accounts the app cannot read itself.
public struct ManualBalance: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID
    public var service: ServiceID
    public var title: String
    public var amount: Double
    public var currency: String
    public var expiresAt: Date?
    public var asOf: Date

    public init(id: UUID = UUID(), service: ServiceID, title: String = "", amount: Double, currency: String = "USD", expiresAt: Date? = nil, asOf: Date) {
        self.id = id
        self.service = service
        self.title = title
        self.amount = amount
        self.currency = currency
        self.expiresAt = expiresAt
        self.asOf = asOf
    }

    /// The studios count in credits, everyone else in money.
    public var unit: Unit { service.group == .studio ? .credits : .money(currency) }

    public var balance: Balance {
        Balance(id: id.uuidString, title: title.isEmpty ? nil : title, amount: amount, unit: unit,
                grants: expiresAt.map { [Grant(amount: amount, expiresAt: $0)] } ?? [])
    }
}

/// Why a service did not answer. The text is what the panel shows.
public enum SourceError: Error, Equatable, Sendable {
    /// No key or no sign-in yet: not a failure, the panel offers to connect.
    case notConnected
    case notInstalled(String)
    case signedOut(String)
    case rateLimited(until: Date?)
    case unreadable(String)
    case failed(String)

    public var message: String {
        switch self {
        case .notConnected: t("Не підключено", "Not connected")
        case .notInstalled(let tool): t("Не знайдено програму \(tool)", "\(tool) is not installed")
        case .signedOut(let hint): hint
        case .rateLimited: t("Сервіс просить зачекати", "The service asks to wait")
        case .unreadable(let what): t("Незнайома відповідь: \(what)", "Unknown answer: \(what)")
        case .failed(let why): why
        }
    }
}
