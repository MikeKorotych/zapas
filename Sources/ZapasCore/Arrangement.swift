import Foundation

/// A part of the panel that can be moved, switched off or drawn in another way.
public enum Block: String, Codable, CaseIterable, Sendable, Identifiable {
    case attention, subscriptions, spending, credits, studios

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .attention: t("Увага", "Attention")
        case .subscriptions: t("Підписки", "Subscriptions")
        case .spending: t("Витрати", "Spending")
        case .credits: t("Кредити API", "API credits")
        case .studios: t("Студії", "Studios")
        }
    }

    /// The first one is the usual look.
    public var styles: [BlockStyle] {
        switch self {
        case .attention: [.card, .line]
        case .subscriptions: [.bars, .rings, .rows]
        case .spending: [.columns, .sum]
        case .credits: [.list, .total]
        case .studios: [.list, .tiles]
        }
    }

    public var group: ServiceGroup? {
        switch self {
        case .attention, .spending: nil
        case .subscriptions: .subscription
        case .credits: .credits
        case .studios: .studio
        }
    }
}

public enum BlockStyle: String, Codable, Sendable, Identifiable {
    /// Every warning, or only the nearest one.
    case card, line
    /// Every limit window, one ring for each service, or one line for each service.
    case bars, rings, rows
    case list
    /// One sum with a bar instead of a line for each account.
    case total
    /// The services side by side.
    case tiles
    /// The spending day by day, or only what it comes to.
    case columns, sum

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .card: t("Усі", "All")
        case .line: t("Найближче", "The nearest")
        case .bars: t("Усі ліміти", "All limits")
        case .rings: t("Кільця", "Rings")
        case .rows: t("Рядки", "Rows")
        case .list: t("Список", "List")
        case .total: t("Підсумок", "Total")
        case .tiles: t("Поруч", "Side by side")
        case .columns: t("Графік", "Chart")
        case .sum: t("Лише сума", "Only the sum")
        }
    }
}

/// How the numbers stand in the menu bar.
public enum BarStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case oneRow, twoRows, tightest, levels

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .twoRows: t("Числа у два рядки", "Numbers in two rows")
        case .oneRow: t("Числа в один рядок", "Numbers in one row")
        case .tightest: t("Лише найменше число", "Only the lowest number")
        case .levels: t("Рівні без чисел", "Levels without numbers")
        }
    }
}

/// What stands next to the icon of a service in the menu bar.
public struct BarChoice: Codable, Equatable, Sendable {
    /// Ids of limit windows. None means the weekly one: the limit of a few hours comes back by itself the same day.
    public var limits: Set<String> = []
    /// The tightest of those that can stop the whole service, whichever it is now, instead of `limits`.
    public var lowest = false
    /// How long until the shown limit starts over.
    public var reset = false
    /// The wallet of the subscription itself.
    public var credits = false

    public init(limits: Set<String> = [], lowest: Bool = false, reset: Bool = false, credits: Bool = false) {
        self.limits = limits
        self.lowest = lowest
        self.reset = reset
        self.credits = credits
    }
}

/// What the user wants to see and in what form.
///
/// Two ways to hide something, and they differ. A *service* that is switched off is gone everywhere: it is not asked,
/// not counted, not warned about. A *block* that is switched off is only not drawn: its services are still watched, so
/// money that is about to burn is still reported and the menu bar still has its numbers.
public struct Arrangement: Equatable, Sendable {
    public struct Item: Codable, Equatable, Sendable, Identifiable {
        public var block: Block
        public var isShown: Bool
        public var style: BlockStyle

        public var id: String { block.rawValue }

        public init(_ block: Block, isShown: Bool = true, style: BlockStyle? = nil) {
            self.block = block
            self.isShown = isShown
            self.style = style.flatMap { block.styles.contains($0) ? $0 : nil } ?? block.styles[0]
        }
    }

    /// Always every block exactly once, in the order of the panel.
    public private(set) var items: [Item]
    public var barStyle: BarStyle
    /// The tick on the bars and rings: how much time is left until the reset.
    public var showsTime: Bool
    /// When a limit runs out at this pace, among the warnings.
    public var showsForecast: Bool
    /// Those that came later than the first saved arrangements. Nobody has asked for them, so after an update they wait switched off.
    public static let newcomers: Set<ServiceID> = [.copilot, .cursor]
    /// Services that are switched off.
    public private(set) var off: Set<ServiceID>
    /// Services that are watched but not wanted in the menu bar.
    public private(set) var offInBar: Set<ServiceID>
    /// Every service exactly once. Only the order inside a group is ever seen.
    public private(set) var order: [ServiceID]
    /// Services that show something else than the usual in the menu bar.
    public private(set) var barChoices: [ServiceID: BarChoice]

