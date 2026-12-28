import Foundation

/// What has to be remembered between two readings of the same log.
struct LogState: Codable, Equatable {
    /// Codex names the model once and not with every answer.
    var model: String?
    /// The exact records of newer versions of Codex. The older kind stands next to them and would count twice.
    var hasRecords = false
    /// The running total of the older kind: it is repeated without a new answer behind it.
    var total: Int?
}

/// How each tool writes down the tokens of an answer. Lines with anything else are not even parsed.
enum UsageLogs {
    // MARK: Claude

    /// One line of a transcript of Claude Code. The same answer stands there several times while it grows, and again in
    /// the copies of a conversation. A second model that was asked for advice is not a part of the sum of the first.
    static func claude(_ line: Data) -> [UsageEntry] {
        guard let line = try? JSON(data: line), line["type"].string == "assistant", let at = line["timestamp"].stamp else { return [] }
        let message = line["message"], usage = message["usage"]
        guard usage.exists, let model = message["model"].string, model != "<synthetic>" else { return [] }
        let key = [message["id"].string, line["requestId"].string].compactMap { $0 }.joined(separator: " ")
        guard !key.isEmpty else { return [] }
        func entry(_ key: String, _ model: String, _ usage: JSON) -> UsageEntry {
            let written = usage["cache_creation_input_tokens"].count, long = min(written, usage["cache_creation"]["ephemeral_1h_input_tokens"].count)
            return UsageEntry(key: key, service: .claude, at: at, model: model, tokens: Tokens(
                input: usage["input_tokens"].count, write: written - long, writeLong: long, read: usage["cache_read_input_tokens"].count, output: usage["output_tokens"].count
            ), isFast: usage["speed"].string == "fast")
        }
        let advice = usage["iterations"].array.enumerated().compactMap { index, part in
            part["type"].string == "advisor_message" ? part["model"].string.map { entry("\(key) \(index)", $0, part) } : nil
        }
        return [entry(key, model, usage)] + advice
    }

