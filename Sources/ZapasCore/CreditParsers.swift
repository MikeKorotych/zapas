import Foundation

public enum OpenRouterParser {
    /// `GET /api/v1/credits`
    public static func reading(_ data: Data, at now: Date) throws -> Reading {
        let body = try JSON(data: data)["data"]
        guard let bought = body["total_credits"].number, let used = body["total_usage"].number else {
            throw SourceError.unreadable(t("у відповіді OpenRouter немає балансу", "no balance in the answer of OpenRouter"))
        }
        var balances = [Balance(id: "credits", amount: bought - used, unit: .money("USD"))]
        if let granted = body["grant_credits"].number, granted > 0 {
            balances.append(Balance(id: "grants", title: t("гранти", "grants"), amount: max(0, granted - (body["grant_usage"].number ?? 0)), unit: .money("USD")))
        }
        return Reading(takenAt: now, balances: balances)
    }
}

public enum ElevenLabsParser {
    /// `GET /v1/user/subscription`
    public static func reading(_ data: Data, at now: Date) throws -> Reading {
        let body = try JSON(data: data)
        guard let used = body["character_count"].number, let limit = body["character_limit"].number, limit > 0 else {
            throw SourceError.unreadable(t("у відповіді ElevenLabs немає кредитів", "no credits in the answer of ElevenLabs"))
        }
        let left = max(0, limit - used), resetsAt = body["next_character_count_reset_unix"].unixDate
        // The credits come once a month.
        let start = resetsAt.flatMap { Calendar(identifier: .gregorian).date(byAdding: .month, value: -1, to: $0) }
        let meter = Meter(id: "credits", title: t("Кредити", "Credits"), remaining: left / limit, resetsAt: resetsAt,
                          isHeadline: true, detail: t("\(Format.count(left)) з \(Format.count(limit))", "\(Format.count(left)) of \(Format.count(limit))"), length: start.flatMap { resetsAt?.timeIntervalSince($0) })
        return Reading(takenAt: now, plan: body["tier"].string?.replacingOccurrences(of: "_", with: " ").capitalized, meters: [meter])
    }
}

public enum HiggsfieldParser {
    /// The output of `higgsfield account status --json`.
    public static func reading(_ data: Data, at now: Date) throws -> Reading {
        let answer = try JSON(data: data)
        let body = [answer, answer["data"], answer["account"], answer["balance"]].first { $0["credits"].number != nil } ?? answer
        guard let credits = body["credits"].number else { throw SourceError.unreadable(t("у відповіді Higgsfield немає кредитів", "no credits in the answer of Higgsfield")) }
        let plan = body["subscription_plan_type"].string ?? body["plan"].string
        return Reading(takenAt: now, plan: plan?.replacingOccurrences(of: "_", with: " ").capitalized,
                       balances: [Balance(id: "credits", amount: credits, unit: .credits)])
    }
}

public enum MiniMaxParser {
    /// `GET /api/v1/credit/wallet`: one wallet per product, each split into packs with their own expiry.
    public static func reading(_ data: Data, at now: Date) throws -> Reading {
        let answer = try JSON(data: data)
        let body = answer["wallets"].exists ? answer : answer["data"]
        guard body["wallets"].exists else { throw SourceError.unreadable(t("у відповіді MiniMax немає гаманця", "no wallet in the answer of MiniMax")) }
        let wallets = body["wallets"].array
        let packs = wallets.flatMap { $0["sub_credits"].array }
        let total = wallets.reduce(0) { $0 + ($1["total_credit"].number ?? 0) }
        let grants = packs.compactMap { pack -> Grant? in
            guard let credit = pack["credit"].number, credit > 0, let end = pack["end_time"].unixDate else { return nil }
            return Grant(amount: credit, expiresAt: end)
        }
        return Reading(takenAt: now, balances: [Balance(id: "wallet", amount: total, unit: .credits, grants: grants)])
    }
}

