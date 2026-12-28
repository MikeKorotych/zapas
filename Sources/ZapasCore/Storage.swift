import Foundation

/// What the app knows about one service between launches. No keys, tokens or cookies.
public struct ServiceRecord: Codable, Equatable, Sendable {
    public var reading: Reading?
    public var attempts = Attempts()
    /// Why the last attempt failed. Nil after a success.
    public var problem: String?
    /// The user has to sign in again or give another key; asking on schedule makes no sense until then.
    public var needsSignIn = false
    /// For websites: the user has signed in at least once.
    public var isConnected = false

    public init() {}
}

public struct Snapshot: Codable, Equatable, Sendable {
    public var records: [String: ServiceRecord] = [:]
    public var manual: [ManualBalance] = []

    public init() {}

    public subscript(service: ServiceID) -> ServiceRecord {
        get { records[service.rawValue] ?? ServiceRecord() }
        set { records[service.rawValue] = newValue }
    }

    /// The saved up resets of Claude come from its website, apart from the limits, and need a sign-in of their own.
    public var claudeResets: ServiceRecord {
        get { records["claudeResets"] ?? ServiceRecord() }
        set { records["claudeResets"] = newValue }
    }

    /// Everything that is known about a service at this moment, live or typed in, without what has burned meanwhile.
    public func reading(_ service: ServiceID, at now: Date) -> Reading? {
        var live = self[service].reading
        if service == .claude, let limits = live, let resets = claudeResets.reading {
            // Both places know whether there is something to reset: the later one is right.
            live?.resetCards = resets.resetCards?.map { card in
                var card = card
                if limits.takenAt >= resets.takenAt, limits.meter(for: card, at: now) != nil { card.isIdle = nil }
                return card
            }
        }
        if let reading = live { live?.balances = reading.balances.map { $0.settled(readAt: reading.takenAt, now: now) } }
        let typed = manual.filter { $0.service == service }
        guard !typed.isEmpty else { return live }
        var reading = live ?? Reading(takenAt: typed.map(\.asOf).min() ?? now)
        // A typed sum is gone after its date, whenever the row was edited.
        reading.balances += typed.map { $0.balance.settled(readAt: .distantPast, now: now) }
        return reading
    }

    /// Dollars that can be spent on API requests. Codex credits are left out: they only work inside Codex.
    public func dollars(at now: Date, in services: [ServiceID] = ServiceID.allCases) -> Double? {
        let sums = services.flatMap { reading($0, at: now)?.balances ?? [] }.filter { $0.unit == .money("USD") }.map(\.amount)
        return sums.count > 1 ? sums.reduce(0, +) : nil
    }

    /// The first live answer takes the place of what was typed in for the same accounts. An account that it does not
    /// mention may belong to another sign-in, so it stays.
    public mutating func replaceManual(of service: ServiceID, with reading: Reading) {
        let count = manual.filter { $0.service == service }.count
        let isPartial = !reading.balances.isEmpty && reading.balances.count < count
        let names = Set(reading.balances.compactMap { $0.title?.lowercased() })
        manual.removeAll { $0.service == service && (!isPartial || $0.title.isEmpty || names.contains($0.title.lowercased())) }
    }
}

public enum Storage {
    public static let folder: URL = {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appending(path: "Zapas", directoryHint: .isDirectory)
    }()

    static let file = folder.appending(path: "state.json")

    public static var isEmpty: Bool { !FileManager.default.fileExists(atPath: file.path) }

    public static func load() -> Snapshot {
        guard let data = try? Data(contentsOf: file) else { return Snapshot() }
        if let snapshot = try? decoder.decode(Snapshot.self, from: data) { return snapshot }
        // The next save would write over it, and sums typed in by hand exist nowhere else.
        let kept = folder.appending(path: "state-unread.json")
        try? FileManager.default.removeItem(at: kept)
        try? FileManager.default.moveItem(at: file, to: kept)
        return Snapshot()
    }

    public static func save(_ snapshot: Snapshot) {
        guard let data = try? encoder.encode(snapshot) else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try? data.write(to: file, options: .atomic)
        // Balances are nobody else's business.
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    public static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }()

    public static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
