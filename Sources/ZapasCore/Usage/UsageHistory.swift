import Foundation

/// How many tokens went, kept for as long as the longest period lasts. The tools themselves forget after a month.
///
/// It is made of the logs that the tools keep on this Mac. Out of them only numbers, names of models and hashes are
/// taken: no prompts, no answers, no names of files or projects.
public actor UsageHistory {
    /// Where the logs are. Other places are for the tests.
    public struct Places: Sendable {
        var folders: [ServiceID: [URL]]

        init(folders: [ServiceID: [URL]]) { self.folders = folders }

        public static let usual: Places = {
            let home = URL.homeDirectory
            // T3 Code gives the Antigravity that it runs a home of its own, one for each account.
            let accounts = home.appending(path: ".t3/userdata/providers/antigravity")
            let guests = ((try? FileManager.default.contentsOfDirectory(at: accounts, includingPropertiesForKeys: nil)) ?? []).map { $0.appending(path: "antigravity-acp/conversations") }
            return Places(folders: [
                .claude: [home.appending(path: ".claude/projects"), home.appending(path: ".config/claude/projects")],
                .codex: [home.appending(path: ".codex/sessions"), home.appending(path: ".codex/archived_sessions")],
                .antigravity: ["antigravity-cli", "antigravity-acp", "antigravity"].map { home.appending(path: ".gemini/\($0)/conversations") } + guests,
                .grok: [home.appending(path: ".grok/sessions")],
            ])
        }()

        /// Whether there is anything to count on this Mac.
        public var isEmpty: Bool { !folders.values.joined().contains { FileManager.default.fileExists(atPath: $0.path) } }
    }

    private struct Log {
        var service: ServiceID
        var url: URL
        var size: Int
        /// When it was changed last, in milliseconds.
        var changedAt: Int
        var node: Int

        /// Codex packs a log after a while. By its first name it is still the same one.
        var key: Int64 { UsageEntry.hash(url.pathExtension == "zst" ? url.deletingPathExtension().path : url.path) }
    }

    private static let kept: TimeInterval = 92 * 86_400
    private let file: URL
    private let places: Places
    private var opened: SQLite?
    private var isReading = false
    /// Moves whenever something new is counted.
    private var edition = 0
    private var made: [UsagePeriod: (basis: Basis, report: UsageReport)] = [:]

    /// What a report is made of. As long as all of it is the same, so is the report.
    private struct Basis: Equatable {
        var edition: Int
        var edges: [Date]
        var services: [ServiceID]
        var prices: Prices
    }

    public init(file: URL = Storage.folder.appending(path: "usage.db"), places: Places = .usual) {
        self.file = file
        self.places = places
    }

    private func base() throws -> SQLite {
        if let opened { return opened }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let base = try SQLite(file)
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        // With the journal of its own kind a log costs one write and not three.
        try base.run("""
        PRAGMA journal_mode = WAL;
        PRAGMA synchronous = NORMAL;
        CREATE TABLE IF NOT EXISTS usage(id INTEGER PRIMARY KEY, service TEXT, at INTEGER, model TEXT, input INTEGER, write INTEGER,
            write_long INTEGER, read INTEGER, output INTEGER, fast INTEGER, cost REAL);
        CREATE INDEX IF NOT EXISTS usage_at ON usage(at);
        CREATE TABLE IF NOT EXISTS logs(id INTEGER PRIMARY KEY, node INTEGER, size INTEGER, changed INTEGER, place INTEGER, state TEXT);
        """)
        opened = base
        return base
    }

    /// Forgets everything that was counted.
    public func forget() {
        opened = nil
        edition += 1
        made = [:]
        for end in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(at: URL(filePath: file.path + end)) }
    }

    // MARK: Asking

    /// Nothing has been counted yet.
    public var isEmpty: Bool {
        get throws {
            var isEmpty = true
            try base().prepare("SELECT 1 FROM usage LIMIT 1").run { _ in isEmpty = false }
            return isEmpty
        }
    }

    /// The answers of a period, given to a report one by one. Asked for again when nothing has changed, it costs nothing.
    public func report(_ period: UsagePeriod, of services: [ServiceID], prices: Prices, at now: Date = Date()) throws -> UsageReport {
        let edges = period.edges(at: now), basis = Basis(edition: edition, edges: edges, services: services, prices: prices)
        if let ready = made[period], ready.basis == basis { return ready.report }
        var sums = UsageSums(period, prices: prices, edges: edges)
        // One row after another through the whole table: to look up each of them by its time takes longer, even for a day.
        try base().prepare("SELECT service, at, model, input, write, write_long, read, output, fast, cost FROM usage NOT INDEXED WHERE at >= ?").run([Int((edges.first ?? now).timeIntervalSince1970)]) { row in
            guard let service = row.text(0).flatMap(ServiceID.init), services.contains(service) else { return }
            let tokens = Tokens(input: row.int(3), write: row.int(4), writeLong: row.int(5), read: row.int(6), output: row.int(7))
            sums.add(UsageEntry(id: 0, service: service, at: Date(timeIntervalSince1970: Double(row.int(1))), model: row.text(2) ?? "", tokens: tokens, isFast: row.int(8) == 1, cost: row.double(9)))
        }
        let report = sums.report
        made[period] = (basis, report)
        return report
    }

    // MARK: Reading

    /// Reads what the tools have written since the last time. `progress` goes from 0 to 1 by the size of the logs.
    /// Between two logs the actor is free, so a report does not wait for the whole of it.
    public func read(_ services: [ServiceID], at now: Date = Date(), progress: @Sendable (Double) -> Void = { _ in }) async throws {
        guard !isReading else { return }
        isReading = true
        defer { isReading = false }
        let oldest = now.addingTimeInterval(-Self.kept)
        let base = try base()
        var known: [Int64: (node: Int, size: Int, changed: Int, place: Int, state: String?)] = [:]
        try base.prepare("SELECT id, node, size, changed, place, state FROM logs").run { row in
            known[Int64(row.int(0))] = (row.int(1), row.int(2), row.int(3), row.int(4), row.text(5))
        }
        // The newest first: today is right long before the whole of the first reading is over.
        let logs = services.flatMap(logs).filter { log in
            guard log.changedAt >= Int(oldest.timeIntervalSince1970 * 1000) else { return false }
            guard let old = known[log.key] else { return true }
            return old.size != log.size || old.changed != log.changedAt || old.node != log.node
        }
        .sorted { $0.changedAt > $1.changedAt }
        let whole = max(1, logs.reduce(0) { $0 + $1.size })
        var done = 0
        for log in logs {
            try Task.checkCancellation()
            let old = known[log.key]
            // Another file with the same name, or one that has become shorter, is read from the start. The answers that are
            // already counted are recognised by their ids.
            let last = old.flatMap { $0.node == log.node && $0.place <= log.size ? $0 : nil }
            let state = last?.state.flatMap { try? JSONDecoder().decode(LogState.self, from: Data($0.utf8)) }
            do {
                let (entries, place, state) = try read(log, from: last?.place ?? 0, state: state ?? LogState())
                try save(entries.filter { $0.at >= oldest }, log, place: place, state: state, in: base)
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // Locked or half written: it stays unread and is tried again the next time.
                if CommandLine.arguments.contains("--usage") { print("not read:", log.url.lastPathComponent, error) }
            }
            done += log.size
            progress(Double(done) / Double(whole))
            await Task.yield()
        }
        try base.prepare("DELETE FROM usage WHERE at < ?").run([Int(oldest.timeIntervalSince1970)])
        try base.prepare("DELETE FROM logs WHERE changed < ?").run([Int(oldest.timeIntervalSince1970 * 1000)])
    }

    private func logs(of service: ServiceID) -> [Log] {
        let kinds: Set<String> = switch service {
        case .claude: ["jsonl"]
        case .codex: ["jsonl", "zst"]
        case .antigravity: ["db"]
        default: ["json"]
        }
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        return (places.folders[service] ?? []).flatMap { folder in
            // A link to another disk or folder is what the user has made of it.
            let files = FileManager.default.enumerator(at: folder.resolvingSymlinksInPath(), includingPropertiesForKeys: keys)?.compactMap { $0 as? URL } ?? []
            return files.compactMap { url -> Log? in
                guard kinds.contains(url.pathExtension), service != .grok || url.lastPathComponent == "usage.json",
                      let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true, let size = values.fileSize, let changedAt = values.contentModificationDate else { return nil }
                var status = stat()
                guard stat(url.path, &status) == 0 else { return nil }
                var log = Log(service: service, url: url, size: size, changedAt: Int(changedAt.timeIntervalSince1970 * 1000), node: Int(status.st_ino))
                if service == .antigravity, let journal = try? FileManager.default.attributesOfItem(atPath: url.path + "-wal") {
                    // What a running Antigravity has written last is in the journal next to the file.
                    log.size += journal[.size] as? Int ?? 0
                    log.changedAt = max(log.changedAt, Int(((journal[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0) * 1000))
                }
                return log
            }
        }
    }

    private func read(_ log: Log, from place: Int, state: LogState) throws -> ([UsageEntry], place: Int, LogState) {
        var entries: [UsageEntry] = [], state = state
        switch log.service {
        case .claude:
            let place = try LineReader.read(log.url, from: place, words: [#""usage":"#], isForeign: UsageLogs.isNotOfClaude) { entries += UsageLogs.claude($0) }
            return (entries, place, state)
        case .codex:
            let words = [#""token_usage_record""#, #""token_count""#, #""turn_context""#]
            func take(_ line: Data) { if let entry = UsageLogs.codex(line, &state) { entries.append(entry) } }
            if log.url.pathExtension == "zst" {
                state = LogState()
                try LineReader.readPacked(log.url, words: words, take)
                return (entries, 0, state)
            }
            let place = try LineReader.read(log.url, from: place, words: words, take)
            return (entries, place, state)
        case .antigravity: return (try antigravity(log.url), 0, state)
        default: return (UsageLogs.grok(try Data(contentsOf: log.url), session: log.url.deletingLastPathComponent().lastPathComponent), 0, state)
        }
    }

    /// A conversation is a base of its own, a few megabytes in size.
    private func antigravity(_ file: URL) throws -> [UsageEntry] {
        let base = try SQLite(file, isForeign: true)
        // A file of another kind, or of a version that keeps it elsewhere.
        var hasAnswers = false
        try base.prepare("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'gen_metadata'").run { _ in hasAnswers = true }
        guard hasAnswers else { return [] }
        var times: [String: Date]?
        func time(_ step: String) -> Date? {
            if times == nil {
                var known: [String: Date] = [:]
                try? base.prepare("SELECT metadata FROM steps").run { row in
                    if let step = UsageLogs.antigravityStep(row.data(0)) { for id in step.ids { known[id] = step.at } }
                }
                times = known
            }
            return times?[step]
        }
        var entries: [UsageEntry] = []
        try base.prepare("SELECT idx, data FROM gen_metadata").run { row in
            if let entry = UsageLogs.antigravity(row.data(1), key: "\(file.lastPathComponent) \(row.int(0))", time: time) { entries.append(entry) }
        }
        return entries
    }

    /// The answers and the place in the log go together: stopped in between, neither is saved.
    private func save(_ entries: [UsageEntry], _ log: Log, place: Int, state: LogState, in base: SQLite) throws {
        if !entries.isEmpty { edition += 1 }
        try base.together {
            // The same answer again, but a longer one: it was still being written the last time.
            let insert = try base.prepare("""
            INSERT INTO usage(id, service, at, model, input, write, write_long, read, output, fast, cost) VALUES(?,?,?,?,?,?,?,?,?,?,?)
            ON CONFLICT(id) DO UPDATE SET model=excluded.model, input=excluded.input, write=excluded.write, write_long=excluded.write_long,
                read=excluded.read, output=excluded.output, fast=excluded.fast, cost=excluded.cost WHERE excluded.output >= usage.output
            """)
            for entry in entries {
                let tokens = entry.tokens
                try insert.run([entry.id, entry.service.rawValue, Int(entry.at.timeIntervalSince1970), entry.model, tokens.input, tokens.write, tokens.writeLong,
                                tokens.read, tokens.output, entry.isFast ? 1 : 0, entry.cost])
            }
            let state = String(decoding: try JSONEncoder().encode(state), as: UTF8.self)
            try base.prepare("INSERT OR REPLACE INTO logs(id, node, size, changed, place, state) VALUES(?,?,?,?,?,?)").run([log.key, log.node, log.size, log.changedAt, place, state])
        }
    }
}
