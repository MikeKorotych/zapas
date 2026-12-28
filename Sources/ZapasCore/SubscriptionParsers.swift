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
        func add(_ id: String, _ title: String, _ window: JSON, headline: Bool, length: TimeInterval = Meter.week) {
            guard let used = window["utilization"].number else { return }
            // At the limit the precise value can still read just under 100.
            let shown = used >= 100 ? 100 : (window["utilization_precise"].number ?? used)
            meters.append(Meter(id: id, title: title, remaining: 1 - shown / 100, resetsAt: window["resets_at"].isoDate, isHeadline: headline, length: length))
        }
        // Not every plan has a five-hour window: Ultra answers null here even in the middle of work.
        add("5h", t("5 год", "5 h"), limits["five_hour"], headline: true, length: 5 * Meter.hour)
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

/// The saved up resets of Claude. Claude Code does not know about them, only the usage page of claude.ai does.
public enum ClaudeResetsParser {
    /// `accounts` are the answers to `usage?cedar_ember=1`, one for each organization with a subscription.
    public static func reading(_ data: Data, at now: Date) throws -> Reading {
        let accounts = try JSON(data: data)["accounts"].array
        guard !accounts.isEmpty else { throw SourceError.failed(t("У цьому акаунті немає підписки Claude", "This account has no Claude subscription")) }
        var cards: [ResetCard] = []
        for grant in accounts.flatMap({ $0["cedar_ember"]["grants"].array }) {
            guard let left = grant["resets_left"].number, left >= 1, grant["starts_at"].isoDate.map({ $0 <= now }) ?? true else { continue }
            let limits = grant["clears"].array.compactMap(\.string), used = limits.compactMap { grant["percent_used"][$0].number }
            let isIdle = used.isEmpty || used.count < limits.count ? nil : used.allSatisfy { $0 <= 0 }
            for _ in 0..<min(99, Int(left)) {
                // One grant is several cards, and two accounts may have the same grant.
                let name = grant["id"].string ?? "reset", number = cards.filter { $0.id?.hasPrefix("\(name)#") ?? false }.count + 1
                cards.append(ResetCard(id: "\(name)#\(number)", expiresAt: grant["ends_at"].isoDate, model: limits == ["seven_day_overage_included"] ? "Fable" : nil, isIdle: isIdle))
            }
        }
        return Reading(takenAt: now, resetCards: cards)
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
                                    resetsAt: window["resetsAt"].unixDate, isHeadline: headline, length: window["windowDurationMins"].number.map { $0 * 60 }))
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

        // The list may be shorter than the count or not there at all.
        let saved = result["rateLimitResetCredits"]
        let cards = saved["availableCount"].number.map { count in
            let known = saved["credits"].array.filter { $0["status"].string == "available" }.map { ResetCard(id: $0["id"].string, expiresAt: $0["expiresAt"].unixDate) }
            return Array(known.prefix(max(0, Int(count)))) + Array(repeating: ResetCard(), count: max(0, min(99, Int(count)) - known.count))
        }
        return Reading(takenAt: now, plan: limits["planType"].string.map(planName), meters: meters, balances: balances, resetCards: cards)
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
        let end = period["end"].isoDate ?? config["billingPeriodEnd"].isoDate
        let length = end.flatMap { end in period["start"].isoDate.map { end.timeIntervalSince($0) } }
        // At the start of a period, before the first request, the percentage is left out.
        let used = config["creditUsagePercent"].number ?? 0
        let meter = Meter(id: "period", title: period["type"].string.flatMap { titles[$0] } ?? t("Ліміт", "Limit"), remaining: 1 - used / 100,
                          resetsAt: end, isHeadline: true, length: length)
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
                meters.append(Meter(id: id, title: "\(pool) · \(window)", remaining: left, resetsAt: bucket["reset_time"].isoDate, isHeadline: isGemini,
                                    length: ["weekly": Meter.week, "5h": 5 * Meter.hour][bucket["window"].string ?? ""]))
            }
        }
        guard !meters.isEmpty else { throw SourceError.unreadable(t("у відповіді Antigravity немає лімітів", "no limits in the answer of Antigravity")) }
        return Reading(takenAt: now, meters: meters)
    }
}

