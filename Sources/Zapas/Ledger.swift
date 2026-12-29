import SwiftUI
import ZapasCore

enum SpendingUnit: String, CaseIterable, Identifiable {
    case money, tokens

    var id: String { rawValue }
    var title: String { self == .money ? "$" : t("Токени", "Tokens") }

    func value(of spending: Spending) -> Double { self == .money ? spending.dollars : Double(spending.tokens.total) }
    func text(_ spending: Spending) -> String { self == .money ? Format.roughMoney(spending.dollars) : Format.tokens(spending.tokens.total) }
}

/// How many tokens went and what they would cost. Counts only after a yes: for that the logs of the tools have to be read.
@MainActor
final class Ledger: ObservableObject {
    /// Nil until the user has said yes or no.
    @Published private(set) var isAllowed: Bool?
    @Published private(set) var reports: [UsagePeriod: UsageReport] = [:]
    /// From 0 to 1 during the very first count. Later ones only add what is new, and nobody has to see them.
    @Published private(set) var progress: Double?
    /// Of the block on the panel. The window has its own.
    @Published var period: UsagePeriod { didSet { keep(period.rawValue, Self.periodKey); load(period) } }
    @Published var unit: SpendingUnit { didSet { keep(unit.rawValue, Self.unitKey) } }
    /// There is something to count on this Mac.
    @Published private(set) var hasLogs: Bool

    enum Viewer { case panel, window }
    /// Where the numbers are on the screen. To count them all again takes a while, and nobody looks into a closed panel.
    private var viewers: [Viewer] = []
    var isSeen: Bool { !viewers.isEmpty }
    /// The history window shows newer numbers while it is open, whether the block is on the panel or not.
    var isWindowOpen: Bool { viewers.contains(.window) }

    private static let allowedKey = "countsSpending", periodKey = "spendingPeriod", unitKey = "spendingUnit", askedKey = "pricesAskedAt"
    private let isDemo: Bool
    private let places: UsageHistory.Places
    private let history: UsageHistory
    private let saved: UserDefaults
    private var prices = PriceSource.load()
    private var services: [ServiceID] = []
    /// Those that the running or the last reading is about.
    private var readServices: [ServiceID] = []
    private var reading: Task<Void, Never>?
    private var readAt = Date.distantPast
    private var shownAt = Date.distantPast
    /// Nothing has been counted before.
    private var isFirst = false

    /// Other places and settings are for the tests.
    init(isDemo: Bool, places: UsageHistory.Places = .usual, history: UsageHistory = UsageHistory(), saved: UserDefaults = .standard) {
        (self.isDemo, self.places, self.history, self.saved) = (isDemo, places, history, saved)
        hasLogs = isDemo || !places.isEmpty
        // `--demo --spending ask`: the question is checked by screenshot too.
        let isAsking = CommandLine.arguments.contains("--spending")
        isAllowed = isDemo ? (isAsking ? nil : true) : saved.object(forKey: Self.allowedKey) as? Bool
        // With made-up numbers only what stands in the command line counts: `--demo -spendingPeriod month -spendingUnit tokens`.
        let given = saved.volatileDomain(forName: UserDefaults.argumentDomain)
        func choice(_ key: String) -> String? { isDemo ? given[key] as? String : saved.string(forKey: key) }
        period = choice(Self.periodKey).flatMap(UsagePeriod.init) ?? .week
        unit = choice(Self.unitKey).flatMap(SpendingUnit.init) ?? .money
        if isDemo { for period in UsagePeriod.allCases { reports[period] = .demo(period) } }
    }

    private func keep(_ value: Any, _ key: String) {
        if !isDemo { saved.set(value, forKey: key) }
    }

    // MARK: Yes and no

    func allow() {
        isAllowed = true
        if !isDemo, reports.isEmpty { progress = 0 }
        keep(true, Self.allowedKey)
        (readAt, readServices) = (.distantPast, [])
    }

    /// Takes the yes back and forgets everything that was counted.
    func forbid() {
        isAllowed = false
        keep(false, Self.allowedKey)
        guard !isDemo else { return }
        reading?.cancel()
        let last = reading
        reading = nil
        (progress, reports) = (nil, [:])
        Task {
            await last?.value
            if isAllowed != true { await history.forget() }
        }
    }

    // MARK: Counting

    func appeared(_ viewer: Viewer) { viewers.append(viewer) }

    func disappeared(_ viewer: Viewer) { viewers.lastIndex(of: viewer).map { _ = viewers.remove(at: $0) } }

