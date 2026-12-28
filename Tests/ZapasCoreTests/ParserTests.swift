import Foundation
import Testing
@testable import ZapasCore

// The answers below keep the shape of real ones; names, ids, sums and the moments when limits start over are made up.

private func json(_ text: String) -> Data { Data(text.utf8) }
private func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
private let now = date("2026-12-24T16:00:00Z")

@Suite(.inUkrainian) struct SubscriptionTests {
    private func claude(_ limits: String, available: Bool = true) throws -> Reading {
        try ClaudeParser.reading(usage: json(#"{"subscription_type":"max","rate_limits_available":\#(available),"rate_limits":\#(limits)}"#),
                                 account: json(#"{"subscriptionType":"Claude Ultra"}"#), at: now)
    }

    @Test func claudeReportsWhatIsLeft() throws {
        let reading = try claude(#"""
        {"five_hour":null,"seven_day":{"utilization":25,"utilization_precise":24.5,"resets_at":"2026-12-29T09:00:00+00:00"},
         "model_scoped":[{"display_name":"Fable","utilization":100,"utilization_precise":99.9,"resets_at":"2026-12-29T09:00:00.123456+00:00"}]}
        """#)
        #expect(reading.plan == "Ultra")
        #expect(reading.meters.map(\.title) == ["Тиждень", "Fable"])
        #expect(abs(reading.meters[0].remaining - 0.755) < 0.0001)
        #expect(reading.meters[0].resetsAt == date("2026-12-29T09:00:00Z"))
        // At the limit the precise value lags behind; and one model running out does not stop the service.
        #expect(reading.meters[1].remaining == 0)
        #expect(reading.meters[1].resetsAt != nil)
        #expect(reading.headline(at: now)?.id == "7d")
    }

    @Test func claudeSessionWinsWhenTighter() throws {
        let reading = try claude(#"{"five_hour":{"utilization":80,"resets_at":"2026-12-24T18:00:00Z"},"seven_day":{"utilization":25,"resets_at":"2026-12-29T09:00:00Z"}}"#)
        #expect(reading.headline(at: now)?.id == "5h")
        // After the reset the old number says nothing: the week is what counts.
        #expect(reading.headline(at: date("2026-12-24T18:00:01Z"))?.id == "7d")
        #expect(reading.headline(at: date("2026-12-31T00:00:00Z")) == nil)
    }

    @Test func claudeAnswerFromMemoryKeepsItsAge() throws {
        let week = #""seven_day":{"utilization":25,"resets_at":"2026-12-29T09:00:00Z"}"#
        #expect(try claude("{\(week)}").takenAt == now)
        #expect(try claude(#"{\#(week),"seven_day_breakdown":{"as_of":"2026-12-24T11:30:00.170903+00:00"}}"#).takenAt < date("2026-12-24T11:30:01Z"))
        // A server clock ahead of this one does not put the answer into the future.
        #expect(try claude(#"{\#(week),"seven_day_breakdown":{"as_of":"2026-12-24T16:05:00Z"}}"#).takenAt == now)
    }

    @Test func claudeWithoutLimitsIsNotZero() {
        #expect(throws: SourceError.self) { try claude("null") }
        #expect(throws: SourceError.self) { try claude("{}") }
        #expect(throws: SourceError.signedOut("Claude Code працює без підписки. Увійдіть: claude /login")) { try claude("null", available: false) }
    }

    @Test func claudeResetsComeFromItsWebsite() throws {
        func grant(_ id: String, left: Int, clears: String, used: String, starts: String = "2026-11-09T18:00:00+00:00") -> String {
            #"{"id":"\#(id)","resets_total":3,"resets_left":\#(left),"starts_at":"\#(starts)","ends_at":"2027-03-09T07:59:00+00:00","clears":\#(clears),"percent_used":\#(used)}"#
        }
        let fable = grant("fable", left: 1, clears: #"["seven_day_overage_included"]"#, used: #"{"seven_day_overage_included":0,"seven_day":55}"#)
        let all = grant("all", left: 2, clears: #"["five_hour","seven_day"]"#, used: #"{"five_hour":0,"seven_day":55}"#)
        let used = grant("used", left: 0, clears: #"["seven_day"]"#, used: "{}"), later = grant("later", left: 1, clears: #"["seven_day"]"#, used: "{}", starts: "2027-01-09T18:00:00+00:00")
        let reading = try ClaudeResetsParser.reading(json(#"{"accounts":[{"cedar_ember":null},{"cedar_ember":{"eligible":true,"grants":[\#([fable, all, used, later].joined(separator: ","))]}}]}"#), at: now)
        let end = date("2027-03-09T07:59:00Z")
        #expect(reading.resetCards == [ResetCard(id: "fable#1", expiresAt: end, model: "Fable", isIdle: true),
                                       ResetCard(id: "all#1", expiresAt: end, isIdle: false), ResetCard(id: "all#2", expiresAt: end, isIdle: false)])
        // No gifts now is an answer, no subscription is not.
        #expect(try ClaudeResetsParser.reading(json(#"{"accounts":[{"cedar_ember":null}]}"#), at: now).resetCards == [])
        #expect(throws: SourceError.self) { try ClaudeResetsParser.reading(json(#"{"accounts":[]}"#), at: now) }
    }

    @Test func windowsKnowTheirLength() throws {
        // Counted beforehand: older compilers give up on sums inside `#expect`.
        let hours: TimeInterval = 5 * 3600, week: TimeInterval = 7 * 86_400
        let claude = try claude(#"{"five_hour":{"utilization":80,"resets_at":"2026-12-24T18:00:00Z"},"seven_day":{"utilization":25,"resets_at":"2026-12-29T09:00:00Z"}}"#)
        #expect(claude.meters.map(\.length) == [hours, week])
        let codex = try CodexParser.reading(json(#"{"rateLimits":{"primary":{"usedPercent":10,"windowDurationMins":300},"secondary":{"usedPercent":1}}}"#), at: now)
        #expect(codex.meters.map(\.length) == [hours, nil])
        let grok = try GrokParser.reading(json(#"{"config":{"currentPeriod":{"start":"2026-12-19T08:00:00Z","end":"2026-12-26T08:00:00Z"}}}"#), at: now)
        #expect(grok.meters.map(\.length) == [week])
    }

    @Test func codexWeekAndCredits() throws {
        let reading = try CodexParser.reading(json(#"""
        {"rateLimits":{"limitId":"codex","primary":{"usedPercent":91,"windowDurationMins":10080,"resetsAt":1798600000},"secondary":null,
          "credits":{"hasCredits":true,"unlimited":false,"balance":"1000.5"},"planType":"prolite"},
         "rateLimitsByLimitId":{"codex":{"limitId":"codex","primary":{"usedPercent":91,"windowDurationMins":10080,"resetsAt":1798600000}},
          "spark":{"limitId":"spark","limitName":"Spark","primary":{"usedPercent":100,"windowDurationMins":300,"resetsAt":1798600000}}},
         "rateLimitResetCredits":{"availableCount":2}}
        """#), at: now)
        #expect(reading.plan == "Pro 100")
        #expect(reading.meters.map(\.title) == ["Тиждень", "Spark · 5 год"])
        #expect(abs(reading.headline(at: now)!.remaining - 0.09) < 0.0001)
        #expect(reading.balances.first?.amount == 1000.5)
        #expect(abs(reading.balances.first!.worth! - 40.02) < 0.0001)
        // Only the number is known.
        #expect(reading.resetCards == [ResetCard(), ResetCard()])
    }

    @Test func codexSavedResetsKeepTheirExpiry() throws {
        let reading = try CodexParser.reading(json(#"""
        {"rateLimits":{"primary":{"usedPercent":10,"windowDurationMins":10080,"resetsAt":1798600000},"planType":"pro"},
         "rateLimitResetCredits":{"availableCount":3,"credits":[
          {"id":"a","resetType":"codexRateLimits","status":"available","grantedAt":1797000000,"expiresAt":1799000000},
          {"id":"b","resetType":"codexRateLimits","status":"available","grantedAt":1797000000,"expiresAt":null},
          {"id":"c","resetType":"codexRateLimits","status":"redeemed","grantedAt":1797000000,"expiresAt":1798500000}]}}
        """#), at: now)
        let burnsAt = Date(timeIntervalSince1970: 1_799_000_000)
        #expect(reading.resetCards == [ResetCard(id: "a", expiresAt: burnsAt), ResetCard(id: "b"), ResetCard()])
        #expect(reading.nextResetToBurn(after: now) == burnsAt)
        // The one that burns first is used first, and a burned one is not offered.
        #expect(reading.resetCards(at: now).first?.id == "a")
        #expect(reading.resetCards(at: burnsAt + 1).map(\.id) == ["b", nil])
    }

    @Test func codexShortWindowComesFirst() throws {
        let reading = try CodexParser.reading(json(#"""
        {"rateLimits":{"primary":{"usedPercent":10,"windowDurationMins":300,"resetsAt":1798130000},"secondary":{"usedPercent":60,"windowDurationMins":10080,"resetsAt":1798600000},
          "credits":{"hasCredits":false,"unlimited":false,"balance":"0"},"planType":"plus"}}
        """#), at: now)
        #expect(reading.meters.map(\.title) == ["5 год", "Тиждень"])
        #expect(reading.headline(at: now)?.title == "Тиждень")
        #expect(reading.balances.isEmpty)
        #expect(reading.plan == "Plus")
    }

    @Test func grokWeekAndWallet() throws {
        let reading = try GrokParser.reading(json(#"""
        {"config":{"creditUsagePercent":40.0,"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","start":"2026-12-19T08:00:00.500+00:00","end":"2026-12-26T08:00:00.500+00:00"},
          "prepaidBalance":{"val":1250}},"subscription_tier":"SuperGrok"}
        """#), at: now)
        #expect(reading.plan == "SuperGrok")
        #expect(reading.meters.first?.title == "Тиждень")
        #expect(abs(reading.meters.first!.remaining - 0.6) < 0.0001)
        #expect(reading.meters.first?.resetsAt != nil)
        #expect(reading.balances.first?.amount == 12.5)
    }

    @Test func grokUntouchedWeekIsFull() throws {
        let reading = try GrokParser.reading(json(#"{"config":{"currentPeriod":{"type":"USAGE_PERIOD_TYPE_WEEKLY","end":"2026-12-26T08:00:00.500+00:00"}}}"#), at: now)
        #expect(reading.meters.first?.remaining == 1)
        #expect(reading.balances.isEmpty)
        #expect(throws: SourceError.self) { try GrokParser.reading(json("{}"), at: now) }
    }

    @Test func antigravityHeadlineIsGemini() throws {
        let reading = try AntigravityParser.reading(json(#"""
        {"status":"SUCCESS","command":{"name":"usage","data":{"groups":[
          {"name":"Gemini Models","buckets":[{"id":"gemini-weekly","window":"weekly","remaining_fraction":0.25,"reset_time":"2026-12-28T06:00:00Z"},
                                             {"id":"gemini-5h","window":"5h","remaining_fraction":0.9,"reset_time":"2026-12-24T20:00:00Z"}]},
          {"name":"Claude and GPT models","buckets":[{"id":"3p-weekly","window":"weekly","remaining_fraction":0.05,"reset_time":"2026-12-27T12:00:00Z"},
                                                     {"id":"3p-5h","window":"5h","remaining_fraction":1}]}]}}}
        """#), at: now)
        #expect(reading.meters.map(\.title) == ["Gemini · 5 год", "Gemini · тиждень", "Claude і GPT · 5 год", "Claude і GPT · тиждень"])
        #expect(reading.headline(at: now)?.id == "gemini-weekly")
        #expect(throws: SourceError.self) { try AntigravityParser.reading(json(#"{"status":"ERROR"}"#), at: now) }
    }
}

@Suite(.inUkrainian) struct CreditTests {
    @Test func openRouterBalance() throws {
        let reading = try OpenRouterParser.reading(json(#"{"data":{"total_credits":100.5,"total_usage":25.75}}"#), at: now)
        #expect(reading.balances.map(\.amount) == [74.75])
        let granted = try OpenRouterParser.reading(json(#"{"data":{"total_credits":10,"total_usage":4,"grant_credits":250,"grant_usage":100}}"#), at: now)
        #expect(granted.balances.map(\.amount) == [6, 150])
        #expect(throws: SourceError.self) { try OpenRouterParser.reading(json(#"{"error":{"code":401}}"#), at: now) }
    }

    @Test func elevenLabsCredits() throws {
        let reading = try ElevenLabsParser.reading(json(#"{"tier":"starter","character_count":25000,"character_limit":100000,"next_character_count_reset_unix":1799500000,"status":"active"}"#), at: now)
        #expect(reading.plan == "Starter")
        #expect(reading.meters.first?.remaining == 0.75)
        #expect(reading.meters.first?.detail == "75\u{00A0}000 з 100\u{00A0}000")
    }

    @Test func higgsfieldCredits() throws {
        #expect(try HiggsfieldParser.reading(json(#"{"credits":412.5,"subscription_plan_type":"ultimate"}"#), at: now).balances.first?.amount == 412.5)
        #expect(try HiggsfieldParser.reading(json(#"{"data":{"credits":"12"}}"#), at: now).balances.first?.amount == 12)
        #expect(throws: SourceError.self) { try HiggsfieldParser.reading(json(#"{"error":"no workspace"}"#), at: now) }
    }

    @Test func miniMaxPacksKeepTheirExpiry() throws {
        let reading = try MiniMaxParser.reading(json(#"""
        {"wallets":[{"source":1,"total_credit":"1500","debit_credit":0,"sub_credits":[{"credit":"500","end_time":1798761600000},{"credit":1000,"end_time":"1830297600000"}]},
                    {"source":2,"total_credit":20,"sub_credits":[]}],"migrate_end_time":0}
        """#), at: now)
        #expect(reading.balances.first?.amount == 1520)
        #expect(reading.balances.first?.nextExpiry(after: now) == Grant(amount: 500, expiresAt: Date(timeIntervalSince1970: 1_798_761_600)))
    }

    @Test func claudeAPICountsThePromoOnce() throws {
        let reading = try ClaudeAPIParser.reading(json(#"""
        {"accounts":[{"id":"o1","name":"First","credits":{"amount":18725,"currency":"USD","balance":{"credits":{"amount_minor":18725,"exponent":2}},
          "tranches":[{"remaining_amount_minor_units":6250,"expires_at":"2027-05-01T00:00:00Z"}],
          "promo_tranches":[{"remaining_amount_minor_units":12475,"expires_at":"2026-12-27T00:00:00Z","program_id":"subscription_api_credit"}]}}]}
        """#), at: now)
        #expect(reading.balances.map(\.amount) == [187.25])
        #expect(reading.balances.first?.title == nil)
        #expect(reading.balances.first?.nextExpiry(after: now) == Grant(amount: 124.75, expiresAt: date("2026-12-27T00:00:00Z")))
        #expect(throws: SourceError.self) { try ClaudeAPIParser.reading(json(#"{"accounts":[]}"#), at: now) }
    }

    @Test func openAIKeepsOrganizationsApart() throws {
        let reading = try OpenAIParser.reading(json(#"""
        {"accounts":[
          {"id":"org-a","name":"First","grants":{"total_granted":100,"total_used":0,"total_available":100,"grants":{"data":[{"grant_amount":100,"used_amount":0,"expires_at":1799193600}]}}},
          {"id":"org-b","name":"Second","grants":{"total_available":7.5,"grants":{"data":[{"grant_amount":10,"used_amount":10,"expires_at":1700000000},{"grant_amount":10,"used_amount":2.5,"expires_at":1817000000}]}}},
          {"id":"org-c","name":"Empty","grants":{"total_available":0,"grants":{"data":[]}}}]}
        """#), at: now)
        #expect(reading.balances.map(\.title) == ["First", "Second"])
        #expect(reading.balances.map(\.amount) == [100, 7.5])
        #expect(reading.balances[1].grants.map(\.amount) == [7.5])
    }

    @Test func googleMoneyArrivesInPieces() throws {
        func answer(_ benefits: String) throws -> Data {
            let row = try JSONSerialization.data(withJSONObject: [["wrb.fr", "Ro0AYc", benefits, NSNull(), NSNull(), NSNull(), "generic"], ["di", 21]])
            return json(")]}'\n\n\(row.count)\n") + row + json("\n25\n[[\"e\",4,null,null,150]]\n")
        }
        let claimed = #"[19,2,null,null,null,null,null,null,[1],[null,[1828224000,0],0,2,"",null,[["USD",100],["USD",87,500000000],"billingAccounts/x",5,1]]]"#
        let unclaimed = "[19,2,null,null,null,null,null,null,[1],[null,null,0,2]]"
        let reading = try GoogleCloudParser.reading(try answer("[[[3,1],\(claimed),\(unclaimed)]]"), at: now)
        #expect(reading.balances.map(\.amount) == [87.5])
        #expect(reading.balances.first?.nextExpiry(after: now)?.expiresAt == Date(timeIntervalSince1970: 1_828_224_000))
        #expect(reading.notes.count == 1)
        #expect(throws: SourceError.self) { try GoogleCloudParser.reading(try answer("[[[3,1]]]"), at: now) }
        #expect(throws: SourceError.self) { try GoogleCloudParser.reading(json("<html>"), at: now) }
    }
}

@Suite struct NewServiceTests {
    private let now = Date(timeIntervalSince1970: 1_798_400_000)

    @Test func copilotFree() throws {
        let answer = #"{"access_type_sku":"free_limited_copilot","copilot_plan":"individual","quota_reset_date_utc":"2027-01-01T00:00:00.000Z","quota_snapshots":{"chat":{"entitlement":200,"has_quota":true,"percent_remaining":75,"unlimited":false},"completions":{"entitlement":2000,"has_quota":true,"percent_remaining":100,"unlimited":false},"premium_interactions":{"entitlement":0,"has_quota":false,"percent_remaining":0,"unlimited":false}}}"#
        let reading = try CopilotParser.reading(Data(answer.utf8), at: now)
        #expect(reading.plan == "Free")
        #expect(reading.meters.map(\.id) == ["chat", "completions"])
        #expect(reading.headline(at: now)?.remaining == 0.75)
        #expect(CopilotParser.isInUse(reading))
    }

    @Test func copilotPaid() throws {
        let answer = #"{"copilot_plan":"individual_pro","quota_reset_date":"2027-01-01T00:00:00Z","quota_snapshots":{"chat":{"unlimited":true,"percent_remaining":100},"completions":{"unlimited":true,"percent_remaining":100},"premium_interactions":{"entitlement":1500,"percent_remaining":31.5,"unlimited":false}}}"#
        let reading = try CopilotParser.reading(Data(answer.utf8), at: now)
        #expect(reading.plan == "Pro+")
        #expect(reading.meters.map(\.remaining) == [0.315])
        #expect(throws: SourceError.self) { try CopilotParser.reading(Data("{}".utf8), at: now) }
    }

    @Test func cursorWithACommonWeek() throws {
        let answer = #"{"usage":{"membershipType":"pro_plus","billingCycleStart":"2026-12-10T00:00:00.000Z","billingCycleEnd":"2027-01-10T00:00:00.000Z","individualUsage":{"plan":{"used":1500,"limit":7000,"totalPercentUsed":21.4,"autoPercentUsed":10,"apiPercentUsed":40}}},"week":{"isUnified":true,"usagePercent":62,"nextResetTimestampUtc":"2026-12-31T00:00:00.000Z"}}"#
        let reading = try CursorParser.reading(Data(answer.utf8), at: now)
        #expect(reading.plan == "Pro Plus")
        #expect(reading.meters.map(\.id) == ["week", "month", "auto", "api"])
        #expect(reading.meters.map(\.remaining) == [0.38, 0.786, 0.9, 0.6])
        #expect(reading.headline(at: now)?.id == "week")
    }

    @Test func cursorOfACompany() throws {
        let answer = #"{"usage":{"membershipType":"enterprise","billingCycleEnd":"2027-01-10T00:00:00.000Z","individualUsage":{},"teamUsage":{"pooled":{"used":25000,"limit":100000}}},"week":null}"#
        let reading = try CursorParser.reading(Data(answer.utf8), at: now)
        #expect(reading.meters.map(\.remaining) == [0.75])
        #expect(throws: SourceError.self) { try CursorParser.reading(Data(#"{"usage":{}}"#.utf8), at: now) }
    }
}
