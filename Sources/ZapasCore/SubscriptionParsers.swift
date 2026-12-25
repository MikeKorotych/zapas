import Foundation

/// The four subscriptions. Claude, Codex and Grok report what is used, Antigravity what is left;
/// everything leaves here as what is left.

func windowTitle(minutes: Double) -> String {
    switch minutes {
    case ..<1440: t("\(Int((minutes / 60).rounded())) год", "\(Int((minutes / 60).rounded())) h")
    case 10080: t("Тиждень", "Week")
    case 40320...44640: t("Місяць", "Month")
    default: t("\(Int((minutes / 1440).rounded())) дн", "\(Int((minutes / 1440).rounded())) d")
    }
}

public enum ClaudeParser {
    /// `usage` is the answer to `get_usage`, `account` comes with the answer to `initialize`.
    public static func reading(usage data: Data, account: Data?, at now: Date) throws -> Reading {
        let usage = try JSON(data: data)
        guard usage["rate_limits_available"].bool != false else {
            throw SourceError.signedOut(t("Claude Code працює без підписки. Увійдіть: claude /login", "Claude Code works without a subscription. Sign in: claude /login"))
        }
        let limits = usage["rate_limits"]
        guard limits.exists else { throw SourceError.failed(t("Claude зараз не віддає ліміти", "Claude does not give the limits right now")) }

        var meters: [Meter] = []
        func add(_ id: String, _ title: String, _ window: JSON, headline: Bool) {
            guard let used = window["utilization"].number else { return }
            // At the limit the precise value can still read just under 100.
            let shown = used >= 100 ? 100 : (window["utilization_precise"].number ?? used)
            meters.append(Meter(id: id, title: title, remaining: 1 - shown / 100, resetsAt: window["resets_at"].isoDate, isHeadline: headline))
        }
        // Not every plan has a five-hour window: Ultra answers null here even in the middle of work.
        add("5h", t("5 год", "5 h"), limits["five_hour"], headline: true)
        add("7d", t("Тиждень", "Week"), limits["seven_day"], headline: true)
        for model in limits["model_scoped"].array {
            guard let name = model["display_name"].string else { continue }
            add("model-\(name)", name, model, headline: false)
        }
        guard !meters.isEmpty else { throw SourceError.unreadable(t("у відповіді Claude немає лімітів", "no limits in the answer of Claude")) }

        let account = account.flatMap { try? JSON(data: $0) }
        let plan = account?["subscriptionType"].string?.replacingOccurrences(of: "Claude ", with: "")
            ?? usage["subscription_type"].string?.capitalized
        // When Anthropic does not answer, Claude Code repeats the last answer it has. This field says when it was given.
        let takenAt = min(now, limits["seven_day_breakdown"]["as_of"].isoDate ?? now)
        return Reading(takenAt: takenAt, plan: plan, meters: meters)
    }
}

public enum CodexParser {
    /// OpenAI sells Codex credits at 25 for a dollar.
    static let dollarsPerCredit = 0.04

    /// The `result` of `account/rateLimits/read`.
    public static func reading(_ data: Data, at now: Date) throws -> Reading {
        let result = try JSON(data: data)
        let limits = result["rateLimits"]
        guard limits.exists else { throw SourceError.unreadable(t("у відповіді Codex немає лімітів", "no limits in the answer of Codex")) }

        var meters: [Meter] = []
        func add(_ prefix: String, _ limit: JSON, name: String?, headline: Bool) {
            for key in ["primary", "secondary"] {
                let window = limit[key]
                guard let used = window["usedPercent"].number else { continue }
                let title = window["windowDurationMins"].number.map(windowTitle) ?? t("Ліміт", "Limit")
                meters.append(Meter(id: "\(prefix)-\(key)", title: name.map { "\($0) · \(title.lowercased())" } ?? title, remaining: 1 - used / 100,
                                    resetsAt: window["resetsAt"].unixDate, isHeadline: headline))
            }
        }
        add("main", limits, name: nil, headline: true)
        let main = limits["limitId"].string
        for (id, limit) in (result["rateLimitsByLimitId"].value as? [String: Any] ?? [:]).sorted(by: { $0.key < $1.key }) where id != main {
            add(id, JSON(limit), name: JSON(limit)["limitName"].string ?? id, headline: false)
        }

        var balances: [Balance] = []
        let credits = limits["credits"]
        if credits["unlimited"].bool != true, let amount = credits["balance"].number, credits["hasCredits"].bool == true || amount > 0 {
            balances.append(Balance(id: "credits", amount: amount, unit: .credits, worth: amount * dollarsPerCredit))
        }
        guard !meters.isEmpty || !balances.isEmpty else { throw SourceError.unreadable(t("Codex не назвав жодного ліміту", "Codex named no limits")) }

        var notes: [String] = []
        let saved = result["rateLimitResetCredits"]
        if let resets = saved["availableCount"].number, resets > 0 { notes.append(t("Скидань ліміту в запасі: \(Int(resets))", "Saved limit resets: \(Int(resets))")) }
        let burnAt = saved["credits"].array.filter { $0["status"].string == "available" }.compactMap { $0["expiresAt"].unixDate }
        return Reading(takenAt: now, plan: limits["planType"].string.map(planName), meters: meters, balances: balances, notes: notes,
                       resetsBurnAt: burnAt.isEmpty ? nil : burnAt)
    }