    /// Reads what the tools have written meanwhile. What has not changed is not opened, so it may be asked for often.
    func update(_ services: [ServiceID], atMostEvery pause: TimeInterval = 60) {
        self.services = services
        // The first tool may have come after the launch.
        if !hasLogs, !places.isEmpty { hasLogs = true }
        guard !isDemo, isAllowed == true, hasLogs else { return }
        // What is known already, before anything new is read.
        if isSeen || services != readServices { Task { await show() } }
        guard reading == nil, services != readServices || Date().timeIntervalSince(readAt) >= pause else { return }
        (readAt, readServices) = (Date(), services)
        reading = Task(priority: .utility) { [weak self, history] in
            self?.isFirst = (try? await history.isEmpty) ?? false
            try? await history.read(services) { part in Task { @MainActor in self?.moved(to: part) } }
            guard !Task.isCancelled else { return }
            await self?.show()
            self?.finish()
        }
    }

    private func moved(to part: Double) {
        guard reading != nil else { return }
        guard isFirst else { return }
        // A small month is over before anybody could see it.
        if part < 1, Date().timeIntervalSince(readAt) > 1.5 { progress = part }
        guard Date().timeIntervalSince(shownAt) > 2 else { return }
        shownAt = Date()
        Task { await show() }
    }

    private func finish() {
        (reading, progress) = (nil, nil)
        // Something was switched on while the others were being read.
        if services != readServices { update(services) }
        guard reports.values.contains(where: { $0.total.unpriced > 0 }) else { return }
        let asked = saved.object(forKey: Self.askedKey) as? Date ?? .distantPast
        guard abs(asked.timeIntervalSinceNow) > 86_400 else { return }
        saved.set(Date(), forKey: Self.askedKey)
        Task {
            guard let newer = await PriceSource.ask() else { return }
            prices = newer
            await show()
        }
    }

    /// The window asks for the period it shows.
    func load(_ period: UsagePeriod) {
        guard !isDemo, isAllowed == true else { return }
        Task { await show([period]) }
    }

    /// First what is on the panel. Then, while somebody looks, all that can be switched to, so that nobody waits for it.
    private func show(_ periods: [UsagePeriod]? = nil) async {
        let others: [UsagePeriod] = isWindowOpen ? UsagePeriod.allCases : isSeen ? [.week, .month] : []
        for period in periods ?? [period] + others.filter({ $0 != period }) {
            let report = try? await history.report(period, of: services, prices: prices)
            if isAllowed == true, let report, reports[period] != report { reports[period] = report }
        }
    }
}

extension UsageReport {
    /// Made-up numbers: weekdays with more work than weekends.
    static func demo(_ period: UsagePeriod) -> UsageReport {
        let now = Date(), edges = period.edges(at: now), isDay = period == .day
        let parts: [(ServiceID, String, Double, Double)] = [
            (.claude, "claude-opus-5-6", 1, 0.62), (.claude, "claude-sonnet-5-6", 0.8, 0.8), (.codex, "gpt-6.3-astra", 0.5, 0.45),
            (.codex, "gpt-6.1-sol", 0.4, 0.7), (.antigravity, "gemini-4-neon", 0.55, 0.35), (.grok, "grok-4.7", 0.3, 0.2),
        ]
        var entries: [UsageEntry] = []
        for (index, start) in edges.dropLast().enumerated() {
            let clock = Calendar.current, hour = clock.component(.hour, from: start), isWeekend = clock.isDateInWeekend(start)
            for (number, (service, model, size, often)) in parts.enumerated() {
                // The same picture every time, and not a regular one.
                let chance = abs(sin(Double(index * 37 + number * 101 + 5))), work = isDay ? ((9...23).contains(hour) ? 0.12 : 0) : (isWeekend ? 0.35 : 1)
                guard chance < often + 0.25, work > 0, start < now else { continue }
                let scale = size * work * (0.35 + chance)
                let tokens = Tokens(input: Int(420_000 * scale), write: Int(1_900_000 * scale), read: Int(46_000_000 * scale), output: Int(330_000 * scale))
                // Many answers, so that none of them is a long one.
                for part in 0..<100 {
                    entries.append(UsageEntry(key: "\(index) \(number) \(part)", service: service, at: start.addingTimeInterval(1), model: model,
                                              tokens: Tokens(input: tokens.input / 100, write: tokens.write / 100, read: tokens.read / 100, output: tokens.output / 100)))
                }
            }
        }
        return UsageReport(period, entries: entries, prices: .bundled, at: now)
    }
}