    public init(items: [Item] = [], barStyle: BarStyle = .oneRow, off: Set<ServiceID> = Arrangement.newcomers, offInBar: Set<ServiceID> = [],
                order: [ServiceID] = [], barChoices: [ServiceID: BarChoice] = [:], showsTime: Bool = true, showsForecast: Bool = true) {
        var known: [Item] = []
        for item in items where !known.contains(where: { $0.block == item.block }) { known.append(item) }
        // A block that a saved arrangement has never heard of goes to its usual place among the others.
        for (index, block) in Block.allCases.enumerated() where !known.contains(where: { $0.block == block }) {
            known.insert(Item(block), at: min(index, known.count))
        }
        self.items = known
        self.barStyle = barStyle
        self.showsTime = showsTime
        self.showsForecast = showsForecast
        self.off = off
        self.offInBar = offInBar
        var places: [ServiceID] = []
        for service in order where !places.contains(service) { places.append(service) }
        for (index, service) in ServiceID.allCases.enumerated() where !places.contains(service) { places.insert(service, at: min(index, places.count)) }
        self.order = places
        self.barChoices = barChoices.filter { $0.value != BarChoice() }
    }

    /// For the very first launch: only what is there, so that the panel does not open with a dozen empty rows.
    public static func first(with found: [ServiceID]) -> Arrangement { Arrangement(off: Set(ServiceID.allCases).subtracting(found)) }

    // MARK: What it means

    public func isOn(_ service: ServiceID) -> Bool { !off.contains(service) }

    /// All of a group in the user's order, whether they are switched on or not.
    public func services(_ group: ServiceGroup) -> [ServiceID] { order.filter { $0.group == group } }

    /// Everything that is asked, counted and warned about.
    public var watched: [ServiceID] { order.filter(isOn) }

    public func watched(_ group: ServiceGroup) -> [ServiceID] { watched.filter { $0.group == group } }

    /// The services whose tokens are counted.
    public var counted: [ServiceID] { watched.filter(ServiceID.withUsage.contains) }

    public var inBar: [ServiceID] { watched(.subscription).filter { !offInBar.contains($0) } }

    public func barChoice(_ service: ServiceID) -> BarChoice { barChoices[service] ?? BarChoice() }

    public subscript(block: Block) -> Item { items.first { $0.block == block }! }

    /// Whether the panel looks the way it does at first.
    public var isPanelUntouched: Bool { items == Arrangement().items && showsTime && showsForecast }

    // MARK: Changing

    public mutating func resetPanel() { (items, showsTime, showsForecast) = (Arrangement().items, true, true) }

    public mutating func setShown(_ block: Block, _ isShown: Bool) { change(block) { $0.isShown = isShown } }

    public mutating func setStyle(_ block: Block, _ style: BlockStyle) {
        guard block.styles.contains(style) else { return }
        change(block) { $0.style = style }
    }

    /// Puts a block in the place of another one. Those between them step aside.
    public mutating func move(_ block: Block, to other: Block) {
        let from = items.firstIndex { $0.block == block }!, place = items.firstIndex { $0.block == other }!
        items.insert(items.remove(at: from), at: place)
    }

    public mutating func setOn(_ service: ServiceID, _ isOn: Bool) {
        if isOn { off.remove(service) } else { off.insert(service) }
    }

    public mutating func setInBar(_ service: ServiceID, _ isInBar: Bool) {
        if isInBar { offInBar.remove(service) } else { offInBar.insert(service) }
    }

    public mutating func setBarChoice(_ service: ServiceID, _ choice: BarChoice) {
        barChoices[service] = choice == BarChoice() ? nil : choice
    }

    /// Puts a service in the place of another one, whether those between them are switched on or not.
    public mutating func move(_ service: ServiceID, to other: ServiceID) {
        let from = order.firstIndex(of: service)!, place = order.firstIndex(of: other)!
        order.insert(order.remove(at: from), at: place)
    }

    private mutating func change(_ block: Block, _ edit: (inout Item) -> Void) {
        edit(&items[items.firstIndex { $0.block == block }!])
    }
}

/// Saved by name. A name from another version of the app is skipped on its own and does not take the rest with it.
extension Arrangement: Codable {
    private enum Key: String, CodingKey { case items, barStyle, off, offInBar, order, barChoices, showsTime, showsForecast }

    private struct Loose: Decodable { var block: String?, isShown: Bool?, style: String? }
    private struct LooseChoice: Decodable { var limits: Set<String>?, lowest: Bool?, reset: Bool?, credits: Bool? }

