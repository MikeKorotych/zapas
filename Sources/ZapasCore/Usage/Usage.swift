import CryptoKit
import Foundation

/// The tokens of one answer of a model, or of many together.
public struct Tokens: Equatable, Sendable {
    /// New input, without what came from the cache or went into it.
    public var input = 0
    /// Written into the cache for five minutes, or for as long as the service has it.
    public var write = 0
    /// Written into the cache of Claude for an hour, at a higher price.
    public var writeLong = 0
    public var read = 0
    /// With the reasoning.
    public var output = 0

    public init(input: Int = 0, write: Int = 0, writeLong: Int = 0, read: Int = 0, output: Int = 0) {
        self.input = max(0, input)
        self.write = max(0, write)
        self.writeLong = max(0, writeLong)
        self.read = max(0, read)
        self.output = max(0, output)
    }

    /// The whole prompt: what long-context prices look at.
    public var prompt: Int { input + write + writeLong + read }
    public var total: Int { prompt + output }

    public static func += (sum: inout Tokens, one: Tokens) {
        sum.input += one.input
        sum.write += one.write
        sum.writeLong += one.writeLong
        sum.read += one.read
        sum.output += one.output
    }
}

/// One answer of a model, as a tool has written it down on this Mac. Only numbers: no prompts, no names of projects.
public struct UsageEntry: Equatable, Sendable {
    /// Made from the service's own id of the answer, so the same answer copied into another file is counted once.
    public var id: Int64
    public var service: ServiceID
    public var at: Date
    public var model: String
    public var tokens: Tokens
    /// The fast mode of Claude costs twice as much.
    public var isFast: Bool
    /// What the tool itself says it cost.
    public var cost: Double?

    public init(key: String, service: ServiceID, at: Date, model: String, tokens: Tokens, isFast: Bool = false, cost: Double? = nil) {
        id = Self.hash("\(service.rawValue) \(key)")
        self.service = service
        self.at = at
        self.model = model
        self.tokens = tokens
        self.isFast = isFast
        self.cost = cost
    }

    init(id: Int64, service: ServiceID, at: Date, model: String, tokens: Tokens, isFast: Bool, cost: Double?) {
        self.id = id
        self.service = service
        self.at = at
        self.model = model
        self.tokens = tokens
        self.isFast = isFast
        self.cost = cost
    }

    /// The same on every launch, unlike Swift's own.
    static func hash(_ text: String) -> Int64 {
        SHA256.hash(data: Data(text.utf8)).withUnsafeBytes { Int64(bitPattern: $0.loadUnaligned(as: UInt64.self)) }
    }
}

extension ServiceID {
    /// These write down on this Mac how many tokens went.
    public static let withUsage: [ServiceID] = [.claude, .codex, .antigravity, .grok]
}

public enum UsagePeriod: String, Codable, CaseIterable, Sendable, Identifiable {
    case day, week, month, quarter

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .day: t("24 год", "24 h")
        case .week: t("7 днів", "7 days")
        case .month: t("30 днів", "30 days")
        case .quarter: t("90 днів", "90 days")
        }
    }

    /// The starts of the columns, in the time of this Mac, and the end of the last one. Today is a part of the period.
    /// Counted by the calendar: a day with a changed clock is an hour shorter or longer.
    public func edges(at now: Date, calendar: Calendar = .current) -> [Date] {
        let (unit, count): (Calendar.Component, Int) = switch self {
        case .day: (.hour, 24)
        case .week: (.day, 7)
        case .month: (.day, 30)
        case .quarter: (.day, 90)
        }
        let last = calendar.dateInterval(of: unit, for: now)?.start ?? now
        return (0...count).compactMap { calendar.date(byAdding: unit, value: $0 - count + 1, to: last) }
    }
}

/// Some tokens and what they would cost at the prices of the API.
public struct Spending: Equatable, Sendable {
    public var tokens = Tokens()
    public var dollars = 0.0
    /// How much more the same tokens would cost without the cache.
    public var saved = 0.0
    public var answers = 0
    /// Tokens of models whose price nobody knows. They are not in `dollars`.
    public var unpriced = 0

    public init() {}

    public static func += (sum: inout Spending, one: Spending) {
        sum.tokens += one.tokens
        sum.dollars += one.dollars
        sum.saved += one.saved
        sum.answers += one.answers
        sum.unpriced += one.unpriced
    }

    public init(_ entry: UsageEntry, price: Price?) {
        tokens = entry.tokens
        answers = 1
        if let cost = entry.cost ?? price?.cost(of: tokens, isFast: entry.isFast) { dollars = cost } else { unpriced = tokens.total }
        saved = price?.saved(on: tokens, isFast: entry.isFast) ?? 0
    }
}

/// What a period looks like: in columns by time, by service and by model.
public struct UsageReport: Equatable, Sendable {
    public struct Column: Equatable, Sendable, Identifiable {
        public var start: Date
        public var end: Date
        public var services: [ServiceID: Spending] = [:]

        public var id: Date { start }
    }

    public struct Model: Equatable, Sendable, Identifiable {
        public var name: String
        public var spending: Spending

        public var id: String { name }
    }

    public var period: UsagePeriod
    public var columns: [Column]
    public var services: [ServiceID: Spending] = [:]
    /// The most expensive first.
    public var models: [ServiceID: [Model]] = [:]
    public var total = Spending()

    public var isEmpty: Bool { total.answers == 0 }

    /// An entry outside the period is left out.
    public init(_ period: UsagePeriod, entries: some Sequence<UsageEntry>, prices: Prices, at now: Date, calendar: Calendar = .current) {
        var sums = UsageSums(period, prices: prices, edges: period.edges(at: now, calendar: calendar))
        entries.forEach { sums.add($0) }
        self = sums.report
    }

    fileprivate init(_ period: UsagePeriod, columns: [Column]) { (self.period, self.columns) = (period, columns) }
}

/// A report in the making: many thousands of answers go through it one by one, and none of them stays in memory.
struct UsageSums {
    private let edges: [Date], prices: Prices
    private var sums: UsageReport
    private var byModel: [ServiceID: [String: Spending]] = [:]
    /// A handful of models among all the answers.
    private var models: [String: (name: String, price: Price?)] = [:]

    init(_ period: UsagePeriod, prices: Prices, edges: [Date]) {
        (self.edges, self.prices) = (edges, prices)
        sums = UsageReport(period, columns: zip(edges, edges.dropFirst()).map { UsageReport.Column(start: $0, end: $1) })
    }

    mutating func add(_ entry: UsageEntry) {
        // The first edge after the entry: it lies in the column before that.
        var low = 0, high = edges.count
        while low < high {
            let middle = (low + high) / 2
            if edges[middle] > entry.at { high = middle } else { low = middle + 1 }
        }
        guard low > 0, low < edges.count else { return }
        let model = models[entry.model] ?? (Prices.family(entry.model), prices[entry.model])
        models[entry.model] = model
        let spending = Spending(entry, price: model.price)
        sums.columns[low - 1].services[entry.service, default: Spending()] += spending
        sums.services[entry.service, default: Spending()] += spending
        byModel[entry.service, default: [:]][model.name, default: Spending()] += spending
        sums.total += spending
    }

    var report: UsageReport {
        var report = sums
        report.models = byModel.mapValues { models in
            models.map { UsageReport.Model(name: $0.key, spending: $0.value) }
                .sorted { ($0.spending.dollars, $0.spending.tokens.total, $1.name) > ($1.spending.dollars, $1.spending.tokens.total, $0.name) }
        }
        return report
    }
}