public enum CopilotParser {
    /// The answer of `copilot_internal/user`, the one that the editors ask for.
    public static func reading(_ data: Data, at now: Date) throws -> Reading {
        let answer = try JSON(data: data)
        let resetsAt = answer["quota_reset_date_utc"].isoDate ?? answer["quota_reset_date"].isoDate ?? answer["limited_user_reset_date"].string.flatMap { day in JSON("\(day)T00:00:00Z").isoDate }
        func meter(_ id: String, _ title: String, _ left: Double, of whole: Double?, isHeadline: Bool) -> Meter {
            Meter(id: id, title: title, remaining: left, resetsAt: resetsAt, isHeadline: isHeadline,
                  detail: whole.map { t("\(Format.count($0 * left)) з \(Format.count($0))", "\(Format.count($0 * left)) of \(Format.count($0))") }, length: 30 * 24 * Meter.hour)
        }
        let kinds = [("premium_interactions", t("Преміум-запити", "Premium requests")), ("chat", t("Чат", "Chat")), ("completions", t("Доповнення", "Completions"))]
        var meters: [Meter] = [], isUnlimited = false
        for (id, title) in kinds {
            let quota = answer["quota_snapshots"][id], whole = quota["entitlement"].number
            if quota["unlimited"].bool == true { isUnlimited = true }
            guard quota["unlimited"].bool != true, quota["has_quota"].bool != false, whole.map({ $0 > 0 }) ?? true, let left = quota["percent_remaining"].number else { continue }
            // What stops the work is the chat with its premium requests. Without completions one still goes on.
            meters.append(meter(id, title, left / 100, of: whole, isHeadline: id != "completions"))
        }
        if meters.isEmpty {
            // The older answer of the free plan.
            for (id, title) in kinds.dropFirst() {
                guard let left = answer["limited_user_quotas"][id].number, let whole = answer["monthly_quotas"][id].number, whole > 0 else { continue }
                meters.append(meter(id, title, left / whole, of: whole, isHeadline: id == "chat"))
            }
        }
        let plan = answer["copilot_plan"].string, isFree = answer["access_type_sku"].string?.contains("free") ?? false
        guard !meters.isEmpty || isUnlimited else { throw SourceError.unreadable(t("у відповіді GitHub немає лімітів Copilot", "no limits of Copilot in the answer of GitHub")) }
        return Reading(takenAt: now, plan: isFree ? "Free" : plan.map(planName), meters: meters, notes: meters.isEmpty ? [t("без лімітів", "no limits")] : [])
    }

    static func planName(_ plan: String) -> String { ["individual": "Pro", "individual_pro": "Pro+"][plan] ?? plan.replacingOccurrences(of: "_", with: " ").capitalized }

    /// Whether anybody uses it: GitHub gives the free plan to every account.
    public static func isInUse(_ reading: Reading) -> Bool { reading.plan != "Free" || reading.meters.contains { $0.remaining < 1 } }
}

public enum CursorParser {
    /// `{"usage": …, "week": …}`: `/api/usage-summary` and `get-sand-usage-status` of cursor.com. The percentages are of what is *used*.
    public static func reading(_ data: Data, at now: Date) throws -> Reading {
        let answer = try JSON(data: data), usage = answer["usage"], own = usage["individualUsage"], plan = own["plan"], week = answer["week"]
        let start = usage["billingCycleStart"].isoDate, end = usage["billingCycleEnd"].isoDate
        let length = start.flatMap { start in end.map { $0.timeIntervalSince(start) } }
        func share(_ part: JSON) -> Double? {
            guard let used = part["used"].number, let limit = part["limit"].number, limit > 0 else { return nil }
            return used / limit
        }
        func money(_ part: JSON) -> String? {
            guard let used = part["used"].number, let limit = part["limit"].number, limit > 0 else { return nil }
            let left = Format.money(max(0, limit - used) / 100, "USD"), whole = Format.money(limit / 100, "USD")
            return t("\(left) з \(whole)", "\(left) of \(whole)")
        }
        var meters: [Meter] = []
        if week["isUnified"].bool == true, let used = week["usagePercent"].number {
            meters.append(Meter(id: "week", title: t("Тиждень", "Week"), remaining: 1 - used / 100, resetsAt: week["nextResetTimestampUtc"].isoDate ?? week["nextResetTimestampUtc"].unixDate, isHeadline: true, length: Meter.week))
        }
        let auto = plan["autoPercentUsed"].number.map { $0 / 100 }, api = plan["apiPercentUsed"].number.map { $0 / 100 }
        let average = auto.flatMap { auto in api.map { (auto + $0) / 2 } } ?? auto ?? api
        // A person in a company may have no share of their own, only the common one.
        let source = [plan, own["overall"], usage["teamUsage"]["pooled"]].first { share($0) != nil }
        if let used = plan["totalPercentUsed"].number.map({ $0 / 100 }) ?? average ?? source.flatMap(share) {
            meters.append(Meter(id: "month", title: t("Місяць", "Month"), remaining: 1 - used, resetsAt: end, isHeadline: true, detail: source.flatMap(money), length: length))
        }
        if let auto { meters.append(Meter(id: "auto", title: "Auto", remaining: 1 - auto, resetsAt: end, isHeadline: false, length: length)) }
        if let api { meters.append(Meter(id: "api", title: "API", remaining: 1 - api, resetsAt: end, isHeadline: false, length: length)) }
        guard !meters.isEmpty || usage["isUnlimited"].bool == true else { throw SourceError.unreadable(t("на cursor.com немає лімітів", "no limits on cursor.com")) }
        return Reading(takenAt: now, plan: usage["membershipType"].string.map { $0.replacingOccurrences(of: "_", with: " ").capitalized }, meters: meters, notes: meters.isEmpty ? [t("без лімітів", "no limits")] : [])
    }
}