    public init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: Key.self)
        let loose = (try? saved.decode([Loose].self, forKey: .items)) ?? []
        func services(_ key: Key) -> [ServiceID] { ((try? saved.decode([String].self, forKey: key)) ?? []).compactMap(ServiceID.init) }
        let choices = (try? saved.decode([String: LooseChoice].self, forKey: .barChoices)) ?? [:]
        self.init(
            items: loose.compactMap { item in
                item.block.flatMap(Block.init).map { Item($0, isShown: item.isShown ?? true, style: item.style.flatMap(BlockStyle.init)) }
            },
            barStyle: (try? saved.decode(String.self, forKey: .barStyle)).flatMap(BarStyle.init) ?? .oneRow,
            // The order has every service that the saving version knew.
            off: Set(services(.off)).union(Self.newcomers.subtracting(services(.order))), offInBar: Set(services(.offInBar)), order: services(.order),
            barChoices: choices.reduce(into: [:]) { known, saved in
                guard let service = ServiceID(rawValue: saved.key) else { return }
                known[service] = BarChoice(limits: saved.value.limits ?? [], lowest: saved.value.lowest ?? false, reset: saved.value.reset ?? false, credits: saved.value.credits ?? false)
            },
            showsTime: (try? saved.decode(Bool.self, forKey: .showsTime)) ?? true,
            showsForecast: (try? saved.decode(Bool.self, forKey: .showsForecast)) ?? true)
    }

    public func encode(to encoder: Encoder) throws {
        var saved = encoder.container(keyedBy: Key.self)
        try saved.encode(items, forKey: .items)
        try saved.encode(barStyle, forKey: .barStyle)
        try saved.encode(showsTime, forKey: .showsTime)
        try saved.encode(showsForecast, forKey: .showsForecast)
        try saved.encode(off.map(\.rawValue).sorted(), forKey: .off)
        try saved.encode(offInBar.map(\.rawValue).sorted(), forKey: .offInBar)
        try saved.encode(order.map(\.rawValue), forKey: .order)
        try saved.encode(Dictionary(uniqueKeysWithValues: barChoices.map { ($0.key.rawValue, $0.value) }), forKey: .barChoices)
    }
}

extension Snapshot {
    /// Whose numbers a block shows. Under the API credits there are also the wallets of the subscriptions themselves.
    public func services(in block: Block, of arrangement: Arrangement, at now: Date) -> [ServiceID] {
        let own = block.group.map(arrangement.watched) ?? []
        guard block == .credits else { return own }
        return own + arrangement.watched(.subscription).filter { !(reading($0, at: now)?.balances.isEmpty ?? true) }
    }

    /// Everything worth a warning, whether the block of that service is drawn or not.
    public func attention(of arrangement: Arrangement, at now: Date) -> [Attention] {
        Attention.items(Dictionary(uniqueKeysWithValues: arrangement.watched.compactMap { service in reading(service, at: now).map { (service, $0) } }), now: now, withForecast: arrangement.showsForecast)
    }

    /// The blocks to draw now. One without a single warning or service would be only a title. `hasUsage`: there is something
    /// to count the spending from.
    public func blocks(of arrangement: Arrangement, at now: Date, hasUsage: Bool = false) -> [Arrangement.Item] {
        arrangement.items.filter { item in
            guard item.isShown else { return false }
            return switch item.block {
            case .attention: !attention(of: arrangement, at: now).isEmpty
            case .spending: hasUsage
            default: !services(in: item.block, of: arrangement, at: now).isEmpty
            }
        }
    }

    /// The limits whose numbers stand in the menu bar.
    public func barLimits(_ service: ServiceID, of arrangement: Arrangement, at now: Date) -> [Meter] {
        guard let reading = reading(service, at: now) else { return [] }
        let choice = arrangement.barChoice(service), chosen = reading.meters.filter { choice.limits.contains($0.id) }
        // A plan can lose a chosen window. Then the usual one says more than nothing.
        if !choice.lowest, !chosen.isEmpty { return chosen }
        return [choice.lowest ? reading.headline(at: now) : reading.longHeadline(at: now)].compactMap { $0 }
    }

    /// What stands next to the icon of a service in the menu bar. Never empty: without an answer there is a dash.
    public func barValues(_ service: ServiceID, of arrangement: Arrangement, at now: Date) -> [BarValue] {
        let choice = arrangement.barChoice(service), limits = barLimits(service, of: arrangement, at: now)
        var values: [BarValue] = limits.isEmpty ? [.limit(nil)] : limits.map { .limit($0.isOver(at: now) ? nil : $0.remaining) }
        if choice.reset, let next = limits.compactMap(\.resetsAt).filter({ $0 > now }).min() { values.append(.text(Format.brief(next.timeIntervalSince(now)))) }
        if choice.credits, let wallet = reading(service, at: now)?.balances.first { values.append(.text(Format.brief(wallet))) }
        return values
    }
}

public enum BarValue: Equatable, Sendable {
    /// What is left, or nil when nobody knows.
    case limit(Double?)
    case text(String)

    public var remaining: Double? {
        if case .limit(let remaining) = self { return remaining }
        return nil
    }
}