public enum ClaudeAPIParser {
    /// `{accounts: [{id, name, credits}]}`, where `credits` is `/api/organizations/{id}/prepaid/credits`.
    public static func reading(_ data: Data, at now: Date) throws -> Reading {
        let accounts = try JSON(data: data)["accounts"].array
        let balances = accounts.compactMap { account -> Balance? in
            let credits = account["credits"]
            guard let id = account["id"].string, let amount = credits["amount"].number else { return nil }
            let scale = pow(10, credits["balance"]["credits"]["exponent"].number ?? 2)
            // `amount` already includes the monthly subscription credit; the tranches only say when its parts expire.
            let grants = (credits["promo_tranches"].array + credits["tranches"].array).compactMap { part -> Grant? in
                guard let left = part["remaining_amount_minor_units"].number, left > 0, let end = part["expires_at"].isoDate else { return nil }
                return Grant(amount: left / scale, expiresAt: end)
            }
            return Balance(id: id, title: accounts.count > 1 ? account["name"].string : nil, amount: amount / scale,
                           unit: .money(credits["currency"].string ?? "USD"), grants: grants)
        }
        guard !balances.isEmpty else { throw SourceError.unreadable(t("Claude Platform не показав балансу", "Claude Platform showed no balance")) }
        return Reading(takenAt: now, balances: balances)
    }
}

public enum OpenAIParser {
    /// `{accounts: [{id, name, grants}]}`, where `grants` is `/v1/dashboard/billing/credit_grants` of that organization.
    public static func reading(_ data: Data, at now: Date) throws -> Reading {
        let accounts = try JSON(data: data)["accounts"].array
        let all = accounts.compactMap { account -> Balance? in
            let body = account["grants"]
            guard let id = account["id"].string, let left = body["total_available"].number else { return nil }
            let grants = body["grants"]["data"].array.compactMap { part -> Grant? in
                guard let granted = part["grant_amount"].number, let end = part["expires_at"].unixDate else { return nil }
                let rest = granted - (part["used_amount"].number ?? 0)
                return rest > 0.004 && end > now ? Grant(amount: rest, expiresAt: end) : nil
            }
            return Balance(id: id, title: account["name"].string, amount: left, unit: .money("USD"), grants: grants)
        }
        guard !all.isEmpty else { throw SourceError.unreadable(t("OpenAI не показав балансу", "OpenAI showed no balance")) }
        // Organizations that never had credits are noise next to the ones that do.
        let funded = all.filter { $0.amount > 0 || !$0.grants.isEmpty }
        return Reading(takenAt: now, balances: funded.isEmpty ? Array(all.prefix(1)) : funded)
    }
}

public enum GoogleCloudParser {
    /// Benefit 19 of the Google Developer Program is the monthly Google Cloud credit of AI Pro and Ultra.
    static let cloudCredit = 19.0

    /// The `batchexecute` answer to `Ro0AYc`: lines with lengths and lines with JSON, taking turns.
    public static func reading(_ data: Data, at now: Date) throws -> Reading {
        let lines = String(decoding: data, as: UTF8.self).split(separator: "\n").filter { $0.hasPrefix("[") }
        // In steps and with a written type: older compilers give up on the single expression.
        let entries: [JSON] = lines.compactMap { try? JSON(data: Data($0.utf8)) }.flatMap { $0.array }
        let entry = entries.first { $0[0].string == "wrb.fr" && $0[1].string == "Ro0AYc" }
        guard let payload = entry?[2].string else { throw SourceError.unreadable(t("Google не показав бонусів", "Google showed no benefits")) }

        var totals: [String: Balance] = [:]
        var unclaimed = false
        for benefit in try JSON(data: Data(payload.utf8))[0].array where benefit[0].number == cloudCredit {
            let offer = benefit[9], billing = offer[6]
            // A credit that nobody attached to a billing account yet has no remaining sum.
            guard let left = money(billing[1]) else { unclaimed = true; continue }
            let expires = offer[1][0].unixDate
            if let expires, expires <= now { continue }
            var total = totals[left.currency] ?? Balance(id: left.currency, amount: 0, unit: .money(left.currency))
            total.amount += left.amount
            total.grants.append(Grant(amount: left.amount, expiresAt: expires))
            totals[left.currency] = total
        }
        let notes = unclaimed ? [t("Є нарахування, яке ще не додано до Google Cloud", "There is a credit not yet added to Google Cloud")] : []
        guard !totals.isEmpty || unclaimed else { throw SourceError.failed(t("На цьому акаунті немає кредитів Google Cloud", "This account has no Google Cloud credits")) }
        return Reading(takenAt: now, balances: totals.values.sorted { $0.id < $1.id }, notes: notes)
    }

    /// Google's Money: currency, whole units, billionths. Zeros are left out.
    private static func money(_ value: JSON) -> (currency: String, amount: Double)? {
        guard let currency = value[0].string, currency.count == 3 else { return nil }
        return (currency, (value[1].number ?? 0) + (value[2].number ?? 0) / 1_000_000_000)
    }
}
