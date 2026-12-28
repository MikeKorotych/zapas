import Foundation

/// How Codex answers to a request to use a saved reset.
public enum ResetOutcome: String, Sendable {
    case reset, nothingToReset, noCredit, alreadyRedeemed
}

/// One attempt to use a card. Kept until Codex has answered for sure.
public struct ResetAttempt: Codable, Equatable, Sendable {
    public var card: String?
    public var key: String
    public var at: Date

    public init(card: String?, key: String = UUID().uuidString, at: Date) {
        self.card = card
        self.key = key
        self.at = at
    }

    /// An attempt whose answer was lost goes on with its own card and key, even when that card is not in the list any more:
    /// that is how a card that did work looks, and a new attempt would take a second one. A day later the user is not
    /// repeating anything but wants another reset.
    public static func next(after lost: ResetAttempt?, cards: [ResetCard], at now: Date) -> ResetAttempt? {
        if let lost, now.timeIntervalSince(lost.at) < 86_400 { return lost }
        return cards.first.map { ResetAttempt(card: $0.id, at: now) }
    }
}

/// The services' own command-line tools. They are already signed in, renew their sign-in themselves and never show
/// it to the app.
public enum ToolSource {
    /// Somebody is waiting for the numbers: the tools run side by side, those that already stand in line too.
    public static func hurry(_ isAwaited: Bool) {
        ChildProcess.queue.maxConcurrentOperationCount = isAwaited ? 4 : 1
        ChildProcess.queue.qualityOfService = isAwaited ? .userInitiated : .utility
    }

    public static func read(_ service: ServiceID, now: @escaping () -> Date = Date.init) async throws -> Reading {
        switch service {
        case .claude: try await claude(now)
        case .codex: try await codex(now)
        case .grok: try await grok(now)
        case .antigravity: try await antigravity(now)
        case .copilot: try await copilot(now)
        case .higgsfield: try await higgsfield(now)
        default: throw SourceError.notConnected
        }
    }

    // MARK: Claude

    /// Claude Code's control protocol, the one its SDK speaks. No prompt is sent, so no model runs and nothing is
    /// spent. Hooks, MCP servers and settings stay out of it.
    private static func claude(_ now: @escaping () -> Date) async throws -> Reading {
        let arguments = ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--no-session-persistence",
                         "--strict-mcp-config", "--mcp-config", #"{"mcpServers":{}}"#, "--setting-sources", "",
                         "--settings", #"{"disableAllHooks":true}"#, "--tools", ""]
        return try await ChildProcess.run(try find("claude"), arguments, timeout: 90) { child in
            func ask(_ id: String, _ request: [String: Any]) throws -> Data {
                try child.send(["type": "control_request", "request_id": id, "request": request])
                let answer = try child.answer { $0["type"] as? String == "control_response" && ($0["response"] as? [String: Any])?["request_id"] as? String == id }
                let response = answer["response"] as? [String: Any] ?? [:]
                guard response["subtype"] as? String == "success", let body = response["response"] as? [String: Any] else {
                    throw SourceError.failed(t("Claude Code не зрозумів запит. Можливо, його треба оновити", "Claude Code did not understand the request. It may need an update"))
                }
                return try JSONSerialization.data(withJSONObject: id == "hello" ? body["account"] ?? [:] : body)
            }
            let account = try ask("hello", ["subtype": "initialize"])
            // Without this flag it also reads every transcript of the last week.
            let usage = try ask("usage", ["subtype": "get_usage", "skip_behaviors": true])
            return try ClaudeParser.reading(usage: usage, account: account, at: now())
        }
    }

    // MARK: Codex and Grok

    private static func codex(_ now: @escaping () -> Date) async throws -> Reading {
        try await talkToCodex { try CodexParser.reading(try call($0, 2, "account/rateLimits/read", nil), at: now()) }
    }

    /// Uses up a saved limit reset and reads the limits again. Without a card Codex takes the next one itself.
    /// The key stands for one attempt: sent again after a lost answer, it does not take a second card.
    public static func useCodexReset(_ card: String?, key: String, tool: URL? = nil, now: @escaping () -> Date = Date.init) async throws -> (outcome: ResetOutcome, reading: Reading?) {
        // The user is waiting, so it does not stand in line behind the other tools.
        try await talkToCodex(tool, on: ChildProcess.line(at: .userInitiated)) { child in
            var request = ["idempotencyKey": key]
            request["creditId"] = card
            let answer = try JSON(data: try call(child, 2, "account/rateLimitResetCredit/consume", request))
            guard let outcome = answer["outcome"].string.flatMap(ResetOutcome.init) else { throw SourceError.unreadable(answer["outcome"].string ?? "–") }
            return (outcome, try? CodexParser.reading(try call(child, 3, "account/rateLimits/read", nil), at: now()))
        }
    }

    private static func talkToCodex<T>(_ tool: URL? = nil, on queue: OperationQueue = ChildProcess.queue, _ talk: @escaping (ChildProcess) throws -> T) async throws -> T {
        let tool = try tool ?? find("codex")
        return try await ChildProcess.run(nativeCodex(behind: tool) ?? tool, ["app-server"], timeout: 60, on: queue) { child in
            _ = try call(child, 1, "initialize", ["clientInfo": ["name": "zapas", "title": "Zapas", "version": "1.0"]])
            try child.send(["method": "initialized"])
            return try talk(child)
        }
    }

    private static func grok(_ now: @escaping () -> Date) async throws -> Reading {
        try await ChildProcess.run(try find("grok"), ["agent", "stdio"], timeout: 60) { child in
            _ = try call(child, 1, "initialize", ["protocolVersion": 1, "clientCapabilities": [String: Any]()])
            return try GrokParser.reading(try call(child, 2, "_x.ai/billing", [:]), at: now())
        }
    }

