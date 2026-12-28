import Foundation

/// What the user wants to be told about without opening the panel. Everything is off at first, except the cards.
public struct NoticeSettings: Codable, Equatable, Sendable {
    /// Money, credits and saved up resets with a date.
    public var burning = false
    public var daysBefore = 1
    /// A limit that is almost gone.
    public var low = false
    public var lowLimit = 0.1
    /// A long limit that at this pace ends before its reset. Told once in a window, while there is still time to slow down.
    public var pace = false
    /// A long limit that is full again: a week, a month.
    public var week = false
    /// The same for the limit of a few hours, but only when it was in the way: otherwise it is a message every five hours.
    public var hours = false

    /// A limit reset was handed out. They are rare, and one not noticed in time burns.
    public var cards = true

    public static let days = [1, 2, 3, 7]
    public static let lowLimits = [0.05, 0.1, 0.15, 0.25]

    public init() {}

    public var isSilent: Bool { !burning && !low && !pace && !week && !hours && !cards }
}

/// What another version of the app has saved keeps everything that this one knows.
extension NoticeSettings {
    public init(from decoder: Decoder) throws {
        self.init()
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ path: WritableKeyPath<NoticeSettings, Value>) {
            if let value = try? saved.decode(Value.self, forKey: key) { self[keyPath: path] = value }
        }
        read(.burning, \.burning)
        read(.daysBefore, \.daysBefore)
        read(.low, \.low)
        read(.lowLimit, \.lowLimit)
        read(.pace, \.pace)
        read(.week, \.week)
        read(.hours, \.hours)
        read(.cards, \.cards)
    }
}