    /// The questions and the results of tools take almost the whole file. An answer names its role before its text, so the
    /// first role in a line is its own.
    static func isNotOfClaude(_ start: UnsafeRawBufferPointer) -> Bool {
        guard let base = start.baseAddress else { return true }
        let role = #""role":""#
        guard let found = memmem(base, start.count, role, role.utf8.count) else { return start.starts(with: #"{"type":"api-request-blob""#.utf8) }
        let next = UnsafeRawPointer(found) - base + role.utf8.count
        return next < start.count && start[next] == UInt8(ascii: "u")
    }

    // MARK: Codex

    /// One line of a session of Codex. Its input is told together with what came from the cache or went into it.
    static func codex(_ line: Data, _ state: inout LogState) -> UsageEntry? {
        guard let line = try? JSON(data: line) else { return nil }
        let event = line["payload"]
        if line["type"].string == "turn_context" {
            state.model = event["model"].string ?? state.model
            return nil
        }
        let isRecord = line["type"].string == "token_usage_record"
        let usage = isRecord ? event["usage"] : event["info"]["last_token_usage"]
        guard isRecord || event["type"].string == "token_count" && !state.hasRecords, usage.exists, let at = line["timestamp"].stamp else { return nil }
        if isRecord { state.hasRecords = true }
        guard let model = event["model"].string ?? state.model else { return nil }
        var key = event["response_id"].string
        if key == nil {
            // The older kind has no id. The moment and the running total are the same in a copy of the session.
            let total = event["info"]["total_token_usage"]["total_tokens"].count
            guard isRecord || total != state.total else { return nil }
            state.total = total
            key = "\(line["timestamp"].string ?? "") \(total)"
        }
        let read = usage["cached_input_tokens"].count, write = usage["cache_write_input_tokens"].count
        return UsageEntry(key: key ?? "", service: .codex, at: at, model: model, tokens: Tokens(
            input: usage["input_tokens"].count - read - write, write: write, read: read, output: usage["output_tokens"].count))
    }

    // MARK: Grok

    /// The whole `usage.json` of a session. Grok says itself what each turn cost.
    static func grok(_ data: Data, session: String) -> [UsageEntry] {
        guard let file = try? JSON(data: data) else { return [] }
        return file["turns"].array.enumerated().flatMap { index, turn -> [UsageEntry] in
            guard let at = turn["endedAt"].isoDate else { return [] }
            var models = (turn["modelUsage"].value as? [String: Any])?.map { ($0.key, JSON($0.value)) } ?? []
            if models.isEmpty, let model = turn["primaryModelId"].string { models = [(model, turn)] }
            return models.map { model, usage in
                let read = usage["cachedReadTokens"].count, write = usage["cacheCreationTokens"].count
                return UsageEntry(key: "\(file["sessionId"].string ?? session) \(turn["turnNumber"].number.map { Int($0) } ?? index) \(model)", service: .grok, at: at, model: model, tokens: Tokens(
                    input: usage["inputTokens"].count - read - write, write: write, read: read, output: usage["outputTokens"].count
                ), cost: usage["costUsdTicks"].number.map { $0 / 10_000_000_000 })
            }
        }
    }

    // MARK: Antigravity

    /// One row of `gen_metadata`, a message of Protocol Buffers without a published description. `steps` has the time
    /// for those that do not tell it themselves.
    static func antigravity(_ data: Data, key: String, time: (String) -> Date?) -> UsageEntry? {
        let row = Proto(data), chat = row.message(1), usage = chat?.message(4)
        guard let chat, let usage, let model = chat.text(19) ?? chat.text(21) else { return nil }
        let at = chat.message(9)?.message(4).flatMap(moment) ?? row.text(4).flatMap(time)
        guard let at else { return nil }
        let tokens = Tokens(input: usage.number(2), read: usage.number(5), output: usage.number(9) + usage.number(10))
        guard tokens.total > 0 else { return nil }
        return UsageEntry(key: usage.text(11) ?? key, service: .antigravity, at: at, model: model, tokens: tokens)
    }

    /// `metadata` of a row of `steps`: the ids it is known by and its time.
    static func antigravityStep(_ data: Data) -> (ids: [String], at: Date)? {
        let step = Proto(data)
        guard let at = step.message(1).flatMap(moment) else { return nil }
        return ([step.text(12), step.message(9)?.text(7)].compactMap { $0 }, at)
    }

    private static func moment(_ time: Proto) -> Date? {
        let seconds = time.number(1)
        return seconds > 1_600_000_000 && seconds < 4_000_000_000 ? Date(timeIntervalSince1970: Double(seconds)) : nil
    }
}

extension JSON {
    /// "2026-12-28T11:16:03.800Z" down to the second. The system's own way takes longer than everything else about a line.
    var stamp: Date? {
        guard let text = value as? String else { return nil }
        let bytes = Array(text.utf8)
        guard bytes.count >= 20, bytes.last == UInt8(ascii: "Z"), bytes[10] == UInt8(ascii: "T") else { return isoDate }
        func number(_ range: Range<Int>) -> Int? {
            bytes[range].reduce(0) { sum, byte in sum.flatMap { (48...57).contains(byte) ? $0 * 10 + Int(byte) - 48 : nil } }
        }
        guard let year = number(0..<4), let month = number(5..<7), let day = number(8..<10), let hour = number(11..<13), let minute = number(14..<16), let second = number(17..<19),
              (1...12).contains(month), (1...31).contains(day) else { return isoDate }
        var time = tm()
        (time.tm_year, time.tm_mon, time.tm_mday) = (Int32(year - 1900), Int32(month - 1), Int32(day))
        (time.tm_hour, time.tm_min, time.tm_sec) = (Int32(hour), Int32(minute), Int32(second))
        return Date(timeIntervalSince1970: Double(timegm(&time)))
    }

    /// A number of tokens. What is missing or makes no sense is nothing.
    var count: Int { number.map { $0 > 0 && $0 < 1e12 ? Int($0) : 0 } ?? 0 }
}

/// The fields of a message of Protocol Buffers: only what is needed to read one without its description.
struct Proto {
    private var numbers: [UInt64: UInt64] = [:]
    private var bytes: [UInt64: Data] = [:]

    /// A message that ends too early keeps what was read before that.
    init(_ data: Data) {
        var rest = data[...]
        func varint() -> UInt64? {
            var value: UInt64 = 0, shift: UInt64 = 0
            while let byte = rest.popFirst(), shift < 64 {
                value |= UInt64(byte & 0x7F) << shift
                if byte < 0x80 { return value }
                shift += 7
            }
            return nil
        }
        while let tag = varint() {
            switch tag & 7 {
            case 0:
                guard let value = varint() else { return }
                numbers[tag >> 3] = value
            case 2:
                guard let length = varint(), length <= UInt64(rest.count) else { return }
                bytes[tag >> 3] = Data(rest.prefix(Int(length)))
                rest = rest.dropFirst(Int(length))
            case 1, 5:
                let length = tag & 7 == 1 ? 8 : 4
                guard rest.count >= length else { return }
                rest = rest.dropFirst(length)
            default: return
            }
        }
    }

    func number(_ field: UInt64) -> Int { numbers[field].flatMap { $0 < 1 << 40 ? Int($0) : nil } ?? 0 }
    func message(_ field: UInt64) -> Proto? { bytes[field].map(Proto.init) }
    func text(_ field: UInt64) -> String? { bytes[field].flatMap { String(data: $0, encoding: .utf8) }.flatMap { $0.isEmpty ? nil : $0 } }
}