    /// One JSON-RPC call: the `result`, or the error as something to show.
    private static func call(_ child: ChildProcess, _ id: Int, _ method: String, _ params: [String: Any]?) throws -> Data {
        var message: [String: Any] = ["jsonrpc": "2.0", "id": id, "method": method]
        message["params"] = params
        try child.send(message)
        let answer = try child.answer { $0["id"] as? Int == id && $0["method"] == nil }
        if let error = answer["error"] as? [String: Any] {
            // Grok keeps the reason in `data`.
            let words = [error["message"], error["data"]].compactMap { $0 as? String }.joined(separator: " ")
            throw child.meaning(of: words) ?? SourceError.failed(t("\(child.name) відмовив на запит про ліміти", "\(child.name) refused to tell the limits"))
        }
        return try JSONSerialization.data(withJSONObject: answer["result"] ?? [String: Any](), options: [.fragmentsAllowed])
    }

    // MARK: Antigravity and Higgsfield

    /// The first run after a while takes half a minute.
    private static func antigravity(_ now: @escaping () -> Date) async throws -> Reading {
        let output = try await ChildProcess.run(try find("agy"), ["--log-file", "/dev/null", "usage", "--json"], timeout: 120) { try $0.wholeOutput() }
        guard !output.isEmpty else { throw SourceError.signedOut(t("Antigravity мовчить. Перевірте вхід: agy", "Antigravity is silent. Check the sign-in: agy")) }
        return try AntigravityParser.reading(output, at: now())
    }

    /// It looks for a chosen workspace before it looks for a sign-in, so that complaint may mean both.
    private static func higgsfield(_ now: @escaping () -> Date) async throws -> Reading {
        guard let tool = try? find("higgsfield") else { throw SourceError.notConnected }
        let output = try await ChildProcess.run(tool, ["account", "status", "--json"], timeout: 60) { child in
            let output = try child.wholeOutput()
            guard !output.isEmpty else {
                throw SourceError.signedOut(child.complaint.contains("workspace") ? t("Увійдіть і виберіть робочий простір", "Sign in and choose a workspace") : t("Увійдіть у Терміналі", "Sign in from Terminal"))
            }
            return output
        }
        return try HiggsfieldParser.reading(output, at: now())
    }

    // MARK: Copilot

    /// GitHub's own tool asks for the numbers that the editors show. It uses its own sign-in and does not tell it.
    private static func copilot(_ now: @escaping () -> Date) async throws -> Reading {
        let output = try await ChildProcess.run(try find("gh"), ["api", "copilot_internal/user"], timeout: 30) { child in
            let output = try child.wholeOutput()
            // It prints the refusal too, and says in words what it was.
            let words = child.complaint
            if words.contains("HTTP 404") || words.contains("HTTP 403") { throw SourceError.signedOut(t("У цього акаунта GitHub немає Copilot", "This GitHub account has no Copilot")) }
            guard !output.isEmpty, words.isEmpty else {
                let meaning = child.meaning(of: words) ?? .failed(t("gh завершився без відповіді", "gh quit without an answer"))
                if case .signedOut = meaning { throw SourceError.signedOut(t("Увійдіть у Терміналі: gh auth login", "Sign in from Terminal: gh auth login")) }
                throw meaning
            }
            return output
        }
        return try CopilotParser.reading(output, at: now())
    }

    // MARK: Finding

    static func find(_ name: String) throws -> URL {
        let home = NSHomeDirectory()
        var folders = ["/opt/homebrew/bin", "\(home)/.local/bin", "\(home)/.\(name)/bin", "/usr/local/bin", "\(home)/.npm-global/bin", "\(home)/.bun/bin",
                       "\(home)/.volta/bin", "\(home)/Library/pnpm", "\(home)/.local/share/mise/shims", "/opt/local/bin"]
        // Every version of Node has a folder of its own there. The newest goes first.
        let versions = URL(filePath: "\(home)/.nvm/versions/node")
        folders += ((try? FileManager.default.contentsOfDirectory(atPath: versions.path)) ?? []).sorted { $0.compare($1, options: .numeric) == .orderedDescending }.map { "\(versions.path)/\($0)/bin" }
        guard let path = folders.map({ "\($0)/\(name)" }).first(where: FileManager.default.isExecutableFile) else { throw SourceError.notInstalled(name) }
        return URL(filePath: path)
    }

    public static func isInstalled(_ name: String) -> Bool { (try? find(name)) != nil }

    /// The services whose tools are on this Mac.
    public static func installed() -> [ServiceID] { ServiceID.allCases.filter { $0.tool.map(isInstalled) ?? false } }

    /// npm puts a Node script in front of Codex. Started directly, the program itself needs no Node and quits as soon
    /// as it is asked to.
    static func nativeCodex(behind tool: URL) -> URL? {
        let package = tool.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
        let modules = package.appending(path: "node_modules/@openai")
        let platform = (try? FileManager.default.contentsOfDirectory(at: modules, includingPropertiesForKeys: nil))?.first { $0.lastPathComponent.hasPrefix("codex-darwin") }
        for root in [platform, package].compactMap({ $0?.appending(path: "vendor") }) {
            for target in (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
                for path in ["bin/codex", "codex/codex"] where FileManager.default.isExecutableFile(atPath: target.appending(path: path).path) {
                    return target.appending(path: path)
                }
            }
        }
        return nil
    }
}

extension ServiceID {
    /// The command of the service that tells the numbers.
    public var tool: String? {
        switch self {
        case .claude: "claude"
        case .codex: "codex"
        case .antigravity: "agy"
        case .grok: "grok"
        case .copilot: "gh"
        case .higgsfield: "higgsfield"
        default: nil
        }
    }
}