    static func planName(_ type: String) -> String {
        ["prolite": "Pro 100", "pro": "Pro 200", "promax": "Pro 500"][type] ?? type.replacingOccurrences(of: "_", with: " ").capitalized
    }
}

public enum GrokParser {
    /// The `result` of `_x.ai/billing`.
    public static func reading(_ data: Data, at now: Date) throws -> Reading {
        let result = try JSON(data: data), config = result["config"]
        let period = config["currentPeriod"]
        guard config.exists, period.exists || config["creditUsagePercent"].exists else {
            throw SourceError.unreadable(t("у відповіді Grok немає лімітів", "no limits in the answer of Grok"))
        }
        let titles = ["USAGE_PERIOD_TYPE_DAILY": t("День", "Day"), "USAGE_PERIOD_TYPE_WEEKLY": t("Тиждень", "Week"), "USAGE_PERIOD_TYPE_MONTHLY": t("Місяць", "Month")]
        // At the start of a period, before the first request, the percentage is left out.
        let used = config["creditUsagePercent"].number ?? 0
        let meter = Meter(id: "period", title: period["type"].string.flatMap { titles[$0] } ?? t("Ліміт", "Limit"), remaining: 1 - used / 100,
                          resetsAt: period["end"].isoDate ?? config["billingPeriodEnd"].isoDate, isHeadline: true)
        // The prepaid API wallet, in cents.
        let balances = config["prepaidBalance"]["val"].number.map { [Balance(id: "prepaid", amount: $0 / 100, unit: .money("USD"))] } ?? []
        return Reading(takenAt: now, plan: result["subscription_tier"].string, meters: [meter], balances: balances)
    }
}

public enum AntigravityParser {
    /// The output of `agy usage --json`.
    public static func reading(_ data: Data, at now: Date) throws -> Reading {
        let answer = try JSON(data: data)
        guard answer["status"].string == "SUCCESS" else {
            throw SourceError.signedOut(t("Antigravity не віддав ліміти. Перевірте вхід: agy", "Antigravity did not give the limits. Check the sign-in: agy"))
        }
        var meters: [Meter] = []
        for group in answer["command"]["data"]["groups"].array {
            let name = group["name"].string ?? ""
            // The short window first, as everywhere.
            for bucket in group["buckets"].array.sorted(by: { $0["window"].string == "5h" && $1["window"].string != "5h" }) {
                guard let id = bucket["id"].string, let left = bucket["remaining_fraction"].number else { continue }
                let isGemini = id.hasPrefix("gemini")
                let pool = isGemini ? "Gemini" : (id.hasPrefix("3p") ? t("Claude і GPT", "Claude and GPT") : name)
                let window = ["weekly": t("тиждень", "week"), "5h": t("5 год", "5 h")][bucket["window"].string ?? ""] ?? bucket["window"].string ?? ""
                // Other vendors' models are a bonus with their own pool; Gemini is what the subscription is for.
                meters.append(Meter(id: id, title: "\(pool) · \(window)", remaining: left, resetsAt: bucket["reset_time"].isoDate, isHeadline: isGemini))
            }
        }
        guard !meters.isEmpty else { throw SourceError.unreadable(t("у відповіді Antigravity немає лімітів", "no limits in the answer of Antigravity")) }
        return Reading(takenAt: now, meters: meters)
    }
}