/// One event worth a message. The app looks once a minute, so the same event is seen many times and told once.
public struct Notice: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case burning, low, pace, renewed, granted }

    public var kind: Kind
    public var service: ServiceID
    /// The balance or the limit window it is about.
    public var subject: String
    /// When the money burns or the window starts over, or when it was seen to have started over early.
    public var date: Date
    public var title: String
    public var text: String

    /// The services give the same moment a second earlier or later in every answer.
    public func isSame(as other: Notice) -> Bool {
        kind == other.kind && service == other.service && subject == other.subject && abs(date.timeIntervalSince(other.date)) < 30 * 60
    }

    /// Everything the numbers give a reason to tell right now.
    public static func due(_ snapshot: Snapshot, of arrangement: Arrangement, settings: NoticeSettings, at now: Date) -> [Notice] {
        arrangement.watched.flatMap { service -> [Notice] in
            guard let reading = snapshot.reading(service, at: now) else { return [] }
            return burning(reading, service, settings, now) + reading.meters.filter(\.isHeadline).compactMap { meter in
                // A limit that is almost gone says it all: no forecast on top of it.
                meter.isOver(at: now) ? renewed(meter, service, settings, now) : low(meter, service, settings, now) ?? pace(meter, service, settings, now)
            }
        }
    }

    /// Limits that were given back before their time: the old window still had days to go, and there is much more now.
    public static func early(from old: Reading, to new: Reading, of service: ServiceID, settings: NoticeSettings, at now: Date) -> [Notice] {
        new.meters.filter(\.isHeadline).compactMap { meter in
            guard let before = old.meters.first(where: { $0.id == meter.id }), let was = before.resetsAt, was > now,
                  meter.remaining - before.remaining >= 0.1, settings.wants(before) else { return nil }
            // Another end means a new window. With the same end, or none until the first request, only a full limit is a sure sign.
            let isNewWindow = meter.resetsAt.map { $0.timeIntervalSince(was) > 30 * 60 } ?? false
            guard isNewWindow || meter.remaining >= 0.995 else { return nil }
            return Notice(kind: .renewed, service: service, subject: meter.id, date: now, title: t("\(service.name): ліміт оновили достроково", "\(service.name): the limit was reset early"),
                          text: t("\(meter.title): було \(Format.percent(before.remaining)), тепер \(Format.percent(meter.remaining)).", "\(meter.title): it was \(Format.percent(before.remaining)), now \(Format.percent(meter.remaining))."))
        }
    }

    /// Limit resets that were not there the last time.
    public static func granted(from old: Reading, to new: Reading, of service: ServiceID, settings: NoticeSettings, at now: Date) -> Notice? {
        guard settings.cards, let before = old.resetCards else { return nil }
        let cards = new.resetCards(at: now), known = Set(before.compactMap(\.id))
        // Without names only the number tells.
        let fresh = cards.contains { $0.id == nil } || before.contains { $0.id == nil } ? Array(cards.suffix(max(0, cards.count - before.count))) : cards.filter { !known.contains($0.id!) }
        guard let first = fresh.first else { return nil }
        let left = new.headline(at: now).map { t("Зараз лишилося \(Format.percent($0.remaining)). ", "\(Format.percent($0.remaining)) is left now. ") } ?? ""
        let until = first.expiresAt.map { t("Діє до \(Format.moment($0, now: now)).", "Good until \(Format.moment($0, now: now)).") } ?? t("Натисніть, щоб скористатися.", "Click to use it.")
        return Notice(kind: .granted, service: service, subject: fresh.map { $0.id ?? "?" }.joined(separator: ","), date: now,
                      title: fresh.count == 1 ? t("\(service.name): вам дали скидання ліміту", "\(service.name): you got a limit reset") : t("\(service.name): вам дали \(Format.resets(fresh.count))", "\(service.name): you got \(Format.resets(fresh.count))"),
                      text: left + until)
    }

    private static func burning(_ reading: Reading, _ service: ServiceID, _ settings: NoticeSettings, _ now: Date) -> [Notice] {
        guard settings.burning else { return [] }
        func isSoon(_ date: Date) -> Bool { date.timeIntervalSince(now) <= Double(settings.daysBefore) * 86_400 }
        func notice(_ subject: String, _ date: Date, _ title: String) -> Notice {
            Notice(kind: .burning, service: service, subject: subject, date: date, title: title,
                   text: t("\(Format.moment(date, now: now).capitalizedFirst), за \(Format.duration(date.timeIntervalSince(now))).", "\(Format.moment(date, now: now).capitalizedFirst), in \(Format.duration(date.timeIntervalSince(now)))."))
        }
        let reset = reading.nextResetToBurn(after: now).flatMap { isSoon($0) ? notice("reset", $0, t("\(service.name): згорить скидання ліміту", "\(service.name): a saved limit reset expires")) : nil }
        return [reset].compactMap { $0 } + reading.balances.compactMap { balance in
            guard let next = balance.nextExpiry(after: now), let date = next.expiresAt, next.amount >= 1, isSoon(date) else { return nil }
            let sum = switch balance.unit {
            case .money(let currency): Format.money(next.amount, currency)
            case .credits: t("\(Format.count(next.amount)) кредитів", "\(Format.count(next.amount)) credits")
            }
            let whose = balance.title.map { ", \($0)" } ?? ""
            return notice(balance.id, date, t("\(service.name)\(whose): згорить \(sum)", "\(service.name)\(whose): \(sum) expires"))
        }
    }

    private static func low(_ meter: Meter, _ service: ServiceID, _ settings: NoticeSettings, _ now: Date) -> Notice? {
        guard settings.low, meter.remaining <= settings.lowLimit, let resetsAt = meter.resetsAt else { return nil }
        let left = meter.remaining > 0 ? t("лишилося \(Format.percent(meter.remaining))", "\(Format.percent(meter.remaining)) left") : t("ліміт вичерпано", "limit used up")
        return Notice(kind: .low, service: service, subject: meter.id, date: resetsAt, title: "\(service.name): \(left)",
                      text: t("\(meter.title). Оновиться \(Format.moment(resetsAt, now: now)), за \(Format.duration(resetsAt.timeIntervalSince(now))).", "\(meter.title). Resets \(Format.moment(resetsAt, now: now)), in \(Format.duration(resetsAt.timeIntervalSince(now)))."))
    }

    private static func pace(_ meter: Meter, _ service: ServiceID, _ settings: NoticeSettings, _ now: Date) -> Notice? {
        guard settings.pace, !meter.isShort, let resetsAt = meter.resetsAt, let end = meter.runsOutEarly(at: now) else { return nil }
        return Notice(kind: .pace, service: service, subject: meter.id, date: resetsAt, title: t("\(service.name): ліміту не вистачить до оновлення", "\(service.name): the limit will not last until the reset"),
                      text: t("\(meter.title): лишилося \(Format.percent(meter.remaining)). З таким темпом закінчиться \(Format.moment(end, now: now)), а оновиться \(Format.moment(resetsAt, now: now)).", "\(meter.title): \(Format.percent(meter.remaining)) left. At this pace it runs out \(Format.moment(end, now: now)) and resets \(Format.moment(resetsAt, now: now))."))
    }

    /// Only a fresh one: after a night with the lid closed it is still news, after a week away it is not.
    private static func renewed(_ meter: Meter, _ service: ServiceID, _ settings: NoticeSettings, _ now: Date) -> Notice? {
        guard let resetsAt = meter.resetsAt, now.timeIntervalSince(resetsAt) < 12 * 3600, meter.remaining < 0.995, settings.wants(meter) else { return nil }
        return Notice(kind: .renewed, service: service, subject: meter.id, date: resetsAt, title: t("\(service.name): ліміт знову повний", "\(service.name): the limit is full again"),
                      text: t("\(meter.title): перед оновленням лишалося \(Format.percent(meter.remaining)).", "\(meter.title): \(Format.percent(meter.remaining)) was left before the reset."))
    }
}

extension NoticeSettings {
    /// How little of a short window has to be left for its return to be news.
    public static let inTheWay = 0.15

    func wants(_ meter: Meter) -> Bool { meter.isShort ? hours && meter.remaining <= Self.inTheWay : week }
}

extension Meter {
    /// A window of hours, not of days. The title is the only place where every service says it.
    public var isShort: Bool { title.hasSuffix(" год") || title.hasSuffix(" h") }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
